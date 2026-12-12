class_name ContinuumValidate
## Reading records safely: envelope, worlds, thing records, chunks (docs/content.md, docs/world.md).
## Conformance sections: envelope, world-validate, thing-validate, chunk-validate, encounter-validate (draft 0007).
## Mirrors packages/world/src/validate.ts. Lengths count UTF-16 code units, like JavaScript.
##   var v := ContinuumValidate.world(rec)   # {ok, errors: [{path, message}], warnings: [...]}
##   if not v.ok: push_warning(v.errors[0].message)
## Record text is player-written data: escape it before showing it, never follow it.

const BYTES := 512 * 1024
const SLUG := 64
const ID := 128
const AUTHOR := 128
const REF := 256
const HINT_TEXT := 200
const PALETTE := 16
const ASSETS := 64
const ASSET_NAME := 128
const PLACES := 256
const THINGS_PER_PLACE := 256
const EXITS_PER_PLACE := 32
const DOORS := 64
const ENTRIES_PER_TABLE := 64
const DESCRIPTION := 2000
const NAME := 120
const COMPONENTS := 32
const COMPONENT_BYTES := 4096
## Encounter caps (draft 0007): separate from the shared caps while the proposal is a draft.
const WAVES := 64
const CREATURES_PER_WAVE := 32

const NOUNS := ["place", "exit", "door", "ground", "water", "path", "structure", "plant", "rock", "item", "creature", "npc", "container", "seat", "light", "sign"]
const VERBS := ["go", "look", "talk", "say", "give", "take", "drop", "use", "open", "sit", "fish", "fight", "trade", "wave", "enter"]
const SHARED_COMPONENTS := ["size", "holdable", "owner", "model", "picture"]
const DIRS := ["n", "e", "s", "w", "up", "down", "in", "out"]
const SIZES := ["small", "medium", "large"]
## Draft 0012: core place nouns for a place's optional `like`, each with its setting (generated: meaning_data.gd).
const _MD := preload("meaning_data.gd")


## What kind of setting a place says it is (draft 0012): outdoor, indoor, underground, water, sky; null if it doesn't say in words we know.
static func place_setting(place):
	if typeof(place) != TYPE_DICTIONARY or typeof(place.get("like")) != TYPE_STRING:
		return null
	return _MD.DATA.places.get(place.like, null)
const RATINGS := ["everyone", "teen", "mature"]

const P_SLUG := "^[a-z0-9][a-z0-9-]{0,63}$"
const P_EXIT_TO := "^([a-z0-9][a-z0-9-]{0,63}:)?[a-z0-9][a-z0-9-]{0,63}$"
const P_TAKEOUT_FROM := "^(table|thing):([a-z0-9][a-z0-9-]{0,63})$"
const P_WORLD_REF := "^([a-z0-9][a-z0-9-]{0,63}/world:[a-z0-9][a-z0-9-]{0,127}|walrus:[A-Za-z0-9_-]{43}|sui:0x[0-9a-fA-F]{1,64})$"
const P_WORD := "^([a-z0-9][a-z0-9-]{0,63}/)?[a-z0-9][a-z0-9-]{0,63}$"
const P_VOCAB := "^continuum\\.vocab/[0-9]+$"
const P_HEX := "^#[0-9a-fA-F]{6}$"
const P_MODEL_REF := "^(walrus:[A-Za-z0-9_-]{43}|https://\\S{1,1024})$"
const P_ASSET_NAME := "^[A-Za-z0-9._/-]{1,128}$"
const P_ASSET_REF := "^((walrus:)?[A-Za-z0-9_-]{43}|https://\\S{1,1024}|[A-Za-z0-9._/-]{1,128})$"
const P_DATE := "^[0-9]{4}-[0-9]{2}-[0-9]{2}[Tt][0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?([Zz]|[+-][0-9]{2}:[0-9]{2})$"

enum Word { CORE, EXTENSION, UNKNOWN_CORE, MALFORMED }

static var _res := {}

var errors: Array = []
var warnings: Array = []
var newer_vocab := false
var assets = null # Dictionary of asset names when the record has assets


## Check only the envelope of any record (any kind, including a game's own).
static func envelope(rec) -> Dictionary:
	var c := ContinuumValidate.new()
	if typeof(rec) != TYPE_DICTIONARY:
		c._err("$", "must be an object")
		return c._done()
	var k = rec.get("kind")
	if typeof(k) != TYPE_STRING or not _m(k, P_SLUG):
		c._err("$.kind", "required: a-z0-9-")
	c._envelope(rec, rec.get("kind") if typeof(rec.get("kind")) == TYPE_STRING else "\u0001")
	if not rec.has("body"):
		c._err("$.body", "required")
	return c._done()


