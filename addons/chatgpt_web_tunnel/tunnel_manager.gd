@tool
extends Node

signal state_changed
signal message_changed(message: String)
signal install_finished(ok: bool, message: String)

const ClientConfigurator := preload("res://addons/godot_ai/client_configurator.gd")
const RELEASES_API := "https://api.github.com/repos/openai/tunnel-client/releases/latest"
const RELEASES_PAGE := "https://github.com/openai/tunnel-client/releases/latest"
const PLATFORM_TUNNELS := "https://platform.openai.com/settings/organization/tunnels"
const CHATGPT_SETUP := "https://chatgpt.com/plugins#settings/Connectors?create-connector=true&redirectAfter=%2Fplugins"
const INSTALL_DIR := "user://godot_ai/chatgpt_tunnel"
const BIN_DIR := INSTALL_DIR + "/bin"
const TEMP_DIR := INSTALL_DIR + "/tmp"
const HEALTH_URL_PATH := INSTALL_DIR + "/health.url"
const PID_PATH := INSTALL_DIR + "/tunnel-client.pid"
const LOG_PATH := INSTALL_DIR + "/tunnel-client.log"
const META_SECTION := "chatgpt_web_tunnel"
const META_TUNNEL_ID := "tunnel_id"
const META_AUTOSTART := "auto_start"

var _pid := -1
var _runtime_key := ""
var _tunnel_ready := false
var _installing := false
var _message := "Not started"
var _release_request: HTTPRequest
var _asset_request: HTTPRequest
var _checksum_request: HTTPRequest
var _health_request: HTTPRequest
var _health_timer: Timer
var _asset_name := ""
var _asset_url := ""
var _checksum_url := ""
var _tag := ""
var _zip_bytes := PackedByteArray()

func _ready() -> void:
	_ensure_dirs()
	_release_request = _make_request(_on_release_response)
	_asset_request = _make_request(_on_asset_response)
	_checksum_request = _make_request(_on_checksum_response)
	_health_request = _make_request(_on_health_response)
	_health_request.timeout = 2.0
	_health_timer = Timer.new()
	_health_timer.wait_time = 2.0
	_health_timer.timeout.connect(_poll_health)
	add_child(_health_timer)
	_health_timer.start()
	if load_auto_start():
		call_deferred("_try_auto_start")

func _exit_tree() -> void:
	stop_tunnel()

func _make_request(callback: Callable) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.request_completed.connect(callback)
	add_child(request)
	return request

func mcp_url() -> String:
	return ClientConfigurator.http_url()

func binary_path() -> String:
	return BIN_DIR + ("/tunnel-client.exe" if OS.get_name() == "Windows" else "/tunnel-client")

func binary_installed() -> bool:
	return FileAccess.file_exists(binary_path())

func is_running() -> bool:
	return _pid > 0 and OS.is_process_running(_pid)

func is_ready() -> bool:
	return is_running() and _tunnel_ready

func status_message() -> String:
	return _message

func set_runtime_key(value: String) -> void:
	_runtime_key = value.strip_edges()

func save_tunnel_id(value: String) -> void:
	var es := EditorInterface.get_editor_settings()
	if es != null:
		es.set_project_metadata(META_SECTION, META_TUNNEL_ID, value.strip_edges())

func load_tunnel_id() -> String:
	var es := EditorInterface.get_editor_settings()
	return "" if es == null else String(es.get_project_metadata(META_SECTION, META_TUNNEL_ID, ""))

func save_auto_start(enabled: bool) -> void:
	var es := EditorInterface.get_editor_settings()
	if es != null:
		es.set_project_metadata(META_SECTION, META_AUTOSTART, enabled)

func load_auto_start() -> bool:
	var es := EditorInterface.get_editor_settings()
	return false if es == null else bool(es.get_project_metadata(META_SECTION, META_AUTOSTART, false))

func health_base_url() -> String:
	if not FileAccess.file_exists(HEALTH_URL_PATH):
		return ""
	return FileAccess.get_file_as_string(HEALTH_URL_PATH).strip_edges().trim_suffix("/")

