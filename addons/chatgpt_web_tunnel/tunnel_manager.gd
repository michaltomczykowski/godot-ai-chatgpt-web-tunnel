@tool
extends Node

signal state_changed
signal message_changed(message: String)
signal install_finished(ok: bool, message: String)
signal diagnostics_state_changed(running: bool)
signal diagnostics_finished(report: String)

const ClientConfigurator := preload("res://addons/godot_ai/client_configurator.gd")
const TransportCapability := preload("res://addons/godot_ai/utils/transport_capability.gd")
const ADDON_VERSION := "0.3.0"
## Godot AI 4 rejects every HTTP request that does not carry
## `Authorization: Bearer <capability>`. The capability is handed to the child
## process through this environment variable so it never appears in argv, the
## tunnel log, or a diagnostic report. tunnel-client's `--mcp.extra-headers`
## resolves a header value only when the whole value is an `env:` reference.
const MCP_AUTH_ENV := "GODOT_AI_TUNNEL_MCP_AUTHORIZATION"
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
const DIAGNOSTIC_TIMEOUT := 3.0
const DIAGNOSTIC_LOG_LINES := 20

var _pid := -1
var _runtime_key := ""
var _tunnel_ready := false
var _installing := false
var _message := "Not started"
## The capability the running tunnel was started with. Godot AI rotates it
## whenever its server starts, so a change means the tunnel must restart.
var _started_capability := ""
var _release_request: HTTPRequest
var _asset_request: HTTPRequest
var _checksum_request: HTTPRequest
var _health_request: HTTPRequest
var _diagnostic_mcp_request: HTTPRequest
var _diagnostic_health_request: HTTPRequest
var _diagnostic_ready_request: HTTPRequest
var _health_timer: Timer
var _asset_name := ""
var _asset_url := ""
var _checksum_url := ""
var _tag := ""
var _zip_bytes := PackedByteArray()
var _diagnostics_running := false
var _diagnostic_pending := 0
var _diagnostic_base_lines: PackedStringArray = []
var _diagnostic_results := {}

func _ready() -> void:
	_ensure_dirs()
	_release_request = _make_request(_on_release_response)
	_asset_request = _make_request(_on_asset_response)
	_checksum_request = _make_request(_on_checksum_response)
	_health_request = _make_request(_on_health_response)
	_health_request.timeout = 2.0
	_diagnostic_mcp_request = _make_diagnostic_request("Godot AI MCP")
	_diagnostic_health_request = _make_diagnostic_request("Tunnel health")
	_diagnostic_ready_request = _make_diagnostic_request("Tunnel readiness")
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

func _make_diagnostic_request(label: String) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.timeout = DIAGNOSTIC_TIMEOUT
	request.request_completed.connect(_on_diagnostic_response.bind(label))
	add_child(request)
	return request

func diagnostics_running() -> bool:
	return _diagnostics_running

func run_diagnostics() -> void:
	if _diagnostics_running:
		return
	_diagnostics_running = true
	_diagnostic_pending = 0
	_diagnostic_results.clear()
	_diagnostic_base_lines = PackedStringArray([
		"ChatGPT Web Tunnel diagnostics",
		"Generated: %s" % Time.get_datetime_string_from_system(),
		"Platform: %s %s" % [OS.get_name(), Engine.get_architecture_name()],
		"Addon version: %s" % ADDON_VERSION,
		"",
		"Installation",
		"- Executable: %s" % ProjectSettings.globalize_path(binary_path()),
		"- Installed: %s" % _yes_no(binary_installed()),
		"- Client version: %s" % _client_version_summary(),
		"",
		"Processes",
		"- Managed PID: %s" % (str(_pid) if _pid > 0 else "none"),
		"- Managed PID alive: %s" % _yes_no(is_running()),
		"- PID file: %s" % _pid_file_summary(),
		"- External tunnel-client PIDs: %s" % _external_pid_summary(),
		"- External processes are never stopped or adopted automatically.",
		"",
		"Endpoints",
		"- Godot AI MCP: %s" % mcp_url(),
		"- Godot AI HTTP capability: %s" % _capability_summary(),
		"- Health URL file: %s" % _health_file_summary(),
	])
	diagnostics_state_changed.emit(true)
	_queue_diagnostic_request(_diagnostic_mcp_request, mcp_url(), "Godot AI MCP")
	var health_url := health_base_url()
	if health_url.is_empty():
		_diagnostic_results["Tunnel health"] = "not checked (health URL unavailable)"
		_diagnostic_results["Tunnel readiness"] = "not checked (health URL unavailable)"
	else:
		_queue_diagnostic_request(_diagnostic_health_request, health_url + "/healthz", "Tunnel health")
		_queue_diagnostic_request(_diagnostic_ready_request, health_url + "/readyz", "Tunnel readiness")
	if _diagnostic_pending == 0:
		_finish_diagnostics()