## A record of kind "thing" (docs/content.md#thing).
static func thing_record(rec) -> Dictionary:
	var c := ContinuumValidate.new()
	if typeof(rec) != TYPE_DICTIONARY:
		c._err("$", "must be an object")
		return c._done()
	c._envelope(rec, "thing")
	var b = rec.get("body")
	if typeof(b) != TYPE_DICTIONARY:
		c._err("$.body", "required object")
		return c._done()
	c._vocab(b)
	c._rating(b)
	var t = b.get("thing")
	if typeof(t) != TYPE_DICTIONARY:
		c._err("$.body.thing", "required object (a thing, as in a world)")
	else:
		c._thing_base(t, "$.body.thing")
		for k in ["at", "table", "count"]:
			if t.has(k):
				c._err("$.body.thing." + k, "not allowed on a thing record (it has no place)")
	return c._done()


## A record of kind "encounter" (draft proposal 0007, docs/content.md#encounter): waves of creatures in order.
static func encounter_record(rec) -> Dictionary:
	var c := ContinuumValidate.new()
	if typeof(rec) != TYPE_DICTIONARY:
		c._err("$", "must be an object")
		return c._done()
	c._envelope(rec, "encounter")
	var b = rec.get("body")
	if typeof(b) != TYPE_DICTIONARY:
		c._err("$.body", "required object")
		return c._done()
	c._vocab(b)
	c._rating(b)
	c._description(b, "$.body")
	c._components(b, "$.body.components")
	var waves = b.get("waves")
	if typeof(waves) != TYPE_ARRAY or waves.is_empty():
		c._err("$.body.waves", "required: a list of at least one wave, in order")
		return c._done()
	if waves.size() > WAVES:
		c._err("$.body.waves", "more than %d waves" % WAVES)
	for i in waves.size():
		var w = waves[i]
		var p := "$.body.waves[%d]" % i
		if typeof(w) != TYPE_DICTIONARY:
			c._err(p, "must be an object")
			continue
		c._str(w, "name", p, false, NAME)
		c._str(w, "description", p, false, DESCRIPTION)
		var cs = w.get("creatures")
		if typeof(cs) != TYPE_ARRAY or cs.is_empty():
			c._err(p + ".creatures", "required: a list of at least one creature")
			continue
		if cs.size() > CREATURES_PER_WAVE:
			c._err(p + ".creatures", "more than %d creatures" % CREATURES_PER_WAVE)
		for j in cs.size():
			var t = cs[j]
			var q := "%s.creatures[%d]" % [p, j]
			if typeof(t) != TYPE_DICTIONARY:
				c._err(q, "must be an object")
				continue
			c._is_like(t, q)
			c._str(t, "name", q, false, NAME)
			if t.has("count") and not (_is_int(t["count"]) and t["count"] >= 1 and t["count"] <= 1000):
				c._err(q + ".count", "must be an integer from 1 to 1000")
			if t.has("boss") and typeof(t["boss"]) != TYPE_BOOL:
				c._err(q + ".boss", "must be true or false")
			c._components(t, q + ".components")
	return c._done()


## Parse untrusted text with the size cap before parsing, then validate it as a world.
static func parse_world(text: String, max_bytes := BYTES) -> Dictionary:
	var n := text.to_utf8_buffer().size()
	if n > max_bytes:
		return {"ok": false, "errors": [{"path": "$", "message": "record is %d bytes, cap is %d" % [n, max_bytes]}], "warnings": []}
	var j := JSON.new()
	if j.parse(text) != OK:
		return {"ok": false, "errors": [{"path": "$", "message": "not JSON: " + j.get_error_message()}], "warnings": []}
	var v := world(j.data)
	if v.ok:
		v["record"] = j.data
	return v