func install_or_update() -> void:
	if _installing:
		return
	if OS.get_name() != "Windows" or Engine.get_architecture_name() != "x86_64":
		_set_message("Automatic install currently supports Windows x64; opening official releases.")
		OS.shell_open(RELEASES_PAGE)
		return
	_installing = true
	_set_message("Checking latest OpenAI tunnel-client release...")
	var err := _release_request.request(RELEASES_API, PackedStringArray(["Accept: application/vnd.github+json", "User-Agent: Godot-ChatGPT-Web-Tunnel"]))
	if err != OK:
		_install_failed("Could not start release lookup: %s" % error_string(err))

func _on_release_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		_install_failed("Release lookup failed (HTTP %d)" % code)
		return
	var data = JSON.parse_string(body.get_string_from_utf8())
	if not (data is Dictionary):
		_install_failed("Invalid GitHub release metadata")
		return
	_tag = String(data.get("tag_name", ""))
	_asset_name = "tunnel-client-%s-windows-amd64.zip" % _tag
	_asset_url = ""
	_checksum_url = ""
	for asset in data.get("assets", []):
		if asset is Dictionary:
			var name := String(asset.get("name", ""))
			if name == _asset_name:
				_asset_url = String(asset.get("browser_download_url", ""))
			elif name == "SHA256SUMS.txt":
				_checksum_url = String(asset.get("browser_download_url", ""))
	if _asset_url.is_empty() or _checksum_url.is_empty():
		_install_failed("Required Windows asset/checksum file not found in %s" % _tag)
		return
	_set_message("Downloading %s..." % _asset_name)
	var err := _asset_request.request(_asset_url, PackedStringArray(["User-Agent: Godot-ChatGPT-Web-Tunnel"]))
	if err != OK:
		_install_failed("Could not start binary download: %s" % error_string(err))

func _on_asset_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		_install_failed("Binary download failed (HTTP %d)" % code)
		return
	_zip_bytes = body
	_set_message("Downloading official SHA256SUMS.txt...")
	var err := _checksum_request.request(_checksum_url, PackedStringArray(["User-Agent: Godot-ChatGPT-Web-Tunnel"]))
	if err != OK:
		_install_failed("Could not start checksum download: %s" % error_string(err))

