@tool
extends EditorPlugin
## Registers the export plugin (export_plugin.gd) while the editor runs, headless exports included.

var _export: EditorExportPlugin


func _enter_tree() -> void:
	_export = preload("res://addons/sc3_export/export_plugin.gd").new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null
