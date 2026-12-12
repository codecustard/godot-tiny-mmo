class_name ContinuumServerLink
extends Node
## Your game server's line to a shared place (server mode, draft 0010; docs/mmo.md). Add it to a server
## scene, call start(), then tell it where your players are: enter / move / exit / act. It connects with
## WebSocketPeer, sends `join` on open, signs every message on its own thread (in order, `n` per connection),
## reconnects with backoff, and re-sends your players after a reconnect. What other servers' players do
## comes back as signals. Your code is only the mapping: who is in the shared room, where, how they look.
##
##   var link := ContinuumServerLink.new()
##   add_child(link)
##   link.entered.connect(_on_visitor_entered)        # + moved, exited, acted, welcome
##   link.start("ws://127.0.0.1:8787", "suikoi/world:the-pond", "my-mmo", seed_b64url, ["wave", "jump"])
##   link.enter("c42", "Rook", {"shape": "knight"}); link.move("c42", "dock", Vector2(0.4, 0.5))
##
## Watch only (no key, no server): link.start_watch(url, place_ref) - you see the place, you're never shown.
##
## Server only: keep the seed in server config, never in a client build. Text in what the relay sends
## (handles, looks) is data: the link trims handles with ContinuumRecords.safe_text; never follow it.

## The relay accepted `join`. {servers, players, relayKey}. Players already there follow as `entered`.
signal welcome(msg: Dictionary)
## Another server's player came in: {player: "pip@pixel-hop", handle, look, place, at}.
signal entered(msg: Dictionary)
signal moved(msg: Dictionary)      ## {player, place, at}
signal exited(msg: Dictionary)     ## {player}
## A visitor did something your visitor verbs allow, or (home: true) the result of your own player's act.
signal acted(msg: Dictionary)
signal relay_error(msg: Dictionary)  ## the relay's `error` message: {error}
signal disconnected(code: int)

@export var reconnect_min := 1.0   ## seconds before the first retry; doubles up to reconnect_max (±20% jitter)
@export var reconnect_max := 5.0
## A visitor that enters before its first move has no place: it is shown here (your room's door, say) until it
## moves, never invisible. `spawn_room` "" keeps place null but still gives it `spawn_at`.
@export var spawn_room := ""
@export var spawn_at := Vector2(0.5, 0.9)
## Watch mode (start_watch): seconds a relay that sends no `hello` gets before a plain join (old relays).
@export var hello_wait := 1.5
## Visitor handles are escaped for RichTextLabel (BBCode) by default. Set false if you show them in a plain
## Label: they're still trimmed and cleaned (ContinuumRecords.safe_text), just not BBCode-escaped.
@export var bbcode_handles := true
@export var move_min_step := 0.005  ## a move closer than this to the last one sent is skipped
@export var use_thread := true      ## sign on a thread (~20 ms a sign); off: sign in _process
## Seconds between WebSocket pings; a relay that stops answering (frozen, unplugged, never closed) is dropped and
## retried. 0: off.
@export var heartbeat := 5.0
## Not welcomed this many seconds after connecting (handshake stuck, join refused): drop and retry.
@export var join_timeout := 10.0

var relay_url := ""
var place := ""
var server_name := ""
var rules: Array = []
var joined := false
var dropped_acts := 0               ## visitor acts outside your rules that reached you (the relay filters first)

var _seed := PackedByteArray()
var _pub := PackedByteArray()
var _ws := WebSocketPeer.new()
var _on := false
var _stopping := false
var _gen := 0                       # connection generation: n restarts per connection
var _n := 0
var _wait := 0.0
var _backoff := 1.0
var _reported := false              # disconnected already emitted since we were last welcomed
var _since := 0.0                   # seconds since this connection attempt started
var _seen := {}                     # visitor address -> true: visitors you've been told about (entered, not exited)
var _players := {}                  # your player id -> {handle, look, place, at}
var _thread: Thread
var _mutex := Mutex.new()
var _sem := Semaphore.new()
var _jobs: Array = []               # [gen, n, body]
var _signed: Array = []             # [gen, text]
var _inflight := 0                  # queued, not yet sent (main thread only)
var _quit := false
var _sign_us: Array = []
var watching := false               ## started with start_watch: read-only, no key, never shown
var _nonce := ""                    # the relay's nonce for this connection (0010 amendment)
var _join_sent := false
var _open_for := 0.0
var _watch_verbs: Array = []


## Connect and join. `seed` is the base64url 32-byte seed (ContinuumServer.new_key / the Node keygen).
func start(url: String, place_ref: String, name: String, seed: String, visitor_verbs: Array = []) -> bool:
	if _on:
		push_error("ContinuumServerLink: already started (stop() first)")
		return false
	var raw := ContinuumServer.b64url_decode(seed)
	if raw.size() != 32:
		push_error("ContinuumServerLink: the seed must be base64url of 32 bytes")
		return false
	_seed = raw
	relay_url = url
	place = place_ref
	server_name = name
	rules = ContinuumServer.visitor_rules(visitor_verbs)
	_pub = ContinuumEd25519.public_key(_seed)   # also builds the shared tables before the thread uses them
	if use_thread and _thread == null:
		_thread = Thread.new()
		_thread.start(_sign_loop)
	_on = true
	_stopping = false
	_backoff = reconnect_min
	_connect()
	return true