func _on_checksum_response(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300:
		_install_failed("Checksum download failed (HTTP %d)" % code)
		return
	var expected := _find_checksum(body.get_string_from_utf8(), _asset_name)
	if expected.is_empty():
		_install_failed("Checksum entry missing for %s" % _asset_name)
		return
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(_zip_bytes)
	var actual := hash.finish().hex_encode().to_lower()
	if actual != expected.to_lower():
		_install_failed("SHA-256 verification failed. Nothing installed.")
		return
	if not _extract_binary(_zip_bytes):
		_install_failed("Verified archive did not contain tunnel-client.exe")
		return
	_installing = false
	_zip_bytes = PackedByteArray()
	_set_message("Installed OpenAI tunnel-client %s (SHA-256 verified)." % _tag)
	install_finished.emit(true, _message)
	state_changed.emit()

func _find_checksum(text: String, filename: String) -> String:
	for raw in text.split("\n"):
		var line := String(raw).strip_edges()
		if line.ends_with(filename):
			var parts := line.split(" ", false)
			if not parts.is_empty() and String(parts[0]).length() == 64:
				return String(parts[0])
	return ""

func _extract_binary(bytes: PackedByteArray) -> bool:
	_ensure_dirs()
	var zip_path := TEMP_DIR + "/" + _asset_name
	var f := FileAccess.open(zip_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	var zip := ZIPReader.new()
	if zip.open(zip_path) != OK:
		return false
	var exe := PackedByteArray()
	for entry in zip.get_files():
		if String(entry).get_file().to_lower() == "tunnel-client.exe":
			exe = zip.read_file(entry)
			break
	zip.close()
	if exe.is_empty():
		return false
	var out := FileAccess.open(binary_path(), FileAccess.WRITE)
	if out == null:
		return false
	out.store_buffer(exe)
	out.close()
	return true

func start_tunnel(tunnel_id_override: String = "", runtime_key_override: String = "") -> bool:
	if is_running():
		return true
	if not binary_installed():
		_set_message("Install tunnel-client first.")
		return false
	var tunnel_id := tunnel_id_override.strip_edges()
	if tunnel_id.is_empty():
		tunnel_id = load_tunnel_id()
	if not tunnel_id.begins_with("tunnel_"):
		_set_message("Paste a valid OpenAI tunnel ID first.")
		return false
	var key := runtime_key_override.strip_edges()
	if key.is_empty():
		key = _effective_runtime_key()
	if key.is_empty():
		_set_message("Runtime API key required for this session, or set CONTROL_PLANE_API_KEY before launching Godot.")
		return false
	save_tunnel_id(tunnel_id)
	_ensure_dirs()
	if FileAccess.file_exists(HEALTH_URL_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(HEALTH_URL_PATH))
	var args := PackedStringArray([
		"run",
		"--control-plane.tunnel-id=" + tunnel_id,
		"--control-plane.api-key=env:CONTROL_PLANE_API_KEY",
		"--mcp.server-url=" + mcp_url(),
		"--mcp.startup-wait-timeout=20s",
		"--health.listen-addr=127.0.0.1:0",
		"--health.url-file=" + ProjectSettings.globalize_path(HEALTH_URL_PATH),
		"--pid.file=" + ProjectSettings.globalize_path(PID_PATH),
		"--log.file=" + ProjectSettings.globalize_path(LOG_PATH),
		"--log.level=info"
	])
	var had_env := OS.has_environment("CONTROL_PLANE_API_KEY")
	var old_env := OS.get_environment("CONTROL_PLANE_API_KEY") if had_env else ""
	OS.set_environment("CONTROL_PLANE_API_KEY", key)
	_pid = OS.create_process(ProjectSettings.globalize_path(binary_path()), args, false)
	if had_env:
		OS.set_environment("CONTROL_PLANE_API_KEY", old_env)
	else:
		OS.unset_environment("CONTROL_PLANE_API_KEY")
	_tunnel_ready = false
	if _pid <= 0:
		_pid = -1
		_set_message("Failed to start tunnel-client.")
		return false
	_set_message("Tunnel started; waiting for readiness...")
	state_changed.emit()
	return true

func stop_tunnel() -> void:
	if is_running():
		OS.kill(_pid)
	_pid = -1
	_tunnel_ready = false
	_set_message("Tunnel stopped.")
	state_changed.emit()

func open_admin_ui() -> void:
	var base := health_base_url()
	if base.is_empty():
		_set_message("Admin UI becomes available after the tunnel starts.")
		return
	OS.shell_open(base + "/ui")

func open_platform_tunnels() -> void:
	OS.shell_open(PLATFORM_TUNNELS)

func open_chatgpt_setup() -> void:
	OS.shell_open(CHATGPT_SETUP)

func _poll_health() -> void:
	if _pid > 0 and not OS.is_process_running(_pid):
		_pid = -1
		_tunnel_ready = false
		_set_message("Tunnel process exited. Check tunnel-client.log.")
		state_changed.emit()
		return
	if not is_running() or _health_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var base := health_base_url()
	if not base.is_empty():
		_health_request.request(base + "/readyz")

func _on_health_response(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	var ready_now := result == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300
	if ready_now != _tunnel_ready:
		_tunnel_ready = ready_now
		_set_message("Tunnel ready for ChatGPT." if _tunnel_ready else "Tunnel running but not ready.")
		state_changed.emit()

func _try_auto_start() -> void:
	if binary_installed() and not load_tunnel_id().is_empty() and not _effective_runtime_key().is_empty():
		start_tunnel()

func _effective_runtime_key() -> String:
	if not _runtime_key.is_empty():
		return _runtime_key
	return OS.get_environment("CONTROL_PLANE_API_KEY").strip_edges() if OS.has_environment("CONTROL_PLANE_API_KEY") else ""

func _ensure_dirs() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(BIN_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(TEMP_DIR))

func _install_failed(message: String) -> void:
	_installing = false
	_zip_bytes = PackedByteArray()
	_set_message(message)
	install_finished.emit(false, message)

func _set_message(value: String) -> void:
	_message = value
	message_changed.emit(value)
