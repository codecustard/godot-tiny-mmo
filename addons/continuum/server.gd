class_name ContinuumServer
extends RefCounted
## Server mode (draft proposal 0010): a game server joins a shared place for its players.
## Same rules as packages/world/src/server.ts; walkthrough in docs/mmo.md. Pure GDScript.
## Signing uses ContinuumEd25519 with your server's 32-byte seed: keep it on the server only.

const BODY_BYTES := 8 * 1024
const VISITOR_VERBS := 32
const _NAME := "^[a-z0-9][a-z0-9-]{0,63}$"
const _VERB := "^([a-z0-9][a-z0-9-]{0,63}/)?[a-z0-9][a-z0-9-]{0,63}$"
const _RFC3339 := "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]{1,9})?(Z|[+-][0-9]{2}:[0-9]{2})$"
static var _re := {}


static func _match(s, pattern: String) -> bool:
	if typeof(s) != TYPE_STRING:
		return false
	if not _re.has(pattern):
		var r := RegEx.new()
		r.compile(pattern)
		_re[pattern] = r
	return _re[pattern].search(s) != null


## The exact text a server signs: these lines joined by "\n", the body last, as sent.
static func message(place: String, from: String, n: int, at: String, body: String) -> String:
	return "\n".join(["continuum.server/0", place, from, str(n), at, body])


## A signed envelope for one message. body: the message as JSON text. n must rise each message (per connection).
## pub: the seed's public key (ContinuumEd25519.public_key(seed), computed once) halves the signing time.
static func make_envelope(place: String, from: String, n: int, at: String, body: String, seed: PackedByteArray, pub: PackedByteArray = PackedByteArray()) -> Dictionary:
	var sig := ContinuumEd25519.sign(message(place, from, n, at, body).to_utf8_buffer(), seed, pub)
	return {"v": "continuum.server/0", "place": place, "from": from, "n": n, "at": at, "body": body, "sig": b64url_encode(sig)}


## Check one envelope against the place list {place, servers: [{name, key}]} and the last counter seen on that
## connection. Returns {ok, t, body} or {ok: false, error}: malformed, unsigned, wrong-place, unknown-server,
## bad-signature, replay or bad-body (the first that applies).
static func check_envelope(e, list: Dictionary, last_n: int = -1) -> Dictionary:
	if typeof(e) != TYPE_DICTIONARY or e.get("v") != "continuum.server/0" or typeof(e.get("place")) != TYPE_STRING \
			or not _match(e.get("from"), _NAME) or not _is_count(e.get("n")) or not _match(e.get("at"), _RFC3339) \
			or typeof(e.get("body")) != TYPE_STRING or (e.body as String).to_utf8_buffer().size() > BODY_BYTES:
		return {"ok": false, "error": "malformed"}
	if typeof(e.get("sig")) != TYPE_STRING or e.sig == "":
		return {"ok": false, "error": "unsigned"}
	if e.place != list.get("place"):
		return {"ok": false, "error": "wrong-place"}
	var key := PackedByteArray()
	var found := false
	for s in list.get("servers", []):
		if typeof(s) == TYPE_DICTIONARY and s.get("name") == e.from:
			found = true
			key = b64url_decode(str(s.get("key", "")))
			break
	if not found:
		return {"ok": false, "error": "unknown-server"}
	var n := int(e.n)
	var sig := b64url_decode(str(e.sig))
	if key.size() != 32 or sig.size() != 64 or not ContinuumEd25519.verify(message(e.place, e.from, n, e.at, e.body).to_utf8_buffer(), sig, key):
		return {"ok": false, "error": "bad-signature"}
	if n <= last_n:
		return {"ok": false, "error": "replay"}
	var body = JSON.parse_string(e.body)
	if typeof(body) != TYPE_DICTIONARY or typeof(body.get("t")) != TYPE_STRING:
		return {"ok": false, "error": "bad-body"}
	return {"ok": true, "t": body.t, "body": body}


