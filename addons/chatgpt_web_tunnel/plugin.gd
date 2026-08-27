@tool
extends EditorPlugin

const PanelScript := preload("res://addons/chatgpt_web_tunnel/tunnel_panel.gd")

var _panel
var _dock: ScrollContainer

func _enter_tree() -> void:
	_dock = ScrollContainer.new()
	_dock.name = "ChatGPT Web"
	_dock.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_panel = PanelScript.new()
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dock.add_child(_panel)
	add_control_to_dock(EditorPlugin.DOCK_SLOT_RIGHT_BL, _dock)

func _exit_tree() -> void:
	if _dock != null and is_instance_valid(_dock):
		remove_control_from_docks(_dock)
		_dock.queue_free()
	_dock = null
	_panel = null
