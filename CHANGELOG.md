# Changelog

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
