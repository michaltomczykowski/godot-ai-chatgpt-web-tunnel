# v0.2.0 — Diagnostics

This release adds read-only troubleshooting tools directly to the ChatGPT Web dock while preserving the v0.1.0 tunnel lifecycle and credential handling.

### New

- Inspect the installed tunnel-client path and reported version.
- Check the process managed by the current Godot editor session.
- Detect other running tunnel-client processes as external without adopting or stopping them.
- Inspect PID-file and health-URL-file state.
- Probe the Godot AI MCP endpoint and tunnel `/healthz` and `/readyz` endpoints.
- Display the latest sanitized tunnel log lines.
- Copy a sanitized diagnostic report to the clipboard.
- Scroll the expanded dock vertically on smaller editor layouts.

### Safety

- Diagnostics are read-only.
- External tunnel-client processes are never stopped or adopted automatically.
- Reports redact runtime keys, common API-key formats, bearer values, tunnel IDs, and local user-home paths.
- Users should still review a diagnostic report before sharing it.

### Target environment

- Godot 4.7
- Godot AI 3.2.0
- Windows x64

Godot AI must already be installed and enabled:
https://github.com/hi-godot/godot-ai

This is an unofficial community companion addon and is not affiliated with OpenAI or the Godot AI project.