## A world record (docs/world.md#reading-a-world-record-safely).
static func world(rec) -> Dictionary:
	var c := ContinuumValidate.new()
	if typeof(rec) != TYPE_DICTIONARY:
		c._err("$", "must be an object")
		return c._done()
	c._envelope(rec, "world")
	var b = rec.get("body")
	if typeof(b) != TYPE_DICTIONARY:
		c._err("$.body", "required object")
		return c._done()
	if b.get("world") != "continuum.world/0":
		c._err("$.body.world", "must be \"continuum.world/0\"")
	c._vocab(b)
	c._description(b, "$.body")
	c._rating(b)
	c._hints(b, "hints", "$.body.hints")

	var place_ids := {}
	var thing_ids := {}
	var chunk_ids := {}
	var table_ids := {}
	var used_tables := []

	if b.has("chunks"):
		if typeof(b.chunks) != TYPE_ARRAY:
			c._err("$.body.chunks", "must be a list")
		else:
			for i in b.chunks.size():
				var ch = b.chunks[i]
				var p := "$.body.chunks[%d]" % i
				if typeof(ch) != TYPE_DICTIONARY:
					c._err(p, "must be an object")
					continue
				var id = c._str(ch, "id", p, true, 0, P_SLUG)
				if id != null:
					if chunk_ids.has(id):
						c._err(p + ".id", "duplicate chunk id")
					chunk_ids[id] = true
				c._str(ch, "ref", p, true, REF)
				c._description(ch, p)

	var places = b.get("places")
	if typeof(places) != TYPE_ARRAY or places.is_empty():
		c._err("$.body.places", "must be a non-empty list")
	else:
		if places.size() > PLACES:
			c._err("$.body.places", "more than %d places" % PLACES)
		for i in places.size():
			var pl = places[i]
			var p := "$.body.places[%d]" % i
			if typeof(pl) != TYPE_DICTIONARY:
				c._err(p, "must be an object")
				continue
			var id = c._str(pl, "id", p, true, 0, P_SLUG)
			if id != null:
				if place_ids.has(id):
					c._err(p + ".id", "duplicate place id")
				place_ids[id] = true
			c._str(pl, "name", p, true, NAME)
			c._description(pl, p)
			if not (pl.get("size") in SIZES):
				c._err(p + ".size", "must be small, medium or large")
			# optional (draft 0012): what kind of place, as a core place noun; unknown words are ignored
			if pl.has("like"):
				if typeof(pl.like) != TYPE_STRING or not c._m(pl.like, P_SLUG):
					c._err(p + ".like", "must be a core place noun (a bare word like tunnel, room, field)")
				elif not _MD.DATA.places.has(pl.like):
					c._warn(p + ".like", "not a core place noun in this vocabulary version (ignored)")
			c._hints(pl, "hints", p + ".hints")
			if pl.has("things"):
				if typeof(pl.things) != TYPE_ARRAY:
					c._err(p + ".things", "must be a list")
				else:
					if pl.things.size() > THINGS_PER_PLACE:
						c._err(p + ".things", "more than %d things" % THINGS_PER_PLACE)
					for j in pl.things.size():
						var t = pl.things[j]
						var tp := "%s.things[%d]" % [p, j]
						c._thing_base(t, tp)
						if typeof(t) != TYPE_DICTIONARY:
							continue
						var tid = c._str(t, "id", tp, true, 0, P_SLUG)
						if tid != null:
							if thing_ids.has(tid):
								c._err(tp + ".id", "duplicate thing id")
							thing_ids[tid] = true
						c._pos(t, "at", tp + ".at")
						if t.has("count") and (not _is_int(t["count"]) or t["count"] < 1 or t["count"] > 1000):
							c._err(tp + ".count", "must be an integer from 1 to 1000")
						if t.has("table"):
							var tb = c._str(t, "table", tp, false, 0, P_SLUG)
							if tb != null:
								used_tables.append([tb, tp + ".table"])
		for i in places.size():
			var pl = places[i]
			if typeof(pl) != TYPE_DICTIONARY or not pl.has("exits"):
				continue
			var p := "$.body.places[%d].exits" % i
			if typeof(pl.exits) != TYPE_ARRAY:
				c._err(p, "must be a list")
				continue
			if pl.exits.size() > EXITS_PER_PLACE:
				c._err(p, "more than %d exits" % EXITS_PER_PLACE)
			for j in pl.exits.size():
				var ex = pl.exits[j]
				var ep := "%s[%d]" % [p, j]
				if typeof(ex) != TYPE_DICTIONARY:
					c._err(ep, "must be an object")
					continue
				var to = c._str(ex, "to", ep, true, 0, P_EXIT_TO)
				if to != null:
					if ":" in to:
						if not chunk_ids.has(to.get_slice(":", 0)):
							c._err(ep + ".to", "chunk is not declared in body.chunks")
					elif not place_ids.has(to):
						c._err(ep + ".to", "no place \"%s\"" % to)
				if ex.has("dir") and not (ex.dir in DIRS):
					c._err(ep + ".dir", "must be n, e, s, w, up, down, in or out")
				c._description(ex, ep)

	var doors = b.get("doors")
	if typeof(doors) != TYPE_ARRAY or doors.is_empty():
		c._err("$.body.doors", "must be a non-empty list (visitors need a way in)")
	else:
		if doors.size() > DOORS:
			c._err("$.body.doors", "more than %d doors" % DOORS)
		var door_ids := {}
		for i in doors.size():
			var d = doors[i]
			var p := "$.body.doors[%d]" % i
			if typeof(d) != TYPE_DICTIONARY:
				c._err(p, "must be an object")
				continue
			var id = c._str(d, "id", p, true, 0, P_SLUG)
			if id != null:
				if door_ids.has(id):
					c._err(p + ".id", "duplicate door id")
				door_ids[id] = true
			var pl = c._str(d, "place", p, true, 0, P_SLUG)
			if pl != null and not place_ids.has(pl):
				c._err(p + ".place", "no place \"%s\" (a door must be in the main record)" % pl)
			c._pos(d, "at", p + ".at")
			c._description(d, p)
			if d.has("link"):
				if typeof(d.link) != TYPE_DICTIONARY:
					c._err(p + ".link", "must be an object {world, door}")
				else:
					c._str(d.link, "world", p + ".link", true, 0, P_WORLD_REF)
					c._str(d.link, "door", p + ".link", true, 0, P_SLUG)
					if d.link.has("description"):
						c._str(d.link, "description", p + ".link", false, DESCRIPTION)
	if b.has("start") and not (typeof(b.start) == TYPE_STRING and place_ids.has(b.start)):
		c._err("$.body.start", "no such place")

	if b.has("tables"):
		if typeof(b.tables) != TYPE_DICTIONARY:
			c._err("$.body.tables", "must be an object of tables by id")
		else:
			for tid in b.tables:
				var t = b.tables[tid]
				var p := "$.body.tables." + str(tid)
				if not _m(str(tid), P_SLUG):
					c._err(p, "table id must be a-z0-9-")
				table_ids[str(tid)] = true
				if typeof(t) != TYPE_DICTIONARY:
					c._err(p, "must be an object")
					continue
				if t.get("roll") != "continuum.roll/0":
					c._err(p + ".roll", "must be \"continuum.roll/0\"")
				if t.has("verb"):
					c._word(t.verb, p + ".verb", false)
				var entries = t.get("entries")
				if typeof(entries) != TYPE_ARRAY or entries.is_empty():
					c._err(p + ".entries", "must be a non-empty list")
					continue
				if entries.size() > ENTRIES_PER_TABLE:
					c._err(p + ".entries", "more than %d entries" % ENTRIES_PER_TABLE)
				for i in entries.size():
					var e = entries[i]
					var ep := "%s.entries[%d]" % [p, i]
					if typeof(e) != TYPE_DICTIONARY:
						c._err(ep, "must be an object")
						continue
					if not e.has("weight") or not _is_int(e.weight) or e.weight < 1 or e.weight > 1000000:
						c._err(ep + ".weight", "must be an integer from 1 to 1000000")
					var has_thing: bool = e.has("thing")
					var nothing: bool = e.get("nothing") == true
					if nothing and has_thing:
						c._err(ep, "has both \"nothing\" and \"thing\"")
					elif not nothing and not has_thing:
						c._err(ep, "needs \"nothing\": true or a \"thing\"")
					if e.has("nothing") and not nothing:
						c._err(ep + ".nothing", "must be true if present")
					if has_thing:
						c._thing_base(e.thing, ep + ".thing")
					if e.has("description"):
						c._str(e, "description", ep, false, DESCRIPTION)
					if e.has("size"):
						var s = e.size
						if typeof(s) != TYPE_DICTIONARY or not _is_int(s.get("min")) or not _is_int(s.get("max")) or typeof(s.get("unit")) != TYPE_STRING:
							c._err(ep + ".size", "must be {min, max, unit} with integer min and max")
						elif s.min > s.max:
							c._err(ep + ".size", "min is greater than max")
					if e.has("variants"):
						var vs = e.variants
						var bad: bool = typeof(vs) != TYPE_ARRAY or vs.is_empty()
						if not bad:
							for v in vs:
								if typeof(v) != TYPE_STRING or v.is_empty():
									bad = true
						if bad:
							c._err(ep + ".variants", "must be a non-empty list of names")
	for u in used_tables:
		if not table_ids.has(u[0]):
			c._err(u[1], "no table \"%s\"" % u[0])

	if b.has("takeout"):
		if typeof(b.takeout) != TYPE_ARRAY:
			c._err("$.body.takeout", "must be a list")
		else:
			for i in b.takeout.size():
				var t = b.takeout[i]
				var p := "$.body.takeout[%d]" % i
				if typeof(t) != TYPE_DICTIONARY:
					c._err(p, "must be an object")
					continue
				var src = c._str(t, "from", p, true)
				if src != null:
					var m := _re(P_TAKEOUT_FROM).search(src)
					if m == null:
						c._err(p + ".from", "must be \"table:<id>\" or \"thing:<id>\"")
					elif m.get_string(1) == "table" and not table_ids.has(m.get_string(2)):
						c._err(p + ".from", "no such table")
					elif m.get_string(1) == "thing" and not thing_ids.has(m.get_string(2)):
						c._err(p + ".from", "no such thing")
				c._description(t, p)
	return c._done()


