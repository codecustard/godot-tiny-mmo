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
			key = ContinuumTakeout.b64url(str(s.get("key", "")))
			break
	if not found:
		return {"ok": false, "error": "unknown-server"}
	var n := int(e.n)
	var sig := ContinuumTakeout.b64url(e.sig)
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


## base64url without padding (keys and signatures). Decode: ContinuumTakeout.b64url.
static func b64url_encode(raw: PackedByteArray) -> String:
	return Marshalls.raw_to_base64(raw).replace("+", "-").replace("/", "_").replace("=", "")


static func _is_count(v) -> bool:
	if typeof(v) == TYPE_INT:
		return v >= 0
	return typeof(v) == TYPE_FLOAT and is_finite(v) and floor(v) == v and v >= 0 and v <= 9007199254740991.0
