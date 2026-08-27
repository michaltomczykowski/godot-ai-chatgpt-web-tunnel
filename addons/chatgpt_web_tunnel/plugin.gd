@tool
extends EditorPlugin

const PanelScript := preload("res://addons/chatgpt_web_tunnel/tunnel_panel.gd")

var _panel

func _enter_tree() -> void:
	_panel = PanelScript.new()
	_panel.name = "ChatGPT Web"
	add_control_to_dock(EditorPlugin.DOCK_SLOT_RIGHT_BL, _panel)

func _exit_tree() -> void:
	if _panel != null and is_instance_valid(_panel):
		remove_control_from_docks(_panel)
		_panel.queue_free()
	_panel = null