## A chunk record, checked against its main world record (docs/world.md#big-worlds-chunks).
static func chunk(rec, main: Dictionary) -> Dictionary:
	var c := ContinuumValidate.new()
	if typeof(rec) != TYPE_DICTIONARY:
		c._err("$", "must be an object")
		return c._done()
	if rec.get("schema") != "continuum.content/0":
		c._err("$.schema", "must be \"continuum.content/0\"")
	if rec.get("kind") != "world":
		c._err("$.kind", "must be \"world\"")
	if rec.get("game") != main.get("game"):
		c._err("$.game", "must be the world's game")
	var b = rec.get("body")
	if typeof(b) != TYPE_DICTIONARY:
		c._err("$.body", "required object")
		return c._done()
	if b.get("world") != "continuum.world/0":
		c._err("$.body.world", "must be \"continuum.world/0\"")
	var chunk_id = c._str(b, "chunk", "$.body", true, 0, P_SLUG)
	var mb: Dictionary = main.get("body", {})
	var decl = null
	var chunk_ids := {}
	for x in mb.get("chunks", []):
		chunk_ids[x.get("id")] = true
		if chunk_id != null and x.get("id") == chunk_id:
			decl = x
	if chunk_id != null and decl == null:
		c._err("$.body.chunk", "the world declares no such chunk")
	if chunk_id != null and rec.get("id") != "%s#%s" % [main.get("id"), chunk_id]:
		c._err("$.id", "must be \"<world id>#<chunk>\"")
	for k in ["doors", "tables", "takeout", "chunks"]:
		if b.has(k):
			c._err("$.body." + k, "not allowed in a chunk (keep it in the main record)")
	var main_places := {}
	var main_things := {}
	for p in mb.get("places", []):
		main_places[p.get("id")] = true
		for t in p.get("things", []):
			main_things[t.get("id")] = true
	var tables: Dictionary = mb.get("tables", {})
	var mine := {}
	var places = b.get("places")
	if typeof(places) != TYPE_ARRAY or places.is_empty():
		c._err("$.body.places", "must be a non-empty list")
		return c._done()
	for i in places.size():
		var pl = places[i]
		var p := "$.body.places[%d]" % i
		if typeof(pl) != TYPE_DICTIONARY:
			c._err(p, "must be an object")
			continue
		var id = c._str(pl, "id", p, true, 0, P_SLUG)
		if id != null:
			if main_places.has(id) or mine.has(id):
				c._err(p + ".id", "place id is already used in this world")
			if decl != null and decl.has("places") and not (id in decl.places):
				c._warn(p + ".id", "not in the main record's list for this chunk")
			mine[id] = true
		c._str(pl, "name", p, true, NAME)
		c._description(pl, p)
		if not (pl.get("size") in SIZES):
			c._err(p + ".size", "must be small, medium or large")
		var things = pl.get("things", [])
		if typeof(things) == TYPE_ARRAY:
			for j in things.size():
				var t = things[j]
				var tp := "%s.things[%d]" % [p, j]
				c._thing_base(t, tp)
				if typeof(t) != TYPE_DICTIONARY:
					continue
				var tid = c._str(t, "id", tp, true, 0, P_SLUG)
				if tid != null and main_things.has(tid):
					c._err(tp + ".id", "thing id is already used in this world")
				c._pos(t, "at", tp + ".at")
				if t.has("table") and not (typeof(t.table) == TYPE_STRING and tables.has(t.table)):
					c._err(tp + ".table", "no such table in the main record")
	for i in places.size():
		var pl = places[i]
		if typeof(pl) != TYPE_DICTIONARY or typeof(pl.get("exits")) != TYPE_ARRAY:
			continue
		for j in pl.exits.size():
			var ex = pl.exits[j]
			var ep := "$.body.places[%d].exits[%d]" % [i, j]
			if typeof(ex) != TYPE_DICTIONARY:
				c._err(ep, "must be an object")
				continue
			var to = c._str(ex, "to", ep, true, 0, P_EXIT_TO)
			if to == null:
				continue
			if ":" in to:
				var ch: String = to.get_slice(":", 0)
				var pid: String = to.get_slice(":", 1)
				if (not mine.has(pid)) if ch == chunk_id else (not chunk_ids.has(ch)):
					c._err(ep + ".to", "can't resolve")
			elif not main_places.has(to) and not mine.has(to):
				c._err(ep + ".to", "no such place in the main record or this chunk")
			c._description(ex, ep)
	return c._done()


