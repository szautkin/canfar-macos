# Working with an AI assistant

An AI assistant, such as Claude, can work in Verbinal with you: search the archive, download and open
observations, read your sessions and storage, run code on CANFAR, and show you around the window.
It does this through the **Model Context Protocol (MCP)**, which Verbinal speaks. You decide whether
an assistant may connect, what it may do without asking, and you can read everything it did.

## What stays private

- **Off until you turn it on.** No assistant can reach Verbinal until you turn on
  **Allow external AI agents** in **Settings ▸ AI Agent**.
- **Nothing on the network.** Turning it on starts an MCP server that only programs on this Mac, run
  by you, can reach. No port is opened and nothing is exposed to the network.
- **Your password is never shared.** Signing in stays yours; an assistant cannot sign in, sign out,
  or read your password.
- **Your assistant is its own program.** What it sends to its own service (for Claude, Anthropic) is
  between you and that service. Verbinal only answers what the assistant asks.

## Connecting an assistant

![The setup: Allow AI agents, Pick your client, Configure, Verify](../images/en/12-ai-assistant/setup-wizard.png)

Click the **AI Assistant** tile on Home, or choose **Help ▸ Connect an AI Agent…**. The setup,
**Connect your AI agent**, has four steps:

1. **Allow AI agents**: turn on **Allow external AI agents**.
2. **Pick your client**: **Claude Desktop**, **Claude Code** or **Another assistant**. For another
   client, see [Other clients](#other-clients).
3. **Configure**: as below, for the client you picked.
4. **Verify**: **Run self-test** checks that Verbinal's server answers. The final proof is in your
   client: quit it completely, open it again, and check that Verbinal's tools are listed.

### Claude Desktop

**Configure Claude Desktop** asks once for access to Claude's settings folder, then adds the
`verbinal-canfar` entry to its configuration, pointing at this copy of Verbinal. It changes only that
entry and keeps a backup (`.bak`) first. Restart Claude Desktop afterwards. **Copy Snippet**,
**Reveal Config** and **Open Claude** are there if you prefer to edit the file yourself.

### Claude Code

Claude Code keeps its servers in a file that also holds its sign-in, so Verbinal does not edit it.
**Copy** the command the setup shows and run it in Terminal. It looks like this:

```sh
claude mcp add --transport stdio --scope user verbinal-canfar -- '/Applications/Verbinal.app/Contents/MacOS/Verbinal' 'mcp'
```

Or paste the JSON snippet (**Copy JSON Snippet**) into the top-level `mcpServers` of `~/.claude.json`.
Restart Claude Code afterwards.

### Other clients

Any assistant that can start a local MCP server works the same way: name `verbinal-canfar`, command
`/Applications/Verbinal.app/Contents/MacOS/Verbinal`, argument `mcp`. There is no port, URL or key.

**Settings ▸ MCP Clients ▸ Other Assistants**, and **Another assistant** in the setup, show the settings
for Codex, Cursor, Gemini CLI, Windsurf and VS Code with this Mac's own path: each with its file and
**Copy**. Add it beside the servers already there, then restart or reload the client.

Or let the assistant set itself up: **Copy Prompt** copies **A prompt for your assistant**, which you
paste into its chat. It says what to add and where to read each client's settings
([AGENTS.md](https://github.com/szautkin/canfar-macos/blob/main/AGENTS.md)), then asks you to start a session.

### Checking the connection

Verbinal must be running, with **Allow external AI agents** on. While Verbinal is closed, the
assistant still connects, and each of its tools answers that Verbinal is not running; once you open
Verbinal, it finds it by itself, within a second or two. Until then its bridge looks for Verbinal
every 2 seconds for a minute, then every 30 seconds.

If an assistant cannot connect, **Settings ▸ MCP Clients ▸ Diagnostics** checks each link: the
server, its listener, the shared container, the socket, the tools and Claude Desktop's
configuration, with a button to fix what it can. See also [Troubleshooting](16-troubleshooting.md).

## Allowing a session

Every time an assistant connects, it must start a session, and Verbinal asks you first, in a window:
**An assistant wants to start a session**.

- **Client**, **Connection** and **Asked**: which program asks, over MCP, and when.
- **How the assistant presents itself**: who it says it is, its model, and its purpose, in its own
  words. Verbinal cannot check them.
- **Instructions for this session**: what the assistant must follow for the whole session, up to 250
  words. The box starts with your **Session Instructions**; change them for this session only, or
  **Reset** them.
- **Allow** starts the session; **Deny** refuses it. The window waits as long as the assistant waits.

Until you allow it, the assistant can only ask Verbinal to describe itself. You allow an assistant
once: when Verbinal restarts, its session continues, with the same log, and you are not asked again. A
session ends:

- after a time without a call: **Settings ▸ AI Agent ▸ Sessions ▸ End an idle session after**, **1 hour**
  unless you choose another, from **15 minutes** to **1 day**;
- when you end it: **End Session**, in the session logs;
- when you turn off **Allow external AI agents**.

The assistant is told why, and when it comes back, the window asks you again. When the assistant's own
app restarts, it is a new session, and you are asked again.

Your default instructions are in **Settings ▸ AI Agent ▸ Session Instructions**. Out of the box they
read: *"Use only Verbinal and its tools for this work: no other apps, and no network connections
outside Verbinal, with two exceptions. You may follow a link that CADC's DataLink gives for a data
file, even when it leads to another archive, and retrieve the file. You may use the recommended
mirrors of VizieR and Sesame. Ask before anything destructive."* CADC catalogues some collections
whose files stay at their own archive, such as SDSS's at sdss.org, and DataLink's link leads there.
The assistant is told to follow them, and the
session log keeps them, but Verbinal cannot stop an assistant from using its other tools or
connections outside Verbinal.

## Connected assistants

**Settings ▸ AI Agent ▸ Connected Assistants** lists each assistant connected now. While any is
connected, the activity bar at the bottom of the window shows how many; a click lists them there too.
Each shows:

- the assistant as it presents itself when it asks for a session, or until then its app's name;
- its session: not started yet, asking you, allowed, or ended and why;
- its bridge, the small `Verbinal mcp` process its app started: the app that started it, and the
  Verbinal it runs from;
- how many calls it has made, and when the last was;
- what it listens to: each event it hears as it happens, and since when (see
  [What your assistant hears](#what-your-assistant-hears)). **Stop** ends one: the assistant no longer
  hears that event, and is told you stopped it.

**Close** ends the assistant's session and its bridge: its app shows the Verbinal server ended, and
its tools are gone until you reconnect it there. **Close All** closes every one. If an assistant's app
starts its bridge again, quit that app, or remove Verbinal from its settings.

A row is marked when:

- its bridge runs from another Verbinal. Quit and reopen the assistant's app to use this one.
- its bridge is from a Verbinal older than 1.4.2, which cannot be closed from here. **Close** ends its
  session; to end the bridge, quit the assistant's app, which the mark names. Once the session has
  ended, the row has no **Close**.
- its session has ended, but its bridge is still connected: **Close** ends it.

A bridge ends with the app that started it, even one that quits without saying so. While Verbinal is
closed it waits quietly, and when you open Verbinal it connects again, with the session it had.

With no assistant connected, the section shows **A prompt for your assistant** (see
[Other clients](#other-clients)).

## What an assistant may do without asking

![What an assistant may do without asking](../images/en/12-ai-assistant/settings-agent-permissions.png)

Every change an assistant can make is of one kind. In **Settings ▸ AI Agent**, under
**What an assistant may do without asking**, you set each kind to **Allowed** (the change applies at
once, with its reason in the session log) or **Ask me** (it waits in Pending until you apply it).

| Kind | What it covers | Out of the box |
|---|---|---|
| **Notes and saved things on this Mac** | Notes, ratings, saved queries, workflows, bookmarks, Research records | Allowed |
| **Files saved on this Mac** | Downloads, cutouts, figures and exports, as new files, never over one | Allowed |
| **Add to your CANFAR storage** | New files and folders in your VOSpace | Allowed |
| **Use your CANFAR allocation: sessions and compute** | Launching and renewing sessions; Remote Compute and the code it runs | Allowed |
| **Use your CANFAR allocation: batch jobs and image probes** | Batch jobs, and the probe jobs that find what an image has installed | Allowed |
| **Sharing: who may read or write your files** | Who may read or write your VOSpace files and folders | Ask me |
| **What every assistant is told** | Guide tools and tool descriptions every later assistant reads | **Always asks** |

Under **What removes, replaces or stops**:

| Kind | What it covers | Out of the box |
|---|---|---|
| **Remove what an assistant made** | Anything an assistant made, as the session log records it, never yours | Allowed |
| **Remove notes and saved things on this Mac** | Saved queries, recent searches, workflows, bookmarks, image list entries, probe errors | Ask me |
| **Remove files on this Mac** | Downloaded files and their Research records | Ask me |
| **Remove or replace in your CANFAR storage** | Deleting from your VOSpace, or uploading over a file there | Ask me |
| **Stop running work on CANFAR** | Deleting a running session, or stopping Remote Compute: unsaved work in it is lost | Ask me |
| **Clear or delete everything at once** | Clearing a whole list, archive or storage area, or many sessions in one go | Ask me |

What an assistant made is told apart by the session log; what you made never is. **Restore Defaults**
puts every kind back as above. Changes to **What every assistant is told** always wait for you.

**GPUs.** An assistant asks for GPUs as the launch form's **Advanced** and **Headless** tabs do: none, or
one of the counts CANFAR offers, for a session or a batch job. It reads how many are free in the
platform load first. A launch that uses GPUs is a launch like any other, under **Use your CANFAR
allocation**.

## Pending: changes waiting for you

![A change waiting in Pending, with its reason](../images/en/12-ai-assistant/pending.png)

When a change waits, the robot button in the toolbar shows a red count. Click it to open
**Agent Proposals**:

- **Pending** lists what waits. Each change says what it is, why it waits (**it always asks**,
  **you ask to approve this kind**, or **proposed before you allowed it**), the assistant's reason
  (**Why:**), which client proposed it, and when it expires: three hours after it was proposed.
- **Apply** runs the change; **Reject** discards it.
- **History** lists what happened: **Applied by you**, **Auto-applied**, **Applied in the background**,
  what was rejected, and what the assistant opened, closed or showed.

## Watching an assistant work

In **Settings ▸ AI Agent ▸ Autonomy**:

- **Follow agent activity** (on): when an assistant's change applies, the window goes where you can
  see it: a saved query to Search, notes and downloads to Research, VOSpace changes to Storage,
  sessions to Portal.
- **Show activity snackbar** (on): a banner at the top of the window, **AI agent is working…**, while
  an assistant uses its tools. Its × hides it.
- **Play a sound when an agent starts and stops** (off): for when you are looking elsewhere.

An assistant gets an answer within 45 seconds. Longer work, such as a big download or a job, carries
on in the activity bar at the bottom of the window, started by **Your assistant**. An assistant reads
the bar too, with how far each task has got, and can pause work that can wait, such as the storage
sync, and resume it: the bar then says **Paused by your assistant**. What you paused stays paused until
you resume it, or ask your assistant to. An assistant reads the sync's conflicts too, and can propose a
choice on one: it waits in Pending like any change, by what it does — removing the item is a removal,
and a choice on a guide for assistants always waits.

What an assistant made carries a small badge, **Created by AI agent**, with the client's name: in
Research, Workflows, saved queries, recent searches, FITS bookmarks and recent launches.

## What your assistant hears

Instead of asking again and again whether something is done, an assistant can listen: Verbinal tells
it what happens as it happens. A request to the CADC or CANFAR answered, a Portal session or a batch
job changing status, a download, a search, a sync or an export finished, a Remote Compute run's end,
a sync conflict waiting for you, the screen you are on. It can act on one while you are away.

- **No one's words.** What an assistant hears are ids, states, numbers and Verbinal's own words: never
  a name or a text that a service or another person wrote. It reads those with its tools, as it would
  anyway.
- **What it would see anyway.** By default it hears the requests, tasks and changes its own calls
  caused; and, as its tools can read them, the platform, Remote Compute and the sync.
- **Its own work, not Verbinal's.** What Verbinal does by itself, such as the storage sync or keeping
  the Portal's list current, is Verbinal's, even when an assistant's change set it going: the assistant
  hears it only if it asks for everyone's. When its change wakes the sync, its session log says so.
- **Listening is not working.** An assistant that only listens still has its session end after the
  idle time you set. Five minutes before, it is told, so it can make a call if it should go on.
- **Yours to stop.** **Connected Assistants** shows what each assistant listens to; **Stop** ends one.
- **Across a restart.** When Verbinal quits, the assistant's bridge keeps what it listens to and tells
  it Verbinal has closed; when Verbinal is back, it is told that too, and listens on. What happened
  while Verbinal was closed it reads again with its tools.

An assistant whose app does not support listening reads the same events with one tool that waits for
the next.

## Hints: what your assistant shows you

![Two numbered hints, with the rest of the window dimmed](../images/en/12-ai-assistant/hints.png)

To show you something, an assistant puts **hints** on the window: a ring round a control, a bubble
with its words beside it, numbers for a tour, and the rest of the window dimmed.

- Hints never press anything. An assistant can also select an entry of a list, or open a folded
  section, a panel, a menu or a sheet, as your click would; what to choose inside stays yours, and a
  file panel waits for you.
- The × on a hint closes it; **Esc** closes them all. With many hints, a **Hints** list holds their
  words, with **Close all hints**.
- They go away by themselves: a bubble after 8 seconds and a ring after 15, unless the assistant keeps
  them up longer (up to two minutes, or until you close them), and when you change screen.

Hints are not the marks on an image: marks are data, kept with the file (see
[FITS Viewer](04-fits-viewer.md#marks)).

## The session log

![Session Logs](../images/en/12-ai-assistant/session-logs.png)

Verbinal keeps a log of each assistant's session: each change, who made it and why, the app's
decisions, every request to CADC and CANFAR, and failures with what they mean. It keeps what happened,
not your data: no passwords, file contents, queries or paths.

Open it from **Settings ▸ AI Agent ▸ Session Logs ▸ Show Session Logs…**:

- The list on the left has one entry per session: the client, **Open** while it is connected,
  **Allowed** while you allow it, when it started, and how many changes and failures it had.
- **End Session** ends the selected session at once, if you allowed it: its assistant's next call is
  refused until you allow it again.
- Select one to read it. **Show** filters it: **All**, **Changes**, **Failures**, **Decisions**,
  **Calls**. Open an entry to see its requests: which service, what the answer meant, and how long it
  took.
- **Export** saves a session as text (**Export as Text…**) or as JSON Lines (**Export as JSON Lines…**).
- **Delete…** and **Delete All Closed…** delete logs; an open session keeps its own. This cannot be
  undone. **Show in Finder** shows where they are kept.

Logs are kept 10 days, and never more than 10 MB in all; the oldest closed logs go first, never an
open one. An assistant reads its own log too, to explain what was slow or failed.

Lower in **Settings ▸ AI Agent**, **Diagnostics** says how many assistants are connected and how many
tools they have, **Recent Activity** lists the last calls (only what they were and how they ended,
never their arguments), and **Activity History** keeps a short summary of each change, with **Clear**.

## What an assistant can and cannot do

An assistant has nearly 280 tools: everything you can do on every screen in this manual. It
can see the window as you do, read what each control is, and point at it. Each chapter ends with what
an assistant can do on that screen.

Some things stay yours, on purpose:

- Signing in and out, and your password.
- **Settings**: an assistant can read your endpoints and Remote Compute settings, but not change any
  setting, the compute image or registry credentials included.
- Choosing inside a menu, a sheet or a file panel it opened; and right-click menus.
- Your housekeeping: **Clear Finished** in the activity list, and **Clear History** in Batch Jobs.
- What every later assistant is told (the [AI Guide](13-ai-guide.md)): it can propose, and it always
  waits for you.
- Running code: only on CANFAR, with the image you chose in **Settings ▸ AI Compute**
  (see [Remote Compute](10-remote-compute.md)).

## Stopping an assistant

- **Deny** a session it asks for.
- **End Session** in the session logs: its next call is refused, and it must ask you again.
- **Close** it in **Connected Assistants**: its session and its bridge end, and its app shows the
  Verbinal server ended.
- **Stop** what it listens to in **Connected Assistants**, one event at a time.
- **Reject** what waits in Pending.
- Turn off **Allow external AI agents** in **Settings ▸ AI Agent**: the server stops, every bridge
  is closed, and no assistant can reach Verbinal until you turn it on again and reconnect it in its
  app.
- Or quit the assistant's own app.
