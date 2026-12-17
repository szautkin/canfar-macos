# Connecting an AI agent to Verbinal

This file is for AI assistants — Claude, Codex, Copilot, Cursor, Gemini or any other — that the person
using Verbinal has asked to connect to it. It is not about working on Verbinal's source code (see
`CONTRIBUTING.md` for that).

Verbinal is a Mac app for the Canadian Astronomy Data Centre and the CANFAR science platform: archive
search, FITS image, data-cube and spectrum viewers, VOSpace storage, platform sessions and batch jobs,
Remote Compute and Remote Analysis. Everything a person can do in it, an agent can do too: nearly 280
tools, over the Model Context Protocol (MCP).

## How it connects

- **A local stdio MCP server.** Your client launches Verbinal's own program with one argument, `mcp`.
  That process relays to the running Verbinal app over a socket inside Verbinal's sandbox container,
  which only this Mac user can reach.
- **No network port, no URL, no API key, no environment variables.**
- **Server name:** use `verbinal-canfar`. It is the name Verbinal's own setup uses.
- **Verbinal has to be running**, with external AI agents allowed.

## 1. Is Verbinal installed?

```sh
mdfind "kMDItemCFBundleIdentifier == 'com.codebg.Verbinal'"
```

This prints where the app is — usually `/Applications/Verbinal.app`. If it prints nothing, Verbinal is
not installed; it is free on the Mac App Store (search for Verbinal).

## 2. The person allows AI agents

The server is off until the person turns it on, and turning it on is their decision. Ask them to:

1. Open Verbinal.
2. Go to **Settings** (⌘,) ▸ **AI Agent**.
3. Turn on **Allow external AI agents**.

If their assistant is **Claude Desktop** or **Claude Code**, the **AI Assistant** tile on Verbinal's
home screen runs a wizard that does steps 2 to 4 for them. The user manual explains all of it to the
person, in English and French: [docs/manual/en/12-ai-assistant.md](docs/manual/en/12-ai-assistant.md).
The whole manual is online at https://docs.verbinal.com/, with an index for agents at
https://docs.verbinal.com/llms.txt and every page in Markdown.

## 3. The command

The server is the app's own executable, with the argument `mcp`:

```text
/Applications/Verbinal.app/Contents/MacOS/Verbinal mcp
```

Use the path `mdfind` printed, with `/Contents/MacOS/Verbinal` after it. **Settings ▸ MCP Clients**
shows the exact command for this Mac, and copies it — use that for a development build run from Xcode,
whose app is elsewhere.

## 4. Register it with your client

Every client needs the same three things:

- **Name:** `verbinal-canfar`
- **Command:** the full path to `Verbinal.app/Contents/MacOS/Verbinal`
- **Arguments:** `["mcp"]`

Add it to the client's configuration **without removing the servers already there**. Most clients need
a restart or a reload before a new server appears.

**Claude Code**

```sh
claude mcp add --transport stdio --scope user verbinal-canfar -- '/Applications/Verbinal.app/Contents/MacOS/Verbinal' 'mcp'
```

**Claude Desktop:** `~/Library/Application Support/Claude/claude_desktop_config.json`, or let Verbinal's
wizard write it

```json
{ "mcpServers": { "verbinal-canfar": { "command": "/Applications/Verbinal.app/Contents/MacOS/Verbinal", "args": ["mcp"] } } }
```

**OpenAI Codex:** `~/.codex/config.toml`

```toml
[mcp_servers.verbinal-canfar]
command = "/Applications/Verbinal.app/Contents/MacOS/Verbinal"
args = ["mcp"]
```

**These clients take the same `mcpServers` entry as Claude Desktop:**

- **Cursor:** `~/.cursor/mcp.json`
- **Gemini CLI:** `~/.gemini/settings.json`
- **Windsurf:** `~/.codeium/windsurf/mcp_config.json`

**VS Code (GitHub Copilot agent mode):** the user or workspace `mcp.json`

```json
{ "servers": { "verbinal-canfar": { "type": "stdio", "command": "/Applications/Verbinal.app/Contents/MacOS/Verbinal", "args": ["mcp"] } } }
```

**Any other client** that can launch a stdio MCP server works the same way.

## 5. Check it works

Call `describe_app`. It answers with the app's version and what it can do. While Verbinal is closed the
server still connects, and every tool answers that Verbinal is not running; once the person starts it,
the server finds it by itself. Whenever your tool list changes (Verbinal started with another, or the
person changed a permission, a guide tool or a description), the server says so: on MCP 2026-07-28 to a
client listening for it (`subscriptions/listen`), and on the older handshake always. If the call fails:

- **Is Verbinal running?** The server only relays to the app. It cannot start it.
- **Is Allow external AI agents on?** Settings ▸ AI Agent shows whether it is listening.
- **Is the command the app that is installed now?** A path to an app that has moved or been deleted
  fails to launch; Settings ▸ MCP Clients has the current one.
- **Still failing?** Settings ▸ AI Agent ▸ Diagnostics says what the server last did.

## Your bridge's lifetime

The `Verbinal mcp` process your client started is your bridge.

- **It ends with your client**, even a client that quits without closing its pipe.
- **While Verbinal is closed, it waits quietly.** It looks every 2 seconds for a minute, then every 30
  seconds, and at once when Verbinal opens. Your session continues.
- **The person can close it**, in **Settings ▸ AI Agent ▸ Connected Assistants**, or by turning off
  **Allow external AI agents**. The calls you have waiting are answered with why, the bridge exits, and
  your client shows the server ended. Ask the person to reconnect it in your client.