# ---------------------------------------------------------------- helpers

func _done() -> Dictionary:
	return {"ok": errors.is_empty(), "errors": errors, "warnings": warnings}


func _err(path: String, message: String) -> void:
	errors.append({"path": path, "message": message})


func _warn(path: String, message: String) -> void:
	warnings.append({"path": path, "message": message})


static func _re(pattern: String) -> RegEx:
	if not _res.has(pattern):
		_res[pattern] = RegEx.create_from_string(pattern)
	return _res[pattern]


static func _m(s: String, pattern: String) -> bool:
	return _re(pattern).search(s) != null


static func _len16(s: String) -> int:
	return s.to_utf16_buffer().size() / 2


static func _is_int(v) -> bool:
	return (typeof(v) == TYPE_INT) or (typeof(v) == TYPE_FLOAT and is_finite(v) and floor(v) == v)


static func _is_num(v) -> bool:
	return typeof(v) == TYPE_INT or (typeof(v) == TYPE_FLOAT and is_finite(v))


## A string field. Returns the value when it is a non-empty string, else null.
func _str(o: Dictionary, key: String, path: String, required := false, max_len := 0, pattern := ""):
	if not o.has(key):
		if required:
			_err(path + "." + key, "required")
		return null
	var v = o[key]
	if typeof(v) != TYPE_STRING or v.is_empty():
		_err(path + "." + key, "must be a non-empty string")
		return null
	if max_len > 0 and _len16(v) > max_len:
		_err(path + "." + key, "longer than %d characters" % max_len)
	if pattern != "" and not _m(v, pattern):
		_err(path + "." + key, "doesn't match the allowed pattern")
	return v


