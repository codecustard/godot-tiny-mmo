class_name ContinuumTakeout
extends RefCounted
## Checking take-outs (docs/takeout.md): things a visitor carried home from another game's world.
## Same rules as packages/world (checkTakeout, checkOutcome, verifyTakeoutWitness), so a
## take-out that checks out in the browser checks out in Godot, and the other way round.
##
## A take-out shows its work: which world, which table, which seed, what came out. Checking
## means re-doing that work. The relay's signature (the "witness") proves the seed was dealt
## live by that relay, not picked by the player.

const TAKEOUT := "continuum.takeout/0"
const WITNESS := "continuum.witness/0"


## May visitors take outcomes of this kind home? `from` is like "table:pond-catch".
static func can_take_out(world: Dictionary, from: String) -> bool:
	for t in world.get("body", {}).get("takeout", []):
		if typeof(t) == TYPE_DICTIONARY and t.get("from") == from:
			return true
	return false


## Re-roll a claimed outcome and compare: {table, seed, entry} plus optional size and variant.
static func check_outcome(world: Dictionary, claimed: Dictionary) -> bool:
	var tables: Dictionary = world.get("body", {}).get("tables", {})
	if not tables.has(claimed.get("table", "")):
		return false
	var o := ContinuumRoll.roll_table(ContinuumRoll.world_ref(world), claimed.table, tables[claimed.table], str(claimed.get("seed", "")))
	if o.is_empty() or o.entry != int(claimed.get("entry", -1)):
		return false
	var size = claimed.get("size")
	if typeof(size) == TYPE_DICTIONARY and (not o.has("size") or o.size.value != int(size.get("value", -1))):
		return false
	if claimed.has("variant") and claimed.variant != null and o.get("variant") != claimed.variant:
		return false
	return true


## Check a take-out record (untrusted) against the world it says it came from.
## Returns {ok, checked, reason}. checked=true means the roll was re-run and matches: the
## credit is a fact, not just a label. Pass `world` = {} if you don't have the world loaded.
## `known_refs` lists other names for this world (e.g. its "sui:0x…" ContentRef).
static func check(rec, world: Dictionary, known_refs: Array = []) -> Dictionary:
	if typeof(rec) != TYPE_DICTIONARY or rec.get("schema") != "continuum.content/0" or rec.get("kind") != "takeout" \
			or typeof(rec.get("body")) != TYPE_DICTIONARY or rec.body.get("takeout") != TAKEOUT:
		return _r(false, false, "not a take-out record")
	var d = rec.body.get("derive")
	if typeof(d) != TYPE_DICTIONARY or typeof(d.get("from")) != TYPE_STRING:
		return _r(false, false, "no derive.from")
	var thing = rec.body.get("thing")
	if typeof(thing) != TYPE_DICTIONARY or typeof(thing.get("is")) != TYPE_STRING or String(thing.is).is_empty():
		return _r(false, false, "bad thing: needs at least `is`")
	var origin = rec.get("origin")
	if typeof(origin) != TYPE_DICTIONARY or origin.get("parent") != d.from:
		return _r(false, false, "origin.parent and derive.from differ")
	if world.is_empty():
		return _r(true, false, "says it came from %s (world not loaded, not checked)" % d.from)
	if ContinuumRoll.world_ref(world) != d.from and not known_refs.has(d.from):
		return _r(false, false, "world is %s, record says %s" % [ContinuumRoll.world_ref(world), d.from])
	if d.get("via") != "roll" or not d.has("table") or not d.has("seed") or not d.has("entry"):
		return _r(true, false, "not a rolled outcome")
	if not can_take_out(world, "table:%s" % d.table):
		return _r(false, false, "world doesn't allow taking from table:%s" % d.table)
	var claimed := {"table": d.table, "seed": d.seed, "entry": d.entry, "size": rec.body.get("size"), "variant": rec.body.get("variant")}
	if check_outcome(world, claimed):
		return _r(true, true, "re-rolled %s with seed \"%s\": matches" % [d.table, d.seed])
	return _r(false, true, "roll does not match the claimed catch")


## The exact text a relay signs for a seed it picked (matches packages/relay).
static func witness_message(world: String, handle: String, verb: String, target, seed: String, at: String) -> String:
	return "\n".join([WITNESS, world, handle, verb, "" if target == null else str(target), seed, at])


## Verify a relay witness {by, at, sig, target, world} over {world, handle, verb, seed}.
## `trusted`: relay public keys (base64url) you accept; empty means any relay. Whether you trust
## a relay is your call, like choosing which portals to show. Returns {ok, reason}.
static func verify_witness(w, fact: Dictionary, trusted: Array = []) -> Dictionary:
	if typeof(w) != TYPE_DICTIONARY or typeof(w.get("sig")) != TYPE_STRING or typeof(w.get("by")) != TYPE_STRING:
		return {"ok": false, "reason": "no witness"}
	if not trusted.is_empty() and not trusted.has(w.by):
		return {"ok": false, "reason": "signed by a relay you do not trust"}
	var key := b64url(w.by)
	var sig := b64url(w.sig)
	if key.size() != 32 or sig.size() != 64:
		return {"ok": false, "reason": "malformed relay key or signature"}
	var msg := witness_message(fact.world, fact.handle, fact.verb, w.get("target"), fact.seed, str(w.get("at", "")))
	if ContinuumEd25519.verify(msg.to_utf8_buffer(), sig, key):
		return {"ok": true, "reason": "seed picked and signed by relay %s…" % w.by.substr(0, 8)}
	return {"ok": false, "reason": "bad relay signature"}


## Verify the relay witness on a take-out (the player is the record's author). Returns {ok, reason}.
## No witness means the player picked the seed: fine for practice, not proof of a fair catch.
static func verify_witness_of(rec, trusted: Array = []) -> Dictionary:
	var d = rec.get("body", {}).get("derive", {}) if typeof(rec) == TYPE_DICTIONARY else {}
	if typeof(d) != TYPE_DICTIONARY or typeof(d.get("witness")) != TYPE_DICTIONARY or not d.has("seed"):
		return {"ok": false, "reason": "player-picked seed (no relay witness)"}
	var fact := {"world": str(d.witness.get("world", "")), "handle": str(rec.get("origin", {}).get("author", "")), "verb": str(d.witness.get("verb", "fish")) if str(d.witness.get("verb", "")) != "" else "fish", "seed": str(d.seed)}
	return verify_witness(d.witness, fact, trusted)


## Decode base64url (no padding needed). Empty on bad input.
static func b64url(s: String) -> PackedByteArray:
	var t := s.replace("-", "+").replace("_", "/")
	while t.length() % 4 != 0:
		t += "="
	return Marshalls.base64_to_raw(t)


static func _r(ok: bool, checked: bool, reason: String) -> Dictionary:
	return {"ok": ok, "checked": checked, "reason": reason}
