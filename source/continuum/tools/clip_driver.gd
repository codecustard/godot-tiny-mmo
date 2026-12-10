extends Node
## Demo driver for the clip: guest login, new character, walk from the first room
## into the Continuum portal and around the Lantern Mine. Not part of the game.
## Run (servers up first): godot --path . res://source/continuum/tools/clip_driver.tscn --mode=client [--shots=dir]

var shots := ""
var t0 := 0


func _ready() -> void:
	if not has_meta(&"live"):
		# The scene itself is replaced by the client; a copy under root keeps driving.
		var d := Node.new()
		d.set_script(get_script())
		d.set_meta(&"live", true)
		get_tree().root.add_child.call_deferred(d)
		get_tree().change_scene_to_file.call_deferred("res://source/client/client_main.tscn")
		return
	shots = CmdlineUtils.get_parsed_args().get("shots", "")
	t0 = Time.get_ticks_msec()
	_run.call_deferred()


func _log(s: String) -> void:
	print("[clip %5.1fs f=%d] %s" % [(Time.get_ticks_msec() - t0) / 1000.0, Engine.get_frames_drawn(), s])


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _find(pred: Callable, timeout := 30.0) -> Node:
	var end := Time.get_ticks_msec() + int(timeout * 1000)
	while Time.get_ticks_msec() < end:
		var n := _search(get_tree().root, pred)
		if n:
			return n
		await get_tree().process_frame
	return null


func _search(n: Node, pred: Callable) -> Node:
	if pred.call(n):
		return n
	for c in n.get_children():
		var r := _search(c, pred)
		if r:
			return r
	return null


func _shot(name: String) -> void:
	if shots.is_empty():
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(shots.path_join(name + ".png"))


func _walk(action: String, sec: float) -> void:
	Input.action_press(action)
	await _wait(sec)
	Input.action_release(action)


func _run() -> void:
	var gw = await _find(func(n): return n.has_method("_on_guest_button_pressed"))
	if gw == null:
		return _fail("no gateway")
	await _wait(2.0)
	_log("guest login")
	gw._on_guest_button_pressed()
	var card = await _find(func(n): return n is Button and n.get_parent() and n.get_parent().get_path().get_concatenated_names().contains("WorldSelection") and n.is_visible_in_tree())
	if card == null:
		return _fail("no world card")
	await _wait(1.0)
	card.pressed.emit()
	_log("world picked")
	var slot = await _find(func(n): return n is Button and n.get_path().get_concatenated_names().contains("CharacterSelection") and n.is_visible_in_tree() and n.text != "")
	if slot == null:
		return _fail("no character slot")
	await _wait(1.0)
	slot.pressed.emit()
	await _wait(1.0)
	var edit: LineEdit = gw.get_node("CharacterCreation/VBoxContainer/VBoxContainer/HBoxContainer2/LineEdit")
	edit.text = "Visitor%d" % (randi() % 900 + 100)
	gw._on_create_character_button_pressed()
	_log("character created: " + edit.text)
	var player = await _find(func(n): return n is LocalPlayer, 60.0)
	if player == null:
		return _fail("never spawned")
	await _wait(3.0)
	_log("spawned in %s at %s" % [_map_name(), player.global_position])
	var got = _search(get_tree().root, func(n): return n is Button and n.is_visible_in_tree() and n.text == "Got it")
	if got:
		got.pressed.emit()
	await _wait(1.0)
	_log("MARK start")
	await _wait(1.0)
	await _shot("01_first_room")
	await _walk("player_move_right", 1.05)
	_log("at %s, waiting on the portal" % player.global_position)
	var mine = await _find(func(n): return n is ContinuumZone and n.is_inside_tree(), 20.0)
	if mine == null:
		return _fail("never reached the Lantern Mine (map %s, pos %s)" % [_map_name(), player.global_position])
	await _wait(2.5)
	player = await _find(func(n): return n is LocalPlayer and n.is_inside_tree())
	_log("entered %s (%s) at %s, places=%d" % [mine.name, mine.world.name, player.global_position, mine.world_layout.places.size()])
	await _shot("02_arrival")
	await _walk("player_move_up", 0.9)
	await _shot("03_entrance")
	await _walk("player_move_right", 3.0)
	await _walk("player_move_up", 1.8)
	await _shot("04_tunnel")
	_log("walked to %s" % player.global_position)
	await _wait(0.5)
	_log("MARK end")
	var hold := float(CmdlineUtils.get_parsed_args().get("hold", "0"))
	var args := CmdlineUtils.get_parsed_args()
	if args.has("meet"):
		# Shared-place clip: walk to the middle of the tunnel floor, tell the other side, stroll.
		await _walk("player_move_down", 3.5)
		await _walk("player_move_right", 1.6)
		_log("MARK meet at %s" % player.global_position)
		var f := FileAccess.open(args.get("ready-file", "/tmp/kit_ready"), FileAccess.WRITE)
		f.store_string("ready")
		f.close()
		await _wait(7.0)
		for step in [["player_move_right", 0.9], ["player_move_left", 0.5], ["player_move_left", 0.9], ["player_move_right", 0.6]]:
			await _walk(step[0], step[1])
			await _wait(2.2)
		_log("MARK meet-end")
		# Leave the shared room by the corridor to the entrance; the other game sees us go.
		await _walk("player_move_up", 1.6)
		await _walk("player_move_left", 2.6)
		_log("MARK out of the room at %s" % player.global_position)
		await _wait(5.0)
	if hold > 0.0:
		# Shared-place test: stay in the cart tunnel, stroll a little, then leave it.
		var t := 0.0
		var k := 0
		while t < hold:
			await _walk("player_move_right" if k % 2 == 0 else "player_move_left", 1.2)
			await _wait(1.8)
			t += 3.0
			k += 1
			var vis := _search(get_tree().root, func(n): return n is ContinuumVisitor and n.visible)
			_log("hold %.0fs at %s, visitor=%s" % [t, player.global_position, vis.display_name if vis else "none"])
			await _shot("hold_%02d" % k)
		_log("MARK leave")
		await _walk("player_move_down", 1.5)
		await _wait(3.0)
		_log("left the tunnel at %s" % player.global_position)
		await _shot("left")
	_log("DONE")
	get_tree().quit(0)


func _map_name() -> String:
	var m = _search(get_tree().root, func(n): return n is Map and n.is_inside_tree())
	return m.name if m else "?"


func _fail(why: String) -> void:
	_log("FAIL " + why)
	get_tree().quit(1)