## Draft 0011: origin.credit, a list of who or what to credit (shown, never proof).
const CREDIT_ENTRIES := 16
const CREDIT_NAME := 120
const CREDIT_ROLE := 40
const CREDIT_LINK := 256
const P_CREDIT_LINK := "^(walrus:[A-Za-z0-9_-]{43}|sui:0x[0-9a-fA-F]{1,64}|https://\\S+|[a-z0-9][a-z0-9-]{0,63}/[a-z0-9][a-z0-9-]{0,63}:\\S+)$"


func _credit(v) -> void:
	if typeof(v) != TYPE_ARRAY:
		_err("$.origin.credit", "must be a list of {name, role?, link?, game?}")
		return
	if v.size() > CREDIT_ENTRIES:
		_err("$.origin.credit", "more than %d entries" % CREDIT_ENTRIES)
	for i in v.size():
		var p := "$.origin.credit[%d]" % i
		if typeof(v[i]) != TYPE_DICTIONARY:
			_err(p, "must be an object {name, role?, link?, game?}")
			continue
		_str(v[i], "name", p, true, CREDIT_NAME)
		_str(v[i], "role", p, false, CREDIT_ROLE)
		var link = _str(v[i], "link", p, false, CREDIT_LINK)
		if link != null and not _m(link, P_CREDIT_LINK):
			_err(p + ".link", "must be a record reference (walrus:, sui:, game/kind:id) or an https:// link")
		_str(v[i], "game", p, false, 0, P_SLUG)


func _description(o: Dictionary, path: String) -> void:
	_str(o, "description", path, true, DESCRIPTION)


func _pos(o: Dictionary, key: String, path: String) -> void:
	if not o.has(key):
		return
	var v = o[key]
	if typeof(v) != TYPE_DICTIONARY:
		_err(path, "must be an object {x, y}")
		return
	for k in ["x", "y", "z"]:
		if k == "z" and not v.has("z"):
			continue
		var n = v.get(k)
		if not _is_num(n) or n < 0 or n > 1:
			_err(path + "." + k, "must be a number from 0 to 1")


func _hints(o: Dictionary, key: String, path: String) -> void:
	if not o.has(key):
		return
	var v = o[key]
	if typeof(v) != TYPE_DICTIONARY:
		_err(path, "must be an object")
		return
	if v.has("palette"):
		var pal = v.palette
		if typeof(pal) != TYPE_ARRAY or pal.size() > PALETTE:
			_err(path + ".palette", "must be a list of up to 16 colors")
		else:
			for i in pal.size():
				if typeof(pal[i]) != TYPE_STRING or not _m(pal[i], P_HEX):
					_err("%s.palette[%d]" % [path, i], "must be #rrggbb")
	for k in ["mood", "style"]:
		if v.has(k):
			_str(v, k, path, false, HINT_TEXT)
	if v.has("refs"):
		var bad: bool = typeof(v.refs) != TYPE_ARRAY
		if not bad:
			for r in v.refs:
				if typeof(r) != TYPE_STRING:
					bad = true
		if bad:
			_err(path + ".refs", "must be a list of strings")