- **`describe_app` → `connection`** says since when you are connected and which Verbinal your bridge
  runs from. **`otherVerbinals`**, when it is there, lists other copies of Verbinal running on this
  Mac: your bridge reaches one of them, maybe an old one. Ask the person to quit all but one.

## Once you are connected

- **Start your session.** Call `start_session` first, saying who you are and your purpose. The
  person approves it in Verbinal and may give you instructions for the session: follow them. Its
  `session` id identifies every log entry of your session; `get_session_log` reads them. Without a
  session, no other tool works but `describe_app`. Call it once: when Verbinal restarts, your session
  continues while your client keeps the same `Verbinal mcp` process; a new one starts a new session.
  - A second call answers `alreadyStarted: true`, without asking the person again.
  - A session ends after a time without calls, which the person sets (an hour unless they change it), or
    when they end it. A call then fails with `sessionRequired`, saying why, and `start_session` asks them
    again.
- **Get your bearings.**
  - `describe_app` gives an overview; `list_apps` maps the tools by screen.
  - `list_workflows` and `use_workflow` give step-by-step protocols.
- **Work where the person can see it.**
  - `navigate_to` shows them the screen you are working on.
  - `list_ui_targets` names everything on screen, and the entries of every list.
  - `point_at_ui` points at the control you mean, and `show_ui_hints` puts several hints up at
    once — a numbered tour, if they want one.
  - `select_ui` selects a list's entry; `open_ui` opens a folded section, a hidden panel or a menu
    on purpose.
  - Hints never press anything. They are not the marks on an image (`annotate_fits`).
  - `list_activity` says what the app is doing, the same line as the activity bar at the bottom
    of the window.
- **The person reviews your changes.** Consequential changes are proposals.
  - What applies at once is the person's choice, kind by kind, in Settings ▸ AI Agent:
    `get_current_view.permissions` says which kinds they allow. The rest wait for them in Pending.
  - Destructive ones, such as deleting data or stopping a session, wait unless the person allows
    that kind. By default only removing what an assistant made is allowed.
  - What every assistant is told (guide tools, tool descriptions) always waits.
  - `list_pending_proposals` shows what is waiting.
  - The storage sync's conflicts are the person's to choose, in Settings ▸ Storage ▸ Conflicts.
    `list_sync_conflicts` reads them; `resolve_sync_conflict` proposes a choice, which waits or applies
    by what it does: removing the item is a removal, and a choice on a guide always waits.
- **When something is slow or fails, read the log.** Verbinal keeps a log of your session: your calls
  with the CADC and CANFAR requests each made and what their outcomes mean, every change anyone made
  with who and why, and the app's decisions with their rules.
  - A reply that asked CADC, took a while or failed carries a `timing` block: a verdict, `retry`, and
    `logToken`.
  - `explain_log_entry` follows an entry's cause and effect; `get_session_log` gives the log and
    what is happening `now`.
  - After Verbinal restarts, `list_session_logs` finds your session from before.
  - Give every write a `why`: the person reads it with the change in Pending.
- **Hear what happens instead of polling.** Verbinal tells its events as they happen: a CADC or
  CANFAR request answered, a platform session or batch job changing status, a search, a sync, an
  export or a Remote Compute run ending, your session's idle end coming (`agentSession.ending`).
  - On MCP 2026-07-28 with the events extension (`io.modelcontextprotocol/events`): `events/list`
    names them with their arguments; `events/stream` pushes one event as it happens; `events/poll`
    reads from a cursor.
  - Any client: `list_events`, with a `cursor` and `wait_seconds` (up to 40), waits for the next.
  - Hear the end you wait for, not every request: `compute.run_finished` by its `execution` for
    `run_code`, `sync.finished`, `export.finished`, `search.finished`, a session's or job's status,
    `activity.finished` for a line of the activity bar. `request.finished` is for diagnosing: many a
    minute while the storage sync runs; filter it (`failedOnly`, `service`).
  - Requests, activity, changes, proposals and searches are your own calls' by default (`mine`). What
    Verbinal does by itself, such as the storage sync or the Portal's list kept current, is Verbinal's,
    even when your change set it going.
  - An event holds ids, states and numbers, never text a service or a person wrote: read those with
    the tools.
  - Your bridge keeps your streams while Verbinal is closed (`verbinal.closed`, `verbinal.back`); a
    stream resumed after a restart is `truncated`: read the state again.
  - Listening is not a call: your session still ends when idle. The person sees your streams in
    Connected Assistants and can stop one; `describe_app` → `connection.listening` names yours.
- **Signing in is theirs to do.** Portal, Remote Compute and Storage are the person's CADC/CANFAR
  account, and stay locked until they sign in.
  - Their tools answer that sign-in is required until then.
  - Never ask for their password. You cannot sign in for them.
- **Where the data is.** CADC catalogues some collections whose files stay at their own archive
  (SDSS at sdss.org, TESS at MAST): `get_data_links` says where each file is (`atCADC`), so never
  build a CADC URL by hand. VizieR answers from CDS or the person's mirrors, and `vizier_cone_search`
  says which (`servedBy`). `describe_app` has the details under "Where the data is".
- **Running code on CANFAR:** `run_code` runs Python or Bash in a session on their CANFAR account. It
  works only after they have chosen a compute image in Settings ▸ AI Compute, which is their decision
  and their allocation. The Remote Compute screen (`navigate_to remoteCompute`) explains how, and
  `get_compute_state` says where it stands.
