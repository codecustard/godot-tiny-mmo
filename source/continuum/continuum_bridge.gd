class_name ContinuumBridge
extends Node
## World server only: joins a Continuum shared place (server mode, docs/mmo.md) for
## the ContinuumZone it lives in. Kit players standing in the shared room go out as
## enter/move/exit; players of other servers come back as ContinuumVisitor figures.
## Visitors may move, wave and jump; nothing else (chat off, no combat, no trade).
## Off unless the world server is started with
##   --continuum-relay=ws://host:port --continuum-seed-file=/path/to/key.json
## (key file: {"seed": "<base64url 32 bytes>"}, server-side only, never in a client build).

const NAME := "tiny"
const VISITOR_VERBS := ["wave", "jump"]
const SEND_EVERY := 0.25   # seconds between move checks (4 Hz)
const MIN_STEP := 0.01     # smallest change in `at` worth sending
const RECONNECT := 5.0
const LOOK := {"shape": "knight", "colors": ["#7a8fa6", "#c9a46a"], "description": "a small armored adventurer"}

var zone: ContinuumZone
var place_ref := ""
var room := ""
var room_cells: Dictionary       # the room's layout square {x, y, w, h}, in cells
var relay_url := ""
var seed := PackedByteArray()
var pub := PackedByteArray()
var rules: Array

var ws := WebSocketPeer.new()
var gen := 0                      # connection generation; n restarts per connection
var n := 0
var joined := false
var _retry := 0.0
var _tick := 0.0
var _stat := 0.0
var _sent := {}                   # kit player id -> last `at` sent (Vector2)
var _slots: Array = []            # ContinuumVisitor nodes (server copies)
var _visitors := {}               # address -> {slot, handle, server}

# Signing runs on its own thread (~20 ms a sign); the main loop only queues and sends.
var _thread: Thread
var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _jobs: Array = []             # [gen, n, body]
var _done: Array = []             # [gen, text]
var _quit := false
var sign_us: Array = []           # last sign timings (µs)
var log_lines := 0


static func from_cmdline() -> Dictionary:
	var a := CmdlineUtils.get_parsed_args()
	if not a.has("continuum-relay"):
		return {}
	var key = JSON.parse_string(FileAccess.get_file_as_string(a.get("continuum-seed-file", "")))
	if typeof(key) != TYPE_DICTIONARY or not key.has("seed"):
		push_error("ContinuumBridge: --continuum-seed-file must be a JSON file with a base64url \"seed\"")
		return {}
	return {"relay": a["continuum-relay"], "seed": key.seed, "room": a.get("continuum-room", "")}


func setup(z: ContinuumZone, cfg: Dictionary, slots: Array) -> bool:
	zone = z
	_slots = slots
	place_ref = "%s/world:%s" % [z.world.game, z.world.id]
	room = cfg.room if cfg.room != "" else z.shared_room
	for r in z.world_layout.places:
		if r.place == room:
			room_cells = r
	if room_cells.is_empty():
		push_error("ContinuumBridge: no room '%s' in %s" % [room, place_ref])
		return false
	seed = ContinuumTakeout.b64url(cfg.seed)
	if seed.size() != 32:
		push_error("ContinuumBridge: seed must be 32 bytes")
		return false
	pub = ContinuumEd25519.public_key(seed)   # also builds the shared tables, before the thread starts
	ContinuumServer.make_envelope("warm/world:up", NAME, 0, "2026-01-01T00:00:00Z", "{}", seed, pub)
	rules = ContinuumServer.visitor_rules(VISITOR_VERBS)
	relay_url = cfg.relay
	_thread = Thread.new()
	_thread.start(_sign_loop)
	_connect()
	_log("joining %s (room %s) on %s as %s" % [place_ref, room, relay_url, NAME])
	return true


func _exit_tree() -> void:
	if _thread:
		_mutex.lock()
		_quit = true
		_mutex.unlock()
		_sem.post()
		_thread.wait_to_finish()


func _connect() -> void:
	gen += 1
	n = 0
	joined = false
	_sent.clear()
	ws = WebSocketPeer.new()
	ws.connect_to_url(relay_url)


func _send(msg: Dictionary) -> void:
	_mutex.lock()
	_jobs.append([gen, n, JSON.stringify(msg)])
	_mutex.unlock()
	n += 1
	_sem.post()


func _sign_loop() -> void:
	while true:
		_sem.wait()
		_mutex.lock()
		if _quit:
			_mutex.unlock()
			return
		var job: Array = _jobs.pop_front() if not _jobs.is_empty() else []
		_mutex.unlock()
		if job.is_empty():
			continue
		var t0 := Time.get_ticks_usec()
		var at := Time.get_datetime_string_from_system(true) + "Z"
		var env := ContinuumServer.make_envelope(place_ref, NAME, job[1], at, job[2], seed, pub)
		var us := Time.get_ticks_usec() - t0
		_mutex.lock()
		_done.append([job[0], JSON.stringify(env)])
		sign_us.append(us)
		if sign_us.size() > 200:
			sign_us.pop_front()
		_mutex.unlock()