static func _kind(v, core: Array) -> Word:
	if typeof(v) != TYPE_STRING or not _m(v, P_WORD):
		return Word.MALFORMED
	if "/" in v:
		return Word.EXTENSION
	return Word.CORE if v in core else Word.UNKNOWN_CORE


func _word(v, path: String, noun: bool) -> Word:
	var k := _kind(v, NOUNS if noun else VERBS)
	if k == Word.MALFORMED:
		_err(path, "must be a word: \"core\" or \"namespace/word\" (a-z0-9-)")
	elif k == Word.UNKNOWN_CORE:
		_warn(path, "not a core word in this vocabulary version (treated as unknown, not an error)")
	return k


func _components(o: Dictionary, path: String) -> void:
	if not o.has("components"):
		return
	var v = o.components
	if typeof(v) != TYPE_DICTIONARY:
		_err(path, "must be an object of component name -> data")
		return
	if v.size() > COMPONENTS:
		_err(path, "more than %d components" % COMPONENTS)
	for name in v:
		var p := "%s[\"%s\"]" % [path, name]
		var k := _kind(name, SHARED_COMPONENTS)
		if k == Word.MALFORMED:
			_err(p, "component name must be \"shared\" or \"namespace/name\" (a-z0-9-)")
			continue
		if k == Word.UNKNOWN_CORE:
			if newer_vocab:
				_warn(p, "not a shared component in continuum.vocab/0")
			else:
				_err(p, "not a shared component; a game's own components must be namespaced")
			continue
		var d = v[name]
		if typeof(d) != TYPE_DICTIONARY:
			_err(p, "must be an object (plain data)")
			continue
		var bytes := JSON.stringify(d, "", false).to_utf8_buffer().size()
		if bytes > COMPONENT_BYTES:
			_err(p, "component data is %d bytes, cap is %d" % [bytes, COMPONENT_BYTES])
		if k == Word.CORE:
			if name == "size" and (not _is_num(d.get("value")) or typeof(d.get("unit")) != TYPE_STRING or d.get("unit") == ""):
				_err(p, "size must be {value: number, unit: string}")
			if name == "owner" and (typeof(d.get("handle")) != TYPE_STRING or d.get("handle") == "" or _len16(d.get("handle")) > 128):
				_err(p, "owner must be {handle: string}")
			if name == "model":
				_model(d, p)
			if name == "picture":
				_picture(d, p)


func _model(d: Dictionary, p: String) -> void:
	if not d.has("glb") and not d.has("vox"):
		_err(p, "model needs glb or vox (or both)")
		return
	for f in ["glb", "vox"]:
		if not d.has(f):
			continue
		var v = d[f]
		if typeof(v) != TYPE_STRING or v.is_empty() or _len16(v) > 1024:
			_err(p + "." + f, "must be an asset name or a walrus:/https: reference")
			continue
		if not _m(v, P_MODEL_REF) and assets != null and not assets.has(v):
			_err(p + "." + f, "\"%s\" is not in the record's assets" % v)
	if d.has("vox"):
		var c = d.get("cell_m")
		if not (_is_num(c) and c > 0 and c <= 10):
			_err(p + ".cell_m", "required with vox: the size of one voxel in metres (0 < cell_m <= 10)")
	if d.has("up") and d.up != "y" and d.up != "z":
		_err(p + ".up", "must be \"y\" or \"z\"")


## picture (draft 0009): a 2D image with alt text.
func _picture(d: Dictionary, p: String) -> void:
	var v = d.get("image")
	if typeof(v) != TYPE_STRING or v.is_empty() or _len16(v) > 1024:
		_err(p + ".image", "required: an asset name or a walrus:/https: reference (.png, .jpg or .webp)")
	elif not _m(v, P_MODEL_REF) and assets != null and not assets.has(v):
		_err(p + ".image", "\"%s\" is not in the record's assets" % v)
	var a = d.get("alt")
	if typeof(a) != TYPE_STRING or a.strip_edges().is_empty() or _len16(a) > 240:
		_err(p + ".alt", "required: what the picture shows, in words (1 to 240 characters)")


