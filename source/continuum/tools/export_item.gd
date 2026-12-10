extends Node
## Writes one kit item as a thing record and validates it.
## godot --headless --path . res://source/continuum/tools/export_item.tscn [--item=res://…tres] [--out=path]

func _ready() -> void:
	var args := CmdlineUtils.get_parsed_args()
	var path: String = args.get("item", "res://source/common/gameplay/items/weapons/tools/pickaxe.tres")
	var out: String = args.get("out", "res://source/continuum/exports/wooden-pickaxe.thing.json")
	var rec := ContinuumExport.item_record(load(path), "slayhorizon", "0xccgg")
	var v := ContinuumValidate.thing_record(rec)
	print("valid=", v.ok, " errors=", v.errors)
	if v.ok:
		var f := FileAccess.open(out, FileAccess.WRITE)
		f.store_string(JSON.stringify(rec, "  ", false) + "\n")
		f.close()
		print("wrote ", out)
	get_tree().quit(0 if v.ok else 1)