func _process(delta: float) -> void:
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_CLOSED:
		joined = false
		_retry += delta
		if _retry > RECONNECT:
			_retry = 0.0
			_log("relay closed (%d); reconnecting" % ws.get_close_code())
			_connect()
		return
	if st != WebSocketPeer.STATE_OPEN:
		return
	if n == 0:
		_send({"t": "join", "visitors": rules})
	# Signed envelopes, in order; drop ones from an older connection.
	_mutex.lock()
	var ready := _done.duplicate()
	_done.clear()
	_mutex.unlock()
	for d in ready:
		if d[0] == gen:
			ws.send_text(d[1])
	while ws.get_available_packet_count() > 0:
		var m = JSON.parse_string(ws.get_packet().get_string_from_utf8())
		if typeof(m) == TYPE_DICTIONARY:
			_on_relay(m)
	_stat += delta
	if _stat > 15.0 and not sign_us.is_empty():
		_stat = 0.0
		_log("sign avg %.1f ms over last %d" % [sign_ms_avg(), sign_us.size()])
	if joined:
		_tick += delta
		if _tick >= SEND_EVERY:
			_tick = 0.0
			_send_players()


# ---- our players -> the shared place

func _send_players() -> void:
	var here := {}
	for c in zone.get_children():
		if not (c is Player) or c.player_resource == null:
			continue
		var at = _at_of(c.global_position)
		if at == null:
			continue
		var id := "c%d" % c.player_resource.player_id
		here[id] = true
		var v := Vector2(at.x, at.y)
		if not _sent.has(id):
			_send({"t": "enter", "player": id, "handle": ContinuumZone.ContinuumApi.safe_text(c.display_name, 32), "look": LOOK})
			_send({"t": "move", "player": id, "place": room, "at": at})
			_sent[id] = v
		elif _sent[id].distance_to(v) >= MIN_STEP:
			_send({"t": "move", "player": id, "place": room, "at": at})
			_sent[id] = v
	for id in _sent.keys():
		if not here.has(id):
			_send({"t": "exit", "player": id})
			_sent.erase(id)


## Pixel position → `at` in the shared room (0..1 seen from above), or null if outside it.
func _at_of(p: Vector2):
	var r := room_cells
	var cx := p.x / ContinuumZone.CELL
	var cy := p.y / ContinuumZone.CELL
	if cx < r.x or cy < r.y or cx >= r.x + r.w or cy >= r.y + r.h:
		return null
	return {"x": snappedf(clampf((cx - r.x - 0.5) / (r.w - 1), 0, 1), 0.001), "y": snappedf(clampf((cy - r.y - 0.5) / (r.h - 1), 0, 1), 0.001)}


func _px_of(at) -> Vector2:
	var r := room_cells
	var ax := clampf(float(at.get("x", 0.5)), 0, 1)
	var ay := clampf(float(at.get("y", 0.5)), 0, 1)
	return Vector2((r.x + 0.5 + ax * (r.w - 1)) * ContinuumZone.CELL, (r.y + 0.5 + ay * (r.h - 1)) * ContinuumZone.CELL)


# ---- the shared place -> visitors in our room

func _on_relay(m: Dictionary) -> void:
	match m.get("t"):
		"welcome":
			joined = true
			_log("in %s with %s" % [place_ref, ", ".join(PackedStringArray(m.get("servers", [])))])
			for v in _visitors.keys():
				_visitor_exit(v)
			for p in m.get("players", []):
				_visitor_enter(p)
		"entered":
			_visitor_enter(m)
		"moved":
			_visitor_move(m)
		"exited":
			_visitor_exit(str(m.get("player", "")))
		"acted":
			var who := str(m.get("player", ""))
			if not _visitors.has(who):
				return
			# The relay already filtered by our rules; we check again (0010).
			if ContinuumServer.visitor_action(rules, {"t": "act", "verb": m.get("verb")}) != "apply":
				_log("ignored %s from %s (not a visitor verb here)" % [str(m.get("verb")).left(32), who.left(40)])
				return
			var s: ContinuumVisitor = _slots[_visitors[who].slot]
			zone.replicated_props_container.queue_op_by_node(s, "rp_act", [str(m.verb)])
			_log("%s: %s" % [who.left(40), m.verb])
		"error":
			_log("relay says %s" % str(m.get("error")).left(80))


func _visitor_enter(m: Dictionary) -> void:
	var who := str(m.get("player", ""))
	var home := ContinuumServer.home_server(who)
	if who.is_empty() or home == NAME or _visitors.has(who):
		return
	var free := -1
	for i in _slots.size():
		if not _visitors.values().any(func(v): return v.slot == i):
			free = i
			break
	if free < 0:
		return   # room is full of visitors; extra ones simply aren't shown
	var handle := ContinuumZone.ContinuumApi.safe_text(m.get("handle", who), 24)
	_visitors[who] = {"slot": free, "label": "%s · %s" % [handle, home]}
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
	s.position = pos
	_mark(s, ":position", pos)
	_mark(s, ":display_name", v.label if in_room else "")


func _visitor_exit(who: String) -> void:
	if not _visitors.has(who):
		return
	var s: ContinuumVisitor = _slots[_visitors[who].slot]
	_mark(s, ":display_name", "")
	_visitors.erase(who)
	_log("visitor %s left" % who.left(40))


func _mark(s: ContinuumVisitor, path: String, value: Variant) -> void:
	s.set_indexed(NodePath(path.trim_prefix(":")), value)
	zone.replicated_props_container.mark_by_node(s, PathRegistry.id_of(path), value)


func sign_ms_avg() -> float:
	_mutex.lock()
	var a := sign_us.duplicate()
	_mutex.unlock()
	if a.is_empty():
		return 0.0
	var t := 0
	for x in a:
		t += x
	return t / 1000.0 / a.size()


func _log(s: String) -> void:
	print("[continuum] ", s)
