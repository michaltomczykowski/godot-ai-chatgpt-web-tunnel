@tool
extends VBoxContainer

const ManagerScript := preload("res://addons/chatgpt_web_tunnel/tunnel_manager.gd")

var _manager
var _status: Label
var _mcp_url: Label
var _tunnel_id: LineEdit
var _runtime_key: LineEdit
var _start_btn: Button
var _admin_btn: Button
var _auto_start: CheckBox
var _message: Label
var _diagnostics_btn: Button
var _copy_diagnostics_btn: Button
var _diagnostics_output: TextEdit

func _ready() -> void:
	name = "ChatGPT Web"
	custom_minimum_size = Vector2(300, 0)
	add_theme_constant_override("separation", 6)
	_build_ui()
	_manager = ManagerScript.new()
	add_child(_manager)
	_manager.state_changed.connect(_refresh)
	_manager.message_changed.connect(func(_text: String): _refresh())
	_manager.install_finished.connect(func(_ok: bool, _text: String): _refresh())
	_manager.diagnostics_state_changed.connect(_on_diagnostics_state_changed)
	_manager.diagnostics_finished.connect(_on_diagnostics_finished)
	_tunnel_id.text = _manager.load_tunnel_id()
	_auto_start.button_pressed = _manager.load_auto_start()
	_refresh()

func _build_ui() -> void:
	var title := Label.new()
	title.text = "ChatGPT Web Tunnel"
	title.add_theme_font_size_override("font_size", 18)
	add_child(title)

	_status = Label.new()
	_status.text = "○ Not configured"
	add_child(_status)

	var mcp_row := HBoxContainer.new()
	var mcp_label := Label.new()
	mcp_label.text = "Local MCP"
	mcp_label.custom_minimum_size.x = 88
	mcp_row.add_child(mcp_label)
	_mcp_url = Label.new()
	_mcp_url.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mcp_url.clip_text = true
	_mcp_url.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	mcp_row.add_child(_mcp_url)
	add_child(mcp_row)

	_tunnel_id = LineEdit.new()
	_tunnel_id.placeholder_text = "tunnel_..."
	_tunnel_id.text_changed.connect(func(value: String):
		if _manager != null:
			_manager.save_tunnel_id(value)
	)
	add_child(_labeled("Tunnel ID", _tunnel_id))

	_runtime_key = LineEdit.new()
	_runtime_key.secret = true
	_runtime_key.placeholder_text = "Runtime API key (not saved)"
	_runtime_key.text_changed.connect(func(value: String):
		if _manager != null:
			_manager.set_runtime_key(value)
	)
	add_child(_labeled("Runtime key", _runtime_key))

	_auto_start = CheckBox.new()
	_auto_start.text = "Auto-start from CONTROL_PLANE_API_KEY"
	_auto_start.tooltip_text = "The key is never persisted by this addon. Auto-start works only if Godot was launched with CONTROL_PLANE_API_KEY in its environment."
	_auto_start.toggled.connect(func(enabled: bool):
		if _manager != null:
			_manager.save_auto_start(enabled)
	)
	add_child(_auto_start)

	var actions := HFlowContainer.new()
	actions.add_theme_constant_override("h_separation", 6)
	actions.add_theme_constant_override("v_separation", 4)
	var install := Button.new()
	install.text = "Install / Update"
	install.pressed.connect(func(): _manager.install_or_update())
	actions.add_child(install)
	_start_btn = Button.new()
	_start_btn.text = "Start"
	_start_btn.pressed.connect(_on_start_stop)
	actions.add_child(_start_btn)
	_admin_btn = Button.new()
	_admin_btn.text = "Admin UI"
	_admin_btn.pressed.connect(func(): _manager.open_admin_ui())
	actions.add_child(_admin_btn)
	add_child(actions)

	var setup := HFlowContainer.new()
	setup.add_theme_constant_override("h_separation", 6)
	setup.add_theme_constant_override("v_separation", 4)
	var platform := Button.new()
	platform.text = "1. Platform Tunnels"
	platform.pressed.connect(func(): _manager.open_platform_tunnels())
	setup.add_child(platform)
	var chatgpt := Button.new()
	chatgpt.text = "2. ChatGPT Setup"
	chatgpt.pressed.connect(func(): _manager.open_chatgpt_setup())
	setup.add_child(chatgpt)
	add_child(setup)

	_message = Label.new()
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.text = "Install → create OpenAI tunnel → paste tunnel ID + runtime key → Start → ChatGPT Setup."
	add_child(_message)

	var note := Label.new()
	note.text = "The internal Godot AI WebSocket stays local. Only the HTTP MCP endpoint is tunneled, authenticated with the bearer capability Godot AI publishes for it."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	add_child(note)

	add_child(HSeparator.new())

	var diagnostics_title := Label.new()
	diagnostics_title.text = "Diagnostics"
	diagnostics_title.add_theme_font_size_override("font_size", 16)
	add_child(diagnostics_title)

	var diagnostics_note := Label.new()
	diagnostics_note.text = "Read-only checks for the client, processes, endpoints, and sanitized logs. External processes are never stopped."
	diagnostics_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(diagnostics_note)

	var diagnostics_actions := HFlowContainer.new()
	diagnostics_actions.add_theme_constant_override("h_separation", 6)
	_diagnostics_btn = Button.new()
	_diagnostics_btn.text = "Run diagnostics"
	_diagnostics_btn.pressed.connect(func(): _manager.run_diagnostics())
	diagnostics_actions.add_child(_diagnostics_btn)
	_copy_diagnostics_btn = Button.new()
	_copy_diagnostics_btn.text = "Copy sanitized report"
	_copy_diagnostics_btn.disabled = true
	_copy_diagnostics_btn.pressed.connect(_copy_diagnostics_report)
	diagnostics_actions.add_child(_copy_diagnostics_btn)
	add_child(diagnostics_actions)

	_diagnostics_output = TextEdit.new()
	_diagnostics_output.editable = false
	_diagnostics_output.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_diagnostics_output.custom_minimum_size.y = 180
	_diagnostics_output.placeholder_text = "Run diagnostics to inspect the local tunnel setup."
	add_child(_diagnostics_output)

	add_child(HSeparator.new())

	var how_to_title := Label.new()
	how_to_title.text = "How to use"
	how_to_title.add_theme_font_size_override("font_size", 16)
	add_child(how_to_title)

	var how_to := Label.new()
	how_to.text = (
		"1. Click Install / Update.\n"
		+ "2. Click Platform Tunnels to open the OpenAI site. Create a tunnel and paste its Tunnel ID above.\n"
		+ "3. On the same OpenAI site, open API Keys, create a separate API key, and paste it above as the Runtime key.\n"
		+ "4. Click ChatGPT Setup. Name the plugin, select Tunnel, choose your tunnel from the list, and set Auth to No auth. If this option is unavailable, enable Developer Mode in ChatGPT web settings first.\n"
		+ "5. Click Run — you're good to go! In web chat, type @ and choose the plugin name you just created."
	)
	how_to.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(how_to)