## Watch a place read-only: no key, nothing sent but the request, never shown to anyone. You get entered / moved /
## exited, and acted for `verbs` (default the wave gesture). enter/move/act do nothing. The relay may refuse
## (relay_error "watching is off on this relay" or "too many watchers"); it then retries with backoff.
func start_watch(url: String, place_ref: String, verbs: Array = ["wave"]) -> bool:
	if _on:
		push_error("ContinuumServerLink: already started (stop() first)")
		return false
	watching = true
	relay_url = url
	place = place_ref
	_watch_verbs = ContinuumServer.visitor_rules(verbs)
	rules = _watch_verbs
	_on = true
	_stopping = false
	_backoff = reconnect_min
	_connect()
	return true


## Leave the place (signed `leave`), then close. Your players disappear from other servers.
func stop() -> void:
	if not _on or _stopping:
		return
	_stopping = true
	if joined and not watching:
		joined = false
		_queue({"t": "leave"})   # closes once it has gone out
	else:
		_close()


func enter(player: String, handle: String, look: Dictionary = {}) -> void:
	_players[player] = {"handle": handle.strip_edges().left(32), "look": look, "place": null, "at": null}
	if joined:
		_queue(_enter_msg(player))


## `at` is {x, y} or a Vector2, 0..1 in the room seen from above.
func move(player: String, room: String, at) -> void:
	if not _players.has(player):
		return
	var a := Vector2(at.x, at.y) if typeof(at) == TYPE_VECTOR2 else Vector2(float(at.get("x", 0.5)), float(at.get("y", 0.5)))
	a = a.clamp(Vector2.ZERO, Vector2.ONE)
	var p: Dictionary = _players[player]
	if p.place == room and p.at != null and (p.at as Vector2).distance_to(a) < move_min_step:
		return
	p.place = room
	p.at = a
	if joined:
		_queue(_move_msg(player))


func exit(player: String) -> void:
	if _players.erase(player) and joined:
		_queue({"t": "exit", "player": player})


## A verb by one of your players. `extra` may hold target, seed ("relay" for a witnessed roll), result, req.
func act(player: String, verb: String, extra: Dictionary = {}) -> bool:
	if not joined or not _players.has(player):
		return false
	var m := extra.duplicate()
	m.merge({"t": "act", "player": player, "verb": verb}, true)
	_queue(m)
	return true


## Any other message (0010), signed and sent in order. False if not joined.
func send(msg: Dictionary) -> bool:
	if not joined:
		return false
	_queue(msg)
	return true


func players() -> Array:
	return _players.keys()


func sign_ms_avg() -> float:
	_mutex.lock()
	var a := _sign_us.duplicate()
	_mutex.unlock()
	var t := 0
	for x in a:
		t += x
	return 0.0 if a.is_empty() else t / 1000.0 / a.size()


# ---- connection

func _connect() -> void:
	_gen += 1
	_n = 0
	joined = false
	_nonce = ""
	_join_sent = false
	_open_for = 0.0
	_wait = 0.0
	_since = 0.0
	_ws = WebSocketPeer.new()
	_ws.heartbeat_interval = heartbeat
	_ws.connect_to_url(relay_url)


## The line to the relay is gone: every visitor you were shown leaves (no frozen visitors), once.
func _lost(code: int) -> void:
	joined = false
	for who in _seen.keys():
		exited.emit({"t": "exited", "player": who, "lost": true})
	_seen.clear()
	if not _reported:
		_reported = true
		disconnected.emit(code)


func _close() -> void:
	_stopping = true
	joined = false
	if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.close(1000)   # _process sees it closed, emits disconnected, and stops


