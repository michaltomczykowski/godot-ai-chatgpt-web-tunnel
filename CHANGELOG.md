# Changelog

## 0.3.0

- Ported to Godot AI 4.1. Godot AI 4 rejects every HTTP request without the
  bearer capability it publishes for the active HTTP port, so the dock now reads
  that record and attaches `Authorization: Bearer …` to every tunneled request.
- The tunnel starts only when the capability record exists; otherwise the dock
  names the port it looked for and says to start the Godot AI server first.
- The tunnel restarts itself when Godot AI rotates the capability (every server
  start), so a restarted editor no longer leaves a tunnel that returns 401s.
- Custom Godot AI HTTP ports are honored through Godot AI's own endpoint
  settings; the addon no longer assumes port 8000.
- Diagnostics report capability availability (never its value) and probe the MCP
  endpoint with the capability attached, so "reachable but rejected (HTTP 401)"
  is distinguishable from "unreachable".

## 0.2.0

- Added read-only diagnostics in the Godot dock.
- Added tunnel-client version, managed PID, PID-file, and health-file checks.
- Added detection of external tunnel-client processes without adopting or stopping them.
- Added Godot AI MCP, `/healthz`, and `/readyz` probes.
- Added recent sanitized log output and a copy-to-clipboard report action.
- Redacts runtime keys, bearer values, tunnel IDs, and local user-home paths from reports.
- Made the expanded dock vertically scrollable.
- Updated release automation to publish the prebuilt, manifest-verified addon archive.

## 0.1.0

Initial release candidate.

- ChatGPT Web Tunnel dock inside Godot.
- OpenAI Secure MCP Tunnel start/stop lifecycle.
- Official `openai/tunnel-client` installer/updater for Windows x64.
- SHA-256 verification before extraction.
- Godot AI MCP URL integration.
- Runtime key kept out of project settings.
- `/readyz` readiness status.
- Admin UI, Platform Tunnels, and ChatGPT Setup shortcuts.
- Optional environment-variable auto-start.
- In-editor 1–5 setup guide.
