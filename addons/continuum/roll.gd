class_name ContinuumRoll
extends RefCounted
## continuum.roll/0 in GDScript: the deterministic outcome roll (docs/world.md "Outcome tables").
## Integers only, so the same world + table + seed gives the same result in every engine.

const SCHEMA := "continuum.roll/0"


## 32-bit FNV-1a over the UTF-8 bytes of s. Unsigned, returned as a non-negative int.
static func fnv1a32(s: String) -> int:
	var h := 0x811c9dc5
	for b in s.to_utf8_buffer():
		h = h ^ b
		h = (h * 0x01000193) & 0xffffffff
	return h


## Reference a world record the way rolls key it: "<game>/world:<id>".
static func world_ref(world: Dictionary) -> String:
	return "%s/world:%s" % [world.get("game", ""), world.get("id", "")]


## Roll one table. Returns {roll, world, table, seed, entry, nothing, thing?, size?, variant?, description?}.
static func roll_table(world: String, table_id: String, table: Dictionary, seed: String) -> Dictionary:
	var key := "%s|%s|%s" % [world, table_id, seed]
	var entries: Array = table.get("entries", [])
	var total := 0
	for e in entries:
		total += int(e.get("weight", 0))
	if entries.is_empty() or total <= 0:
		push_error("continuum.roll: table %s has no weighted entries" % table_id)
		return {}
	var r := fnv1a32("%s#0" % key) % total
	var idx := 0
	while idx < entries.size():
		var w := int(entries[idx].get("weight", 0))
		if r < w:
			break
		r -= w
		idx += 1
	var e: Dictionary = entries[idx]
	var out := {"roll": SCHEMA, "world": world, "table": table_id, "seed": seed, "entry": idx, "nothing": e.get("nothing", false) == true}
	if e.has("description"):
		out["description"] = e["description"]
	if e.has("thing"):
		out["thing"] = e["thing"]
	if e.has("size"):
		var s: Dictionary = e["size"]
		var lo := int(s["min"])
		var hi := int(s["max"])
		out["size"] = {"value": lo + fnv1a32("%s#1" % key) % (hi - lo + 1), "unit": s.get("unit", "")}
	var variants: Array = e.get("variants", [])
	if not variants.is_empty():
		out["variant"] = variants[fnv1a32("%s#2" % key) % variants.size()]
	return out


## Roll a table in a world record (kind: world). Empty dictionary if the table doesn't exist.
static func roll(world: Dictionary, table_id: String, seed: String) -> Dictionary:
	var tables: Dictionary = world.get("body", {}).get("tables", {})
	if not tables.has(table_id):
		push_error("continuum.roll: no table %s in %s" % [table_id, world_ref(world)])
		return {}
	return roll_table(world_ref(world), table_id, tables[table_id], seed)


## Short human line: "Kohaku, 31 cm", "Right sandal" or "nothing". Same rules as describeOutcome in packages/world.
static func describe(o: Dictionary) -> String:
	if o.get("nothing", false):
		return o.get("description", "nothing")
	var thing: Dictionary = o.get("thing", {})
	var name: String = o.get("variant", thing.get("name", thing.get("is", "something")))
	if o.has("size"):
		return "%s, %d %s" % [name, o["size"]["value"], o["size"]["unit"]]
	return name
