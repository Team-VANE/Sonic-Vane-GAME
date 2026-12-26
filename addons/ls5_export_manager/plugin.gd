@tool
extends EditorPlugin

const MENU: String = "Export Manager"
const Manager = preload("res://addons/ls5_export_manager/export_window.gd")

## Export list review window for this editor session.
var _window: Window


func _enter_tree() -> void:
	add_tool_menu_item(MENU, _open)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU)
	if is_instance_valid(_window):
		_window.queue_free()


func _open() -> void:
	if not _window:
		_window = Manager.new()
		EditorInterface.get_base_control().add_child(_window)
	_window.open_manager()