## A player's address in a shared place ("pip@birdpals"), or "" if id or server isn't a slug.
static func player_address(id: String, server: String) -> String:
	return "%s@%s" % [id, server] if _match(id, _NAME) and _match(server, _NAME) else ""


## The home server of an address ("pip@birdpals" -> "birdpals"), or "".
static func home_server(address: String) -> String:
	var at := address.find("@")
	if at < 0 or not _match(address.substr(0, at), _NAME) or not _match(address.substr(at + 1), _NAME):
		return ""
	return address.substr(at + 1)


## "apply" or "ignore" by your visitor rules: enter/exit/move apply; an act applies only if its verb is listed.
static func visitor_action(rules: Array, msg: Dictionary) -> String:
	var t = msg.get("t")
	if t == "enter" or t == "exit" or t == "move":
		return "apply"
	if t == "act" and _match(msg.get("verb"), _VERB):
		return "apply" if rules.has(msg.verb) else "ignore"
	return "ignore"


## Your visitor rules as you declare them in join: valid verbs only, no repeats, at most 32.
static func visitor_rules(v) -> Array:
	var out := []
	if typeof(v) != TYPE_ARRAY:
		return out
	for x in v:
		if _match(x, _VERB) and not out.has(x):
			out.append(x)
	return out.slice(0, VISITOR_VERBS)


