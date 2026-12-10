class_name ContinuumExport
extends RefCounted
## Kit items → Continuum `thing` records (docs/content.md#thing). Text only: no
## picture, because the item art comes from a third-party asset pack.

const ContinuumApi := preload("res://addons/continuum/continuum.gd")
const GAME := "godot-tiny-mmo"


static func slug(s: String) -> String:
	var out := ""
	for c in s.to_lower():
		out += c if (c >= "a" and c <= "z") or (c >= "0" and c <= "9") else "-"
	while out.contains("--"):
		out = out.replace("--", "-")
	return out.trim_prefix("-").trim_suffix("-").left(64)


## One kit Item as a thing record. `author` is who made the item (a handle, never a
## player id); `exporter` is credited in the description.
static func item_record(item: Item, author: String, exporter: String, license := "MIT") -> Dictionary:
	var name := String(item.item_name)
	var kind := "item"
	if "tool_type" in item and String(item.tool_type) != "":
		kind = String(item.tool_type)
	var desc := item.description.strip_edges()
	if desc.is_empty():
		desc = "A %s." % name.to_lower()
	desc += " From godot-tiny-mmo by SlayHorizon (MIT). Exported by %s." % exporter
	var thing := {
		"id": slug(name),
		"is": "%s/%s" % [GAME, slug(kind)],
		"like": "item",
		"name": name,
		"description": desc,
		"components": {"holdable": {"value": item.holdable}},
	}
	var rec: Dictionary = ContinuumApi.new().make_record(GAME, "thing", slug(name), name, author,
		{"vocab": "continuum.vocab/0", "rating": "everyone", "thing": thing})
	rec.origin["parent"] = null
	rec["license"] = license
	return rec
