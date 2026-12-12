@tool
extends EditorPlugin

const AUTOLOAD := "Continuum"
const KEY_MENU := "Continuum: new server key"

var _dock: Control


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD, "res://addons/continuum/continuum.gd")


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD)


func _enter_tree() -> void:
	add_tool_menu_item(KEY_MENU, _new_key)
	# the Continuum dock: search records, see license and credit, add one to this project (panel.gd)
	_dock = preload("res://addons/continuum/panel.gd").new()
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)


func _exit_tree() -> void:
	remove_tool_menu_item(KEY_MENU)
	if _dock:
		remove_control_from_docks(_dock)
		_dock.queue_free()


## Project > Tools > "Continuum: new server key": writes a key file outside the project (user://, never
## exported) and prints the place-list entry. Same file as `node packages/relay/bin/game-server.ts --keygen`.
func _new_key() -> void:
	var k := ContinuumServer.write_new_key(str(ProjectSettings.get_setting("application/config/name", "my-game")))
	if k.is_empty():
		push_error("Continuum: could not write a key file in user://")
		return
	print("Continuum server key written to %s (keep it secret; server config only, never in a client build)" % ProjectSettings.globalize_path(k.path))
	print("Place list entry for the shared relay: %s" % JSON.stringify({"name": k.name, "key": k.key}))