## base64url without padding (keys and signatures).
static func b64url_encode(raw: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(raw).replace("+", "-").replace("/", "_").replace("=", "")


## Decode base64url (padding optional). Empty on bad input. (ContinuumTakeout.b64url is the same function.)
static func b64url_decode(s: String) -> PackedByteArray:
	if not _match(s, "^[A-Za-z0-9_-]*={0,2}$"):
		return PackedByteArray()
	var t := s.trim_suffix("=").trim_suffix("=").replace("-", "+").replace("_", "/")
	if t.length() % 4 == 1:
		return PackedByteArray()
	while t.length() % 4 != 0:
		t += "="
	return Marshalls.base64_to_raw(t)


## A new server key: {name, seed, key}, the same JSON as `node packages/relay/bin/game-server.ts --keygen`.
## Keep `seed` secret (server config only); put {name, key} in the place list.
static func new_key(name: String) -> Dictionary:
	var seed := Crypto.new().generate_random_bytes(32)
	return {"name": name, "seed": b64url_encode(seed), "key": b64url_encode(ContinuumEd25519.public_key(seed))}


## new_key written to `dir` (default user://, outside the project, never exported) as continuum-<name>-<time>.key.
## Returns {path, name, key}, or {} if it couldn't write. The editor menu (Project > Tools) uses this.
static func write_new_key(name: String, dir := "user://") -> Dictionary:
	var slug := RegEx.create_from_string("[^a-z0-9-]+").sub(name.to_lower(), "-", true).trim_prefix("-").trim_suffix("-").left(64)
	var k := new_key(slug if _match(slug, _NAME) else "my-game")
	var path := dir.path_join("continuum-%s-%d.key" % [k.name, Time.get_unix_time_from_system()])
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {}
	f.store_string(JSON.stringify(k))
	f.close()
	return {"path": path, "name": k.name, "key": k.key}


## The seed from a key file ({"seed": "<base64url>"}, as new_key or the Node keygen write). Empty if unreadable.
static func read_key_file(path: String) -> String:
	var k = JSON.parse_string(FileAccess.get_file_as_string(path))
	return str(k.seed) if typeof(k) == TYPE_DICTIONARY and typeof(k.get("seed")) == TYPE_STRING else ""


static func _is_count(v) -> bool:
	if typeof(v) == TYPE_INT:
		return v >= 0
	return typeof(v) == TYPE_FLOAT and is_finite(v) and floor(v) == v and v >= 0 and v <= 9007199254740991.0


## 0010 amendment: a `join` is fresh only for its connection. The relay sends {t: "hello", nonce} on connect;
## the join body carries that nonce and the envelope's `at` is within JOIN_WINDOW_S of the relay's clock.
const JOIN_WINDOW_S := 60


## The join body a server signs: its visitor verbs and the relay's nonce for this connection ("" = none, old relays).
static func join_body(visitors: Array, nonce := "") -> Dictionary:
	var b := {"t": "join", "visitors": visitors}
	if nonce != "":
		b["nonce"] = nonce
	return b


## Seconds since 1970 for an RFC 3339 time, or NAN if it isn't one.
static func unix_time(at) -> float:
	if typeof(at) != TYPE_STRING or not _match(at, _RFC3339):
		return NAN
	var s: String = at
	var off := 0
	if not s.ends_with("Z"):
		var sign := 1 if s[s.length() - 6] == "+" else -1
		off = sign * (int(s.substr(s.length() - 5, 2)) * 3600 + int(s.substr(s.length() - 2, 2)) * 60)
	var base := s.substr(0, 19)
	var frac := 0.0
	var dot := s.find(".")
	if dot == 19:
		var digits := ""
		var k := 20
		while k < s.length() and s[k] >= "0" and s[k] <= "9":
			digits += s[k]
			k += 1
		frac = float("0." + digits)
	return float(Time.get_unix_time_from_datetime_string(base)) + frac - off


## Relay side: is this join for this connection, now? {ok: true} or {ok: false, error: "stale-join"}.
## `legacy` accepts a join with no nonce at all (servers from before the amendment).
static func check_join(body, at, nonce: String, now_unix: float, legacy := false) -> Dictionary:
	if typeof(body) == TYPE_DICTIONARY and not body.has("nonce") and legacy:
		return {"ok": true}
	var t := unix_time(at)
	if typeof(body) != TYPE_DICTIONARY or typeof(body.get("nonce")) != TYPE_STRING or body.nonce != nonce or is_nan(t) or absf(now_unix - t) > JOIN_WINDOW_S:
		return {"ok": false, "error": "stale-join"}
	return {"ok": true}


## Can your game step through this door link, or should it draw a sign? True only if the link has `world` and
## `door` and your game declared it can open that world: `opens` lists exact world refs, "<game>/*" (any world of
## that game), "walrus:*", "sui:*", or "*". Nothing declared: false, so draw the door as a sign.
static func can_travel(link, opens: Array = []) -> bool:
	if typeof(link) != TYPE_DICTIONARY or typeof(link.get("world")) != TYPE_STRING or typeof(link.get("door")) != TYPE_STRING:
		return false
	var w: String = link.world
	if w == "" or link.door == "":
		return false
	var game := ""
	var gi := w.find("/world:")
	if gi > 0 and _match(w.substr(0, gi), _NAME):
		game = w.substr(0, gi)
	var scheme := ""
	if w.begins_with("walrus:"):
		scheme = "walrus"
	elif w.begins_with("sui:"):
		scheme = "sui"
	for o in opens:
		if o == "*" or o == w or (game != "" and o == game + "/*") or (scheme != "" and o == scheme + ":*"):
			return true
	return false


## Where to show a visitor that entered before its first move (place null): the first unlinked door in the
## world's start place, else the first unlinked door, else the start place at (0.5, 0.9). {} if no world.
## For a link: link.spawn_room = s.place; link.spawn_at = s.at.
static func spawn_spot(world) -> Dictionary:
	if typeof(world) != TYPE_DICTIONARY or typeof(world.get("body")) != TYPE_DICTIONARY:
		return {}
	var b: Dictionary = world.body
	if typeof(b.get("start")) != TYPE_STRING:
		return {}
	var pick = null
	for d in b.get("doors", []):
		if typeof(d) == TYPE_DICTIONARY and typeof(d.get("place")) == TYPE_STRING and not d.has("link"):
			if d.place == b.start:
				pick = d
				break
			if pick == null:
				pick = d
	if pick == null:
		return {"place": b.start, "at": Vector2(0.5, 0.9)}
	var a = pick.get("at")
	return {"place": pick.place, "at": Vector2(float(a.x), float(a.y)) if typeof(a) == TYPE_DICTIONARY and a.has("x") and a.has("y") else Vector2(0.5, 0.9)}
