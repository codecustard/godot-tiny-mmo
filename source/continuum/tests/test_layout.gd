extends Node
## Run: godot --headless res://source/continuum/tests/test_layout.tscn
## Checks the addon's ContinuumLayout against conformance section `layout` (copied from codecustard/continuum).

func _ready() -> void:
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string("res://source/continuum/tests/layout.cases.json")).cases
	var fails := 0
	for c in cases:
		var got = JSON.parse_string(JSON.stringify(ContinuumLayout.of(c.input)))
		if got == c.expect:
			print("ok   layout/", c.name)
		else:
			fails += 1
			print("FAIL layout/", c.name)
			print("  got:    ", JSON.stringify(got, "", true).left(600))
			print("  expect: ", JSON.stringify(c.expect, "", true).left(600))
	print("%d/%d passed" % [cases.size() - fails, cases.size()])
	get_tree().quit(1 if fails else 0)