func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 88
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row

func _on_start_stop() -> void:
	if _manager.is_running():
		_manager.stop_tunnel()
	else:
		_manager.start_tunnel(_tunnel_id.text, _runtime_key.text)
	_refresh()

func _on_diagnostics_state_changed(running: bool) -> void:
	_diagnostics_btn.disabled = running
	_diagnostics_btn.text = "Checking..." if running else "Run diagnostics"
	if running:
		_diagnostics_output.text = "Running read-only diagnostics..."
		_copy_diagnostics_btn.disabled = true

func _on_diagnostics_finished(report: String) -> void:
	_diagnostics_output.text = report
	_copy_diagnostics_btn.disabled = report.is_empty()

func _copy_diagnostics_report() -> void:
	if _diagnostics_output.text.is_empty():
		return
	DisplayServer.clipboard_set(_diagnostics_output.text)
	_copy_diagnostics_btn.text = "Copied"
	get_tree().create_timer(1.5).timeout.connect(func():
		if is_instance_valid(_copy_diagnostics_btn):
			_copy_diagnostics_btn.text = "Copy sanitized report"
	)

func _refresh() -> void:
	if _manager == null:
		return
	_mcp_url.text = _manager.mcp_url()
	_mcp_url.tooltip_text = _manager.mcp_url()
	_start_btn.text = "Stop" if _manager.is_running() else "Start"
	_admin_btn.disabled = _manager.health_base_url().is_empty()
	if _manager.is_ready():
		_status.text = "● Ready"
		_status.add_theme_color_override("font_color", Color(0.45, 0.9, 0.55))
	elif _manager.is_running():
		_status.text = "◐ Starting"
		_status.add_theme_color_override("font_color", Color(1.0, 0.75, 0.25))
	elif _manager.binary_installed():
		_status.text = "○ Installed"
		_status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	else:
		_status.text = "○ Install tunnel"
		_status.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_message.text = _manager.status_message()
