class_name ContinuumBridge
extends Node
## World server only: puts the ContinuumZone it lives in into a Continuum shared place (server
## mode, docs/mmo.md) through the addon's ContinuumServerLink. This file is only the kit's mapping:
## which kit players stand in the shared room and where, and how other servers' players show up
## here (ContinuumVisitor figures). Visitors may move, wave and jump; nothing else.
## Off unless the world server is started with
##   --continuum-relay=ws://host:port --continuum-key=user://continuum-tiny-….key
## (a key file from Project > Tools > Continuum: new server key, or the Node keygen; server only).

const NAME := "tiny"
const VISITOR_VERBS := ["wave", "jump"]
const SEND_EVERY := 0.25   # seconds between move checks (4 Hz)
const LOOK := {"shape": "knight", "colors": ["#7a8fa6", "#c9a46a"], "description": "a small armored adventurer"}

var zone: ContinuumZone
var link: ContinuumServerLink
var room := ""
var room_cells: Dictionary       # the room's layout square {x, y, w, h}, in cells
var _tick := 0.0
var _stat := 0.0
var _here := {}                   # kit player id -> true, while in the room
var _slots: Array = []            # ContinuumVisitor nodes (server copies)
var _visitors := {}               # address -> {slot, label}


static func from_cmdline() -> Dictionary:
	var a := CmdlineUtils.get_parsed_args()
	if not a.has("continuum-relay"):
		return {}
	var path: String = a.get("continuum-key", a.get("continuum-seed-file", ""))
	var seed := ContinuumServer.read_key_file(path)
	if seed.is_empty():
		push_error("ContinuumBridge: --continuum-key must name a key file with a \"seed\" (user:// or an absolute path)")
		return {}
	return {"relay": a["continuum-relay"], "seed": seed, "room": a.get("continuum-room", "")}


func setup(z: ContinuumZone, cfg: Dictionary, slots: Array) -> bool:
	zone = z
	_slots = slots
	room = cfg.room if cfg.room != "" else z.shared_room
	for r in z.world_layout.places:
		if r.place == room:
			room_cells = r
	if room_cells.is_empty():
		push_error("ContinuumBridge: no room '%s' in this world" % room)
		return false
	link = ContinuumServerLink.new()
	link.name = "Link"
	link.heartbeat = 5.0        # a frozen relay is noticed in ~10 s, not never
	link.join_timeout = 10.0
	link.bbcode_handles = false  # handles go into a plain Label
	add_child(link)
	link.welcome.connect(func(m): _log("in %s with %s" % [link.place, ", ".join(PackedStringArray(m.get("servers", [])))]))
	link.entered.connect(_visitor_enter)
	link.moved.connect(_visitor_move)
	link.exited.connect(func(m): _visitor_exit(str(m.get("player", ""))))
	link.acted.connect(_visitor_act)
	link.relay_error.connect(func(m): _log("relay says %s" % str(m.get("error")).left(80)))
	link.disconnected.connect(func(code): _log("relay lost (%d); the link reconnects" % code))
	var place_ref := "%s/world:%s" % [z.world.game, z.world.id]
	if not link.start(cfg.relay, place_ref, NAME, cfg.seed, VISITOR_VERBS):
		return false
	_log("joining %s (room %s) on %s as %s" % [place_ref, room, cfg.relay, NAME])
	return true


func _process(delta: float) -> void:
	_stat += delta
	if _stat > 15.0 and link.sign_ms_avg() > 0.0:
		_stat = 0.0
		_log("sign avg %.1f ms" % link.sign_ms_avg())
	_tick += delta
	if _tick >= SEND_EVERY:
		_tick = 0.0
		_send_players()


# ---- our players -> the shared place

## The link skips small moves and re-sends everyone after a reconnect; we only say who is where.
func _send_players() -> void:
	var now := {}
	for c in zone.get_children():
		if not (c is Player) or c.player_resource == null:
			continue
		var at = _at_of(c.global_position)
		if at == null:
			continue
		var id := "c%d" % c.player_resource.player_id
		now[id] = true
		if not _here.has(id):
			link.enter(id, ContinuumRecords.safe_text(c.display_name, 32), LOOK)
		link.move(id, room, at)
	for id in _here:
		if not now.has(id):
			link.exit(id)
	_here = now


## Pixel position → `at` in the shared room (0..1 seen from above), or null if outside it.
func _at_of(p: Vector2):
	var r := room_cells
	var cx := p.x / ContinuumZone.CELL
	var cy := p.y / ContinuumZone.CELL
	if cx < r.x or cy < r.y or cx >= r.x + r.w or cy >= r.y + r.h:
		return null
	return Vector2(clampf((cx - r.x - 0.5) / (r.w - 1), 0, 1), clampf((cy - r.y - 0.5) / (r.h - 1), 0, 1))


func _px_of(at) -> Vector2:
	var r := room_cells
	var ax := clampf(float(at.get("x", 0.5)), 0, 1)
	var ay := clampf(float(at.get("y", 0.5)), 0, 1)
	return Vector2((r.x + 0.5 + ax * (r.w - 1)) * ContinuumZone.CELL, (r.y + 0.5 + ay * (r.h - 1)) * ContinuumZone.CELL)


# ---- the shared place -> visitors in our room

func _visitor_enter(m: Dictionary) -> void:
	var who := str(m.get("player", ""))
	if who.is_empty() or _visitors.has(who):
		return
	var free := -1
	for i in _slots.size():
		if not _visitors.values().any(func(v): return v.slot == i):
			free = i
			break
	if free < 0:
		return   # room is full of visitors; extra ones simply aren't shown
	_visitors[who] = {"slot": free, "label": "%s · %s" % [ContinuumRecords.safe_text(m.get("handle", who), 24), ContinuumServer.home_server(who)]}
	_log("visitor %s entered" % who.left(40))
	_visitor_move(m)


func _visitor_move(m: Dictionary) -> void:
	var who := str(m.get("player", ""))
	if not _visitors.has(who):
		return
	var v: Dictionary = _visitors[who]
	var s: ContinuumVisitor = _slots[v.slot]
	var in_room: bool = m.get("place") == room or m.get("place") == null
	var at = m.get("at")
	var pos := _px_of(at if typeof(at) == TYPE_DICTIONARY else {})
	_mark(s, ":flipped", pos.x < s.position.x)
	_mark(s, ":position", pos)
	_mark(s, ":display_name", v.label if in_room else "")


func _visitor_exit(who: String) -> void:
	if not _visitors.has(who):
		return
	_mark(_slots[_visitors[who].slot], ":display_name", "")
	_visitors.erase(who)
	_log("visitor %s left" % who.left(40))


## The link only passes verbs on our visitor list (the relay filters first).
func _visitor_act(m: Dictionary) -> void:
	var who := str(m.get("player", ""))
	if not _visitors.has(who):
		return
	zone.replicated_props_container.queue_op_by_node(_slots[_visitors[who].slot], "rp_act", [str(m.verb)])
	_log("%s: %s" % [who.left(40), m.verb])


func _mark(s: ContinuumVisitor, path: String, value: Variant) -> void:
	s.set_indexed(NodePath(path.trim_prefix(":")), value)
	zone.replicated_props_container.mark_by_node(s, PathRegistry.id_of(path), value)


func _log(s: String) -> void:
	print("[continuum] ", s)
