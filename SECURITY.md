# Security

## Secrets

The runtime API key entered in the Godot dock is not deliberately persisted by this addon.

The Tunnel ID is stored as per-project editor metadata because it is an identifier rather than the runtime secret.

For auto-start, launch Godot with `CONTROL_PLANE_API_KEY` already present in its environment.

## Downloaded executable

This addon does not redistribute OpenAI's `tunnel-client`.

When the user explicitly clicks **Install / Update**, the addon:

1. queries the latest `openai/tunnel-client` GitHub release,
2. downloads the Windows x64 ZIP,
3. downloads the release `SHA256SUMS.txt`,
4. computes the ZIP SHA-256 locally,
5. refuses extraction if the hashes do not match,
6. extracts `tunnel-client.exe` to `user://godot_ai/chatgpt_tunnel/bin/`.

## Network exposure

The addon points the tunnel at Godot AI's HTTP MCP endpoint. It does not expose Godot AI's internal WebSocket port 9500.

The tunnel-client health/admin listener is configured on `127.0.0.1`.

## Diagnostic reports

Diagnostics perform read-only local checks and loopback HTTP probes. They do not adopt, stop, or kill tunnel-client processes that were not launched by the current addon session.

Before a report is displayed or copied, the addon redacts:

- the runtime key currently held in memory,
- values matching common OpenAI API-key patterns,
- bearer authorization values,
- tunnel IDs,
- the current user-home path.

Sanitization is defense in depth, not a guarantee against every possible sensitive log format. Review diagnostic reports before sharing them.