func _queue_diagnostic_request(request: HTTPRequest, url: String, label: String) -> void:
	if url.is_empty():
		_diagnostic_results[label] = "not checked (URL unavailable)"
		return
	var headers := PackedStringArray()
	if label == "Godot AI MCP":
		var authorization := authorization_header_value()
		if not authorization.is_empty():
			headers.append("Authorization: " + authorization)
	var err := request.request(url, headers)
	if err != OK:
		_diagnostic_results[label] = "request failed to start (%s)" % error_string(err)
		return
	_diagnostic_pending += 1


## Availability of the bearer capability, never its value.
func _capability_summary() -> String:
	if http_capability().is_empty():
		return "missing (start the Godot AI server in its dock)"
	return "available for port %d (bearer attached; value never reported)" % ClientConfigurator.http_port()


func _on_diagnostic_response(
	result: int,
	code: int,
	_headers: PackedStringArray,
	_body: PackedByteArray,
	label: String,
) -> void:
	var summary := "unreachable"
	if result == HTTPRequest.RESULT_SUCCESS and code > 0:
		if label == "Godot AI MCP":
			if code == 401:
				summary = "reachable, but the HTTP capability was rejected (HTTP 401)"
			else:
				summary = "reachable (HTTP %d)" % code
		elif code >= 200 and code < 300:
			summary = "OK (HTTP %d)" % code
		else:
			summary = "responded (HTTP %d)" % code
	_diagnostic_results[label] = summary
	_diagnostic_pending = maxi(0, _diagnostic_pending - 1)
	if _diagnostic_pending == 0:
		_finish_diagnostics()

func _finish_diagnostics() -> void:
	var lines := _diagnostic_base_lines.duplicate()
	for label in ["Godot AI MCP", "Tunnel health", "Tunnel readiness"]:
		lines.append("- %s: %s" % [label, String(_diagnostic_results.get(label, "not checked"))])
	lines.append("")
	lines.append("Files")
	lines.append("- PID path: %s" % ProjectSettings.globalize_path(PID_PATH))
	lines.append("- Health URL path: %s" % ProjectSettings.globalize_path(HEALTH_URL_PATH))
	lines.append("- Log path: %s" % ProjectSettings.globalize_path(LOG_PATH))
	lines.append("")
	lines.append("Recent sanitized log lines")
	lines.append_array(_recent_sanitized_log_lines())
	lines.append("")
	lines.append("Secrets, API keys, tunnel IDs, and authorization values are redacted.")
	var report := _sanitize_text("\n".join(lines))
	_diagnostics_running = false
	diagnostics_state_changed.emit(false)
	diagnostics_finished.emit(report)

func _yes_no(value: bool) -> String:
	return "yes" if value else "no"

func _client_version_summary() -> String:
	if not binary_installed():
		return "unavailable"
	var output: Array = []
	var exit_code := OS.execute(
		ProjectSettings.globalize_path(binary_path()),
		PackedStringArray(["--version"]),
		output,
		true,
		false,
	)
	if exit_code != 0 or output.is_empty():
		return "could not determine"
	return _sanitize_text(String(output[0]).strip_edges()).replace("\n", " ")