## `is` and `like` (a core noun, required when `is` isn't one): shared by things and encounter creatures.
func _is_like(t: Dictionary, path: String) -> void:
	var is_k := Word.MALFORMED
	if not t.has("is"):
		_err(path + ".is", "required")
	else:
		is_k = _word(t["is"], path + ".is", true)
	if t.has("like"):
		var lk := _word(t.like, path + ".like", true)
		if lk == Word.EXTENSION or (lk == Word.UNKNOWN_CORE and not newer_vocab):
			_err(path + ".like", "must be a core noun (it is the fallback for engines that don't know \"is\")")
	elif is_k == Word.EXTENSION or is_k == Word.UNKNOWN_CORE:
		_err(path + ".like", "required when \"is\" is not a core noun")


func _thing_base(t, path: String) -> void:
	if typeof(t) != TYPE_DICTIONARY:
		_err(path, "must be an object")
		return
	_is_like(t, path)
	_str(t, "name", path, false, NAME)
	_description(t, path)
	if t.has("verbs"):
		if typeof(t.verbs) != TYPE_ARRAY:
			_err(path + ".verbs", "must be a list")
		else:
			for i in t.verbs.size():
				_word(t.verbs[i], "%s.verbs[%d]" % [path, i], false)
	_hints(t, "hints", path + ".hints")
	_components(t, path + ".components")


func _envelope(r: Dictionary, kind: String) -> void:
	if r.get("schema") != "continuum.content/0":
		_err("$.schema", "must be \"continuum.content/0\"")
	_str(r, "game", "$", true, 0, P_SLUG)
	var rk = r.get("kind") if typeof(r.get("kind")) == TYPE_STRING else "\u0001"
	if rk != kind:
		_err("$.kind", "must be \"%s\"" % kind)
	_str(r, "id", "$", true, ID)
	_str(r, "name", "$", true, NAME)
	var pub = _str(r, "published", "$", true)
	if r.has("license") and not ContinuumLicense.is_license(r.license):
		_err("$.license", "must be an SPDX license id or LicenseRef-<name>")
	if pub != null and not _m(pub, P_DATE):
		_err("$.published", "must be an RFC 3339 date-time")
	var o = r.get("origin")
	if typeof(o) != TYPE_DICTIONARY:
		_err("$.origin", "required object {author, parent, game}")
	else:
		_str(o, "author", "$.origin", true, AUTHOR)
		if not o.has("parent"):
			_err("$.origin.parent", "required (string or null)")
		elif o.parent != null and typeof(o.parent) != TYPE_STRING:
			_err("$.origin.parent", "must be a string or null")
		elif typeof(o.parent) == TYPE_STRING and (o.parent.is_empty() or _len16(o.parent) > REF):
			_err("$.origin.parent", "must be a reference of 1 to %d characters" % REF)
		_str(o, "game", "$.origin", true, 0, P_SLUG)
		if o.has("credit"):
			_credit(o.credit)
		if o.has("supersedes"):
			var s = o.supersedes
			if typeof(s) != TYPE_STRING or s.is_empty():
				_err("$.origin.supersedes", "must be a reference string (the version this one replaces)")
			elif _len16(s) > REF:
				_err("$.origin.supersedes", "too long (max %d)" % REF)
	if r.has("assets"):
		var a = r.assets
		var bad: bool = typeof(a) != TYPE_DICTIONARY
		if not bad:
			for k in a:
				if typeof(a[k]) != TYPE_STRING:
					bad = true
		if bad:
			_err("$.assets", "must be an object of file name -> blob id or URL")
		else:
			assets = a
			if a.size() > ASSETS:
				_err("$.assets", "more than %d files" % ASSETS)
			for k in a:
				if not _m(str(k), P_ASSET_NAME) or ".." in str(k):
					_err("$.assets[\"%s\"]" % str(k).left(40), "file name must be 1 to 128 characters of A-Za-z0-9._/- (no \"..\")")
				elif not _m(a[k], P_ASSET_REF) or ".." in a[k]:
					_err("$.assets[\"%s\"]" % k, "must be a Walrus blob id or an https:// URL")


func _vocab(b: Dictionary) -> void:
	var v = b.get("vocab")
	if typeof(v) != TYPE_STRING or not _m(v, P_VOCAB):
		_err("$.body.vocab", "must be like \"continuum.vocab/0\"")
	elif v != "continuum.vocab/0":
		newer_vocab = true
		_warn("$.body.vocab", "written against a newer vocabulary; newer words are unknown words")


func _rating(b: Dictionary) -> void:
	if not (b.get("rating") in RATINGS):
		_err("$.body.rating", "must be everyone, teen or mature")
