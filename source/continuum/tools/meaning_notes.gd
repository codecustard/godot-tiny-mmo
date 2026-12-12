extends Node
## Writes what the zone understood, as meaning notes for continuum's evals/meaning/check.ts.
## godot --headless --path . res://source/continuum/tools/meaning_notes.tscn --cases=<conformance/cases/meaning.json> --out=<dir>
## Writes <dir>/fixtures.notes.json (every fixture case, read the way the zone reads places)
## and <dir>/lantern-mine.notes.json (the zone's own places).

func _ready() -> void:
	var a := CmdlineUtils.get_parsed_args()
	var out: String = a.get("out", "/tmp")
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string(a.get("cases", ""))).cases
	var notes: Array = []
	for c in cases:
		notes.append({"name": c.name, "note": ContinuumZone.note_of(ContinuumMeaning.of(c.input.item, c.input.get("world")))})
	_write(out.path_join("fixtures.notes.json"), notes)
	var zone: ContinuumZone = load("res://source/continuum/lantern_mine.tscn").instantiate()
	add_child(zone)
	_write(out.path_join("lantern-mine.notes.json"), zone.meaning_notes())
	for n in zone.meaning_notes():
		print("%-13s %s" % [n.name, n.note.setting])
	get_tree().quit()


func _write(path: String, notes: Array) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify({"notes": notes}, "  "))
	f.close()