func _pid_file_summary() -> String:
	if not FileAccess.file_exists(PID_PATH):
		return "missing"
	var value := FileAccess.get_file_as_string(PID_PATH).strip_edges()
	return value if value.is_valid_int() else "invalid"

func _health_file_summary() -> String:
	if not FileAccess.file_exists(HEALTH_URL_PATH):
		return "missing"
	return health_base_url() if not health_base_url().is_empty() else "invalid"

func _external_pid_summary() -> String:
	var external: PackedStringArray = []
	for pid in _running_tunnel_pids():
		if pid != _pid:
			external.append(str(pid))
	return ", ".join(external) if not external.is_empty() else "none detected"

func _running_tunnel_pids() -> Array[int]:
	var pids: Array[int] = []
	if OS.get_name() != "Windows":
		return pids
	var output: Array = []
	var command := (
		"Get-Process -Name tunnel-client -ErrorAction SilentlyContinue | "
		+ "ForEach-Object { Write-Output $_.Id }"
	)
	var exit_code := OS.execute(
		"powershell.exe",
		PackedStringArray(["-NoProfile", "-NonInteractive", "-Command", command]),
		output,
		true,
		false,
	)
	if exit_code != 0 or output.is_empty():
		return pids
	for raw_line in String(output[0]).split("\n"):
		var value := String(raw_line).strip_edges()
		if value.is_valid_int():
			pids.append(int(value))
	return pids

func _recent_sanitized_log_lines() -> PackedStringArray:
	if not FileAccess.file_exists(LOG_PATH):
		return PackedStringArray(["- Log file not found."])
	var file := FileAccess.open(LOG_PATH, FileAccess.READ)
	if file == null:
		return PackedStringArray(["- Log file could not be read."])
	var tail := PackedStringArray()
	while not file.eof_reached():
		var raw_line := file.get_line()
		if not raw_line.strip_edges().is_empty():
			tail.append(raw_line)
			if tail.size() > DIAGNOSTIC_LOG_LINES:
				tail.remove_at(0)
	file.close()
	var result := PackedStringArray()
	for raw_line in tail:
		var line := _sanitize_text(String(raw_line).strip_edges())
		if not line.is_empty():
			result.append("  " + line)
	if result.is_empty():
		result.append("- Log file is empty.")
	return result

func _sanitize_text(value: String) -> String:
	var sanitized := value
	if OS.has_environment("USERPROFILE"):
		var user_home := OS.get_environment("USERPROFILE").strip_edges()
		if not user_home.is_empty():
			sanitized = sanitized.replace(user_home, "<user-home>")
	if OS.has_environment("HOME"):
		var unix_home := OS.get_environment("HOME").strip_edges()
		if not unix_home.is_empty():
			sanitized = sanitized.replace(unix_home, "<user-home>")
	if not _runtime_key.is_empty():
		sanitized = sanitized.replace(_runtime_key, "<redacted-api-key>")
	var patterns := {
		"(?i)sk-[a-z0-9_-]+": "<redacted-api-key>",
		"(?i)tunnel_[a-z0-9_-]+": "<redacted-tunnel-id>",
		"(?i)(authorization:\\s*bearer\\s+)[^\\s]+": "$1<redacted>",
		"(?i)(api[-_. ]?key[=: ]+)[^\\s,;]+": "$1<redacted>",
	}
	for pattern in patterns:
		var regex := RegEx.new()
		if regex.compile(pattern) == OK:
			sanitized = regex.sub(sanitized, patterns[pattern], true)
	return sanitized


func mcp_url() -> String:
	return ClientConfigurator.http_url()


## The active Godot AI HTTP capability, read from the capability record the
## server publishes for the port the Godot AI dock is using. Empty when the
## server is not running; the record rotates on every server start.
func http_capability() -> String:
	var record := TransportCapability.read_for_http_port(ClientConfigurator.http_port())
	return str(record.get("http", ""))


## The complete Authorization header value Godot AI 4 expects, or "" when no
## server is running.
func authorization_header_value() -> String:
	var capability := http_capability()
	return "" if capability.is_empty() else "Bearer " + capability


