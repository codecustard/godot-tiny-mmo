@tool
extends EditorPlugin

const AUTOLOAD := "Continuum"


func _enable_plugin() -> void:
	add_autoload_singleton(AUTOLOAD, "res://addons/continuum/continuum.gd")


func _disable_plugin() -> void:
	remove_autoload_singleton(AUTOLOAD)
