# v0.3.0 — Godot AI 4.1

This release ports the addon from Godot AI 3.2.0 to **Godot AI 4.1**. The tunnel
lifecycle, dock, installer, and diagnostics from v0.2.0 are unchanged; what
changed is how the tunnel authenticates to Godot AI.

### Why this was needed

Godot AI 4 no longer accepts tokenless HTTP. Every request to its HTTP MCP
endpoint must carry `Authorization: Bearer <capability>`, where the capability
is a secret the server publishes in a private per-port record and rotates on
every server start. A tunnel started without it receives `401` for every call.

### Changed

- The dock reads the capability record for the HTTP port Godot AI is actually
  using (default 8000, custom ports honored) and passes the value to
  `tunnel-client` through an environment variable — never argv.
- Both `--mcp.extra-headers` and `--mcp.discovery-extra-headers` attach the
  bearer, so the startup initialize probe and OAuth discovery requests
  authenticate too.
- Start refuses to launch without a capability record and tells you to start the
  Godot AI server first, naming the port it looked for.
- The tunnel restarts itself when the capability rotates (that is, whenever
  Godot AI's server restarts), so a restarted editor does not leave a tunnel
  that silently returns 401s.
- Diagnostics show capability availability (never the value) and probe the MCP
  endpoint with the capability attached; `401` is reported as a rejected
  capability rather than as reachability.

### Target environment

- Godot 4.7
- Godot AI 4.1
- Windows x64

Godot AI must already be installed and enabled, with its server running:
https://github.com/hi-godot/godot-ai

This is an unofficial community companion addon and is not affiliated with OpenAI or the Godot AI project.