## The tunnel-client argv. Extracted so the header wiring is testable without
## starting a process.
func tunnel_args(tunnel_id: String) -> PackedStringArray:
	return PackedStringArray([
		"run",
		"--control-plane.tunnel-id=" + tunnel_id,
		"--control-plane.api-key=env:CONTROL_PLANE_API_KEY",
		"--mcp.server-url=" + mcp_url(),
		"--mcp.extra-headers=Authorization: env:" + MCP_AUTH_ENV,
		"--mcp.discovery-extra-headers=Authorization: env:" + MCP_AUTH_ENV,
		"--mcp.startup-wait-timeout=20s",
		"--health.listen-addr=127.0.0.1:0",
		"--health.url-file=" + ProjectSettings.globalize_path(HEALTH_URL_PATH),
		"--pid.file=" + ProjectSettings.globalize_path(PID_PATH),
		"--log.file=" + ProjectSettings.globalize_path(LOG_PATH),
		"--log.level=info",
	])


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
	## Godot AI 4 authenticates every HTTP request with a bearer capability that
	## rotates on each server start. Without the current record the tunnel could
	## only ever receive 401s, so refuse to start and say what to do instead.
	var capability := http_capability()
	if capability.is_empty():
		_set_message(
			"Godot AI capability for port %d not found. Start the Godot AI server in its dock, then try again."
			% ClientConfigurator.http_port()
		)
		return false
	save_tunnel_id(tunnel_id)
	_ensure_dirs()
	if FileAccess.file_exists(HEALTH_URL_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(HEALTH_URL_PATH))
	var args := tunnel_args(tunnel_id)
	var had_key_env := OS.has_environment("CONTROL_PLANE_API_KEY")
	var old_key_env := OS.get_environment("CONTROL_PLANE_API_KEY") if had_key_env else ""
	var had_auth_env := OS.has_environment(MCP_AUTH_ENV)
	var old_auth_env := OS.get_environment(MCP_AUTH_ENV) if had_auth_env else ""
	OS.set_environment("CONTROL_PLANE_API_KEY", key)
	OS.set_environment(MCP_AUTH_ENV, "Bearer " + capability)
	_pid = OS.create_process(ProjectSettings.globalize_path(binary_path()), args, false)
	if had_key_env:
		OS.set_environment("CONTROL_PLANE_API_KEY", old_key_env)
	else:
		OS.unset_environment("CONTROL_PLANE_API_KEY")
	if had_auth_env:
		OS.set_environment(MCP_AUTH_ENV, old_auth_env)
	else:
		OS.unset_environment(MCP_AUTH_ENV)
	_tunnel_ready = false
	if _pid <= 0:
		_pid = -1
		_started_capability = ""
		_set_message("Failed to start tunnel-client.")
		return false
	_started_capability = capability
	_set_message("Tunnel started; waiting for readiness...")
	state_changed.emit()
	return true


func stop_tunnel() -> void:
	if is_running():
		OS.kill(_pid)
	_pid = -1
	_tunnel_ready = false
	_started_capability = ""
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
		_started_capability = ""
		_set_message("Tunnel process exited. Check tunnel-client.log.")
		state_changed.emit()
		return
	if is_running() and _capability_rotated():
		## Godot AI rotates its capability on every server start, so a running
		## tunnel would keep sending a rejected bearer. Restart it with the new
		## record instead of leaving a tunnel that silently 401s.
		_set_message("Godot AI server restarted; restarting the tunnel with the new capability...")
		stop_tunnel()
		start_tunnel()
		return
	if not is_running() or _health_request.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		return
	var base := health_base_url()
	if not base.is_empty():
		_health_request.request(base + "/readyz")


## True once the published capability differs from the one the running tunnel
## was started with. A missing record (server stopped) is not a rotation.
func _capability_rotated() -> bool:
	if _started_capability.is_empty():
		return false
	var current := http_capability()
	return not current.is_empty() and current != _started_capability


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