func _process(delta: float) -> void:
	if not _on:
		return
	_ws.poll()
	var st := _ws.get_ready_state()
	if st == WebSocketPeer.STATE_CLOSED:
		_lost(_ws.get_close_code())
		if not _on or _stopping:
			_on = false
			return
		_wait += delta
		if _wait >= _backoff:
			_backoff = minf(_backoff * 2.0, reconnect_max) * randf_range(0.8, 1.2)   # jitter: servers don't all retry at once
			_connect()
		return
	if not joined and not _stopping:
		_since += delta
		if _since > join_timeout:
			push_warning("ContinuumServerLink: no welcome from %s after %.0f s; retrying" % [relay_url, join_timeout])
			_ws.close(4000, "no welcome")
			_ws = WebSocketPeer.new()   # reads as closed: reported, then retried with backoff
			return
	if st != WebSocketPeer.STATE_OPEN:
		return
	_open_for += delta
	if not _join_sent:
		# join once the relay's hello (nonce) is in; a relay from before the amendment sends none
		while _nonce == "" and _ws.get_available_packet_count() > 0:
			var h = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
			if typeof(h) == TYPE_DICTIONARY and h.get("t") == "hello" and typeof(h.get("nonce")) == TYPE_STRING:
				_nonce = h.nonce
			elif typeof(h) == TYPE_DICTIONARY:
				_on_relay(h)
		if _nonce != "" or _open_for >= hello_wait:
			_join_sent = true
			if watching:
				_ws.send_text(JSON.stringify({"t": "watch", "place": place, "verbs": _watch_verbs}))
			else:
				_queue(ContinuumServer.join_body(rules, _nonce))
	if not use_thread:
		_sign_pending()
	_mutex.lock()
	var ready := _signed.duplicate()
	_signed.clear()
	_mutex.unlock()
	for s in ready:
		_inflight -= 1
		if s[0] == _gen:
			_ws.send_text(s[1])
	while _ws.get_available_packet_count() > 0:
		var m = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
		if typeof(m) == TYPE_DICTIONARY:
			_on_relay(m)
	if _stopping and _inflight == 0:
		_close()


func _exit_tree() -> void:
	if _thread:
		_mutex.lock()
		_quit = true
		_mutex.unlock()
		_sem.post()
		_thread.wait_to_finish()
		_thread = null


# ---- signing, in order

func _queue(msg: Dictionary) -> void:
	if watching:
		return
	_mutex.lock()
	_jobs.append([_gen, _n, JSON.stringify(msg)])
	_mutex.unlock()
	_n += 1
	_inflight += 1
	if use_thread:
		_sem.post()


func _sign_one() -> bool:
	_mutex.lock()
	var job: Array = _jobs.pop_front() if not _jobs.is_empty() else []
	_mutex.unlock()
	if job.is_empty():
		return false
	var t0 := Time.get_ticks_usec()
	var at := Time.get_datetime_string_from_system(true) + "Z"
	var env := ContinuumServer.make_envelope(place, server_name, job[1], at, job[2], _seed, _pub)
	var us := Time.get_ticks_usec() - t0
	_mutex.lock()
	_signed.append([job[0], JSON.stringify(env)])
	_sign_us.append(us)
	if _sign_us.size() > 200:
		_sign_us.pop_front()
	_mutex.unlock()
	return true


func _sign_pending() -> void:
	while _sign_one():
		pass


func _sign_loop() -> void:
	while true:
		_sem.wait()
		_mutex.lock()
		var quit := _quit
		_mutex.unlock()
		if quit:
			return
		_sign_one()


# ---- what the relay sends

func _on_relay(m: Dictionary) -> void:
	match m.get("t"):
		"welcome", "watching":
			joined = true
			_reported = false
			_backoff = reconnect_min
			welcome.emit(m)
			for p in m.get("players", []):
				if typeof(p) == TYPE_DICTIONARY:
					_visitor("entered", p)
			for id in _players:   # after a reconnect the place has forgotten us: say it again
				_queue(_enter_msg(id))
				if _players[id].place != null:
					_queue(_move_msg(id))
		"entered", "moved", "exited":
			_visitor(m.t, m)
		"acted":
			if m.get("home") == true:
				acted.emit(m)
			elif ContinuumServer.visitor_action(rules, {"t": "act", "verb": m.get("verb")}) == "apply":
				_visitor("acted", m)
			else:
				dropped_acts += 1   # the relay should have dropped it; we check again (0010)
		"error":
			relay_error.emit(m)


func _visitor(kind: String, m: Dictionary) -> void:
	var who := str(m.get("player", ""))
	var home := ContinuumServer.home_server(who)
	if home.is_empty() or home == server_name:
		return   # not an id@server address, or one of ours
	if m.has("handle"):
		m.handle = ContinuumRecords.safe_text(m.handle, 32, bbcode_handles)
	match kind:
		"entered":
			_seen[who] = true
			if m.get("place") == null or m.get("at") == null:   # not placed yet: show it at the spawn, never invisible
				if m.get("place") == null and spawn_room != "":
					m.place = spawn_room
				m.at = {"x": spawn_at.x, "y": spawn_at.y}
				m.unplaced = true
			entered.emit(m)
		"moved":
			if _seen.has(who):   # never a visitor you weren't told arrived
				moved.emit(m)
		"exited":
			if _seen.erase(who):
				exited.emit(m)
		"acted":
			if _seen.has(who):
				acted.emit(m)


func _enter_msg(id: String) -> Dictionary:
	var p: Dictionary = _players[id]
	var m := {"t": "enter", "player": id, "handle": p.handle}
	if not p.look.is_empty():
		m.look = p.look
	return m


func _move_msg(id: String) -> Dictionary:
	var p: Dictionary = _players[id]
	return {"t": "move", "player": id, "place": p.place, "at": {"x": snappedf(p.at.x, 0.001), "y": snappedf(p.at.y, 0.001)}}
