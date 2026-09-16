# ChatGPT Web Tunnel for Godot AI

A small Godot editor companion addon that lets you connect the local **Godot AI MCP server** to **ChatGPT Developer Mode** using OpenAI's official Secure MCP Tunnel client — directly from the Godot editor.

> Unofficial community addon. Not affiliated with or endorsed by OpenAI or the Godot AI project.

IN SHORT: This allows you to use your ChatGPT WEB USAGE, not CODEX USAGE, by just prompting the Godot Editor via our WEB GPT account, like a normal chat on our phone/desktop.
This allows you to save LOTS of usage/tokens on simple tasks, but anything complex/agentic related still should be done inside Codex.

## What it adds

A **ChatGPT Web** dock inside Godot with:

- automatic Godot AI local MCP URL display
- **Install / Update** for the official OpenAI `tunnel-client`
- SHA-256 verification against the official release checksum file
- Tunnel ID field
- runtime API key field (not persisted)
- Start / Stop controls
- readiness indicator
- read-only diagnostics for installation, processes, endpoints, and logs
- detection of external `tunnel-client` processes without controlling them
- copyable sanitized diagnostic reports
- tunnel Admin UI shortcut
- OpenAI Platform Tunnels shortcut
- ChatGPT Setup shortcut
- optional auto-start through `CONTROL_PLANE_API_KEY`
- in-editor setup instructions

## Architecture

```text
ChatGPT Web
    |
    | OpenAI Secure MCP Tunnel
    v
OpenAI tunnel-client
    |
    | HTTP MCP + Authorization: Bearer <Godot AI capability>
    v
127.0.0.1:8000/mcp
    |
    v
Godot AI
    |
    | internal WebSocket
    v
127.0.0.1:9500
    |
    v
Godot Editor
```

**Port 9500 is not exposed by this addon.**

Godot AI 4 rejects every HTTP request that does not carry the bearer capability
it publishes for the active HTTP port, and it rotates that capability on every
server start. The dock reads the current record, hands the value to
`tunnel-client` through an environment variable (never argv), attaches it with
`--mcp.extra-headers` / `--mcp.discovery-extra-headers`, and restarts the tunnel
when the capability rotates.

## Requirements

This v0.3.0 release was built for:

- Windows x64
- Godot 4.7
- Godot AI 4.1
- The Godot AI HTTP MCP endpoint the dock publishes (default port 8000; custom
  ports are read from Godot AI's settings)

Automatic `tunnel-client` installation in this release is Windows x64 only.

## Installation

1. Install and enable [Godot AI](https://github.com/hi-godot/godot-ai).
2. Install this addon either way:
   - Download the addon archive from the [latest
     release](https://github.com/michaltomczykowski/godot-ai-chatgpt-web-tunnel/releases/latest)
     and extract it into your project root; the archive contains
     `addons/chatgpt_web_tunnel/`.
   - Or copy the `addons/chatgpt_web_tunnel/` directory from this repository
     into your Godot project.
3. Open **Project → Project Settings → Plugins**.
4. Enable **ChatGPT Web Tunnel for Godot AI**.
5. Open the **ChatGPT Web** dock.

## How to use

1. Click **Install / Update**.
2. Click **Platform Tunnels** to open the OpenAI site. Create a tunnel and paste its Tunnel ID into the dock.
3. On the OpenAI site, open **API Keys**, create a separate API key for the tunnel, and paste it into **Runtime key**.
4. Click **ChatGPT Setup**. Name the plugin/app, select **Tunnel**, choose the tunnel from the list, and set authentication to **No auth**. If the necessary developer options are missing, enable **Developer Mode** in ChatGPT web settings first.
5. Click **Start** in Godot and wait for **Ready**.

In ChatGPT web chat, type `@` and choose the plugin/app name you created.

## Diagnostics

Click **Run diagnostics** in the dock to inspect:

- the installed tunnel-client path and reported version
- the process managed by the current editor session
- other running `tunnel-client` process IDs, reported as external
- the PID and health URL files
- the availability (never the value) of Godot AI's HTTP bearer capability
- Godot AI MCP reachability, probed with the capability attached
- tunnel `/healthz` and `/readyz` responses
- the most recent tunnel log lines

Diagnostics are read-only. The addon does not adopt, stop, or kill external processes. **Copy sanitized report** redacts runtime keys, bearer credentials, tunnel IDs, and the local user-home path before placing the report on the clipboard.

## Security

- Runtime API keys typed into the dock are held in memory and are not written to project files or EditorSettings by this addon.
- The Tunnel ID is stored as per-project editor metadata.
- The runtime key is passed to the child `tunnel-client` process using `CONTROL_PLANE_API_KEY`.
- Godot AI's HTTP bearer capability is read from the server's capability record and passed to the child process through an environment variable. It never appears in argv, project files, EditorSettings, or diagnostic reports.
- `tunnel-client` health/admin binds to `127.0.0.1`.
- Godot AI's internal port `9500` stays local.
- The downloaded Windows archive is verified with the official `SHA256SUMS.txt` before extraction.
- No OpenAI executable is bundled in this repository.
- Diagnostic reports redact known credential formats, tunnel IDs, and the local user-home path. Review any report before sharing it.

## Files installed

```text
addons/chatgpt_web_tunnel/
├─ plugin.cfg
├─ plugin.gd
├─ tunnel_panel.gd
└─ tunnel_manager.gd
```

The downloaded OpenAI tunnel client is stored under Godot's `user://godot_ai/chatgpt_tunnel/`, not inside your project.

## License

MIT. See [LICENSE](LICENSE).

OpenAI, ChatGPT, Godot, and Godot AI names and marks belong to their respective owners.
