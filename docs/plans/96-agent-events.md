# Plan 96 — Events: an assistant is told when something happens, without polling

**Date:** 2026-12-16. **Branch:** open (D10). **From:** "we need to empower agents to be able to know when
the cadc or any other services returned a respopnse without polling?..." and "all events of the verbinal
app, yes a plan please" (the person).

**Status:** every tier built, on the branch `events`: 0 and 1 in 02769189, 2 to 4 in 1b71cdf2, 5 in 9eb4968d.
Left: [QA 96](./96-qa/README.md), the person's Claude Code with events on, live; and D7's measure in it.
D1, the scope, is the person's word ("all events of the verbinal app").
**Decided (2026-12-16):** "agree with all recommendations, start tier 0" (the person): D2–D10 (a), and the
laws E1–E6 as written. Branch `events`, from `oracles` (D10). After tier 0: "keep working" (the person),
so tier 1 followed. Then "commit as you go" (the person): tiers 0–1 committed, and each tier after when
its checks pass.

## Why

An assistant learns that something finished only by asking again:

- `run_code` returns an `execution_id`; the assistant calls `run_code_output` until there is output.
- `launch_session` and `launch_headless_job` return at once; the assistant calls `get_session` or
  `get_job_status` until the session runs or the job ends.
- `run_search` starts the search; the assistant reads `get_search_results`.
- `list_events` (proposals, hints) and `list_activity` (the activity bar) are read by polling, with a token.

Each poll is a model turn and a round trip. Plan 91 measured that the hops, not the bytes, are most of an
assistant's cost. An assistant that stops polling also stops knowing: it cannot react while the person is
away.

The app already knows the moment each of these happens. `AppEventHub` (plan 23) hears every request to a
service (the request ledger), every change, every decision, the proposals, the activity bar and the
sign-in, in order, off one stream. What is missing is a way to hand those to an assistant as they happen.

## The standard: MCP Events

MCP 2026-07-28 has two pieces. Verbinal already speaks 2026-07-28 (plan 25 V).

1. **`subscriptions/listen`** (core). One long-lived request; the server confirms with
   `notifications/subscriptions/acknowledged`, then sends only the kinds the client asked for, each tagged
   with `io.modelcontextprotocol/subscriptionId`. Its kinds are fixed: tools, prompts and resources
   changed, and updates to named resources. It carries no payload and cannot resume.
2. **The Events extension** (`io.modelcontextprotocol/events`, SEP-3415; final, in beta). Built for this:
   - `events/list`: each event type's `name`, `inputSchema` (the subscription's arguments, which filter
     it), `payloadSchema`, and its delivery modes.
   - **Push** (`events/stream`): a long-lived request per subscription. The server sends
     `notifications/events/active` first (with the cursor and whether events were skipped), then
     `notifications/events/event`, and `notifications/events/heartbeat` when quiet. The client ends it
     with `notifications/cancelled`.
   - **Poll** (`events/poll`): the client's code polls, not the model, at the interval the server says.
     The model is woken only when an event arrives.
   - **Webhook**: for remote servers. Not for a local app.
   - Each event: `{eventId, name, timestamp, data, cursor}`. With its last cursor a client resumes after a
     disconnect; `truncated: true` says some were skipped.
   - Payloads are untrusted data, like tool results. The spec asks for small ones: enough to identify the
     event; the rest through tools.

**Clients.** Claude Code has it as a public beta, "MCP events" (v2.1.345 or later, started with
`CLAUDE_CODE_EXPERIMENTAL_MCP_EVENTS=1`, a claude.ai Pro, Max or Ultra sign-in, an interactive session, a
server on 2026-07-28): Claude subscribes, with the person's approval, and starts working when an event
arrives. The MCP site's client matrix lists OpenCode and Docker Agent (push) and others by webhook. A
client on the older handshake gets none of this (part W).

**Not channels.** Claude Code's channels push into a session too, but its docs say it does not register a
channel server that negotiates 2026-07-28. Events are the way for Verbinal.

**Not Tasks.** The spec suggests its Tasks extension for an operation the client started itself. No
client in the matrix supports Tasks, and Claude Code documents only Events. Events cover both here; Tasks
can be added later without changing them.

## A gap that matters today

Claude Code's newer MCP runtime connects to stdio servers on 2026-07-28 when they offer it, as Verbinal
does, and holds a `subscriptions/listen` stream open for `list_changed`. Verbinal answers "method not
found"; Claude Code tries three times and stops. So Claude Code never hears that Verbinal's tool list
changed: after the app restarts, when the person changes a permission (each tool's description says
whether it applies at once), or when a guide tool or a description is approved. The bridge's
`tools/list_changed` goes only to a client that did `initialize` (`ResilientBridge.attach`). And
nothing announces a change in a running app at all, on either handshake. Tier 0 fixes this first: the
Events extension needs the same stream for its own list.

## The events: everything the app does

One catalogue. Names are dotted, as the spec's examples. **Data** is the payload (D6: no text a service or
another person wrote). **Arguments** filter a subscription. "Mine" means caused by the subscribing
session's own calls.

| Family | Event | When | Data | Arguments | Source |
| --- | --- | --- | --- | --- | --- |
| Services | `request.finished` | A request to any service got its answer, or failed | request id, service id, outcome, HTTP status, seconds, who started it, the call that caused it (`logToken`) | `service`, `startedBy`, `mine` (default true), `failedOnly` | `RequestLedger.Event.finished` |
| | `service.failing` / `service.recovered` | A service starts failing, or answers again | service id, last failure's code | `service` | `RequestLedger.Event` |
| Activity | `activity.started`, `activity.paused`, `activity.resumed`, `activity.finished` | A line of the activity bar begins, pauses, resumes, ends (succeeded, failed, cancelled, refused) | task id, kind, progress, done/total, the call that caused it | `kind`, `mine` | `TrackedTask` (discovery, launch, session, compute, storage, download, research, answer, analysis) |
| Platform | `session.status_changed` | A CANFAR session changes status (Pending → Running, Failed, Terminated…) | session id, type, from, to | `session`, `type`, `settledOnly` | `SessionListModel` (`StatusTransitions`) |
| | `job.status_changed`, `jobs.ended` | A headless job changes status; a batch of jobs has all ended | job id, from, to; counts | `job` | `HeadlessMonitorModel`, the notifications |
| Remote Compute | `compute.state_changed` | The compute session changes state (not set up, stopped, starting, not ready, running, stopping, failed) | from, to | — | `ComputeState` |
| | `compute.run_finished` | A `run_code` run ends | execution id, exit code, ok | `execution` | Remote Compute's runs |
| Search | `search.finished` | A search (form or ADQL) ends | search id, tab, rows, outcome | `mine` | the Search model |
| Storage | `sync.finished`, `sync.conflict` | A sync round ends; a conflict starts waiting for the person | counts; collection and item ids | `collection` | StorageSync |
| Changes | `change.made` | Anyone made a change: the person in the app, an assistant, the app | change id, kind, verb, outcome, who | `kind`, `startedBy`, `mine` | `ChangeLog` |
| Decisions | `decision.made` | The app decided by a rule: applied at once, held for the person, retried, stopped waiting, sign-in kept or lost, a service moved | rule, subject id | `rule` | `DecisionLog` |
| Proposals | `proposal.arrived`, `.applied`, `.rejected`, `.withdrawn`, `.failed`, `.expired` | As `list_events` has them now | proposal id, kind, who applied it | `kind`, `mine` | `EventLog` |
| The screen | `hints.dismissed` | A hint set the assistant showed has gone, and how | hint set, how | `mine` | `EventLog` |
| | `screen.changed`, `viewer.opened`, `viewer.closed` | The person goes to another screen; a viewer tab opens or closes (D5) | mode; viewer, tab id | — | `AppState` |
| Account | `signin.changed` | Signed in, signed out, expired, renewed, offline | state | — | `AuthLifecycleController.Event`, decisions |
| Settings | `settings.changed` | The person changes what assistants may do, or the compute image | section | — | Settings ▸ AI Agent, AI Compute |
| Connection | `network.changed` | The Mac goes offline or back | connectivity, interface | — | `NetworkPathMonitor` |
| | `verbinal.closed`, `verbinal.back` | Verbinal quits; it is running again | — | — | the bridge (the app cannot say it has quit) |
| The session | `agentSession.ending` | This assistant's session is about to end for want of calls | seconds left | — | the session's idle timer |
| Exports | `export.finished` | A research bundle is written | bundle id | — | Export |

**What the person is told, an assistant can be told.** Every macOS notification the app sends has an event:
session ready or failed, job completed or failed, jobs ended, export completed. A guardrail test holds it
(part G), as the parity matrix holds the tools.

**Every service.** The request ledger names CADC's services by path (sign-in, registry, archive search,
user tables, target resolver, archive details, DataLink, files), CANFAR's (storage, sessions), and any
other host by its name: VizieR, Sesame, MAST and the rest. `request.finished` covers them all.

**The app's own polling stays; the assistant's goes.** Session and job statuses come from the app's
polling of the platform, at `PollCadence`'s pace. The difference is that one poll in the app now serves
every assistant, and no model turn is spent on it.

## How it works

### The app

- **One event stream** (`AgentEventStream`, beside `EventLog` in VerbinalKit, which it generalizes):
  `{token, name, timestamp, data, cause}`, a ring buffer (`EventLog` keeps 500 today; D7). A cursor is
  `<launch>.<token>`: a cursor from another launch is answered with `truncated: true` and a fresh one.
  `list_events` reads the same stream.
- **Fed from `AppEventHub`**, which already hears requests, tasks, changes, decisions, proposals and the
  sign-in, in order. The other sources (platform, compute, search, sync, the screen, settings, network)
  report to the hub, which knows none of them, through the observers each offers, as the hub's own sources
  do (plan 23's orthogonality).
- **The MCP side** (`MCPBridgeService`):
  - `server/discover` advertises `extensions: {"io.modelcontextprotocol/events": {}}`, and
    `tools.listChanged: true` once tier 0 is done.
  - `subscriptions/listen` (`toolsListChanged`) and `events/list`, `events/poll`, `events/stream`.
  - A stream runs in a task of its own, never inline (`routeFrame` handles everything but `tools/call`
    inline today, so an open stream would hold up every later request), and outside the cap of 8 calls,
    as the spec requires.
  - `notifications/cancelled` ends a stream as it ends a call (`cancel` knows only calls now).
- **Who may listen.** A subscription needs an approved session (`start_session`), like every tool, and
  sees what that session may see (D3, D4). When the session ends, its streams end with
  `notifications/events/terminated`.

### The bridge

The `Verbinal mcp` process outlives the app, so it keeps the subscriptions across a restart:

- It records each `subscriptions/listen` and `events/stream`, and the last cursor each delivered.
- When the app closes, it does not fail them, as `answerPending` fails every waiting call today. It sends
  `verbinal.closed` to those who asked, and heartbeats on its own.
- When the app is back, it sends each subscription again with its cursor, passes on the new `active`
  (with `truncated` when the app cannot replay), sends `verbinal.back`, and `tools/list_changed` to each
  listener.
- While the app is closed it answers `events/list` from the last list it saw, as it answers `tools/list`.

### Clients on the older handshake (part W)

They get no subscriptions. For them, and for any client:

- `list_events` reads the whole catalogue, not only proposals and hints, with the same filters.
- It takes `wait_seconds` (up to 40, under Verbinal's own 45 s answer to every call, and clients' call
  timeouts): it answers as soon as an event matches, or empty when the time is up. One call waits
  instead of many polling.
- `tools/list_changed` is sent on every change of the tool list, not only after a restart.

## The oracle (plan 95's method)

O6, the events. Laws for the person to approve (D9):

- **E1 First things first.** A subscription's first message is its confirmation; every later one carries
  its id; nothing is sent after it ends.
- **E2 Only what was asked.** A subscriber gets exactly the events that match its name and arguments: none
  missing, none extra.
- **E3 Nothing lost, nothing twice.** Resumed with its cursor, across the bridge's reconnection to a
  restarted app, a subscription gets every matching event once and in order, or is told
  `truncated: true`.
- **E4 What the person is told, an assistant can be told.** Every notification the app sends has an event.
- **E5 No outside words.** A payload holds ids, states, numbers and the app's own words, never text a
  service or another person wrote.
- **E6 Only for the session.** Events reach only subscriptions of an approved session, and stop when it
  ends.

The model is a list of the events that happened and the subscriptions that were open. The world drives
the real hub and MCP service, with the app's sources faked at their observers, and the bridge with an app
that quits and comes back. Calibrations, cases failing first, and the gap check, as in plan 95.

## Tiers

- **Tier 0: hearing that the tools changed.** `subscriptions/listen` with `toolsListChanged`, in the app
  and the bridge; the change announced when permissions, guide tools or descriptions change, on both
  handshakes. E1 for listen. Fixes the Claude Code gap above.
  - **Built (2026-12-16), committed in 02769189.** The oracle O6 first (`EventsOracleTests`: a client, the real
    `ResilientBridge` and the app's `MCPBridgeService`, a tool list made from a permission, a description
    and guide tools, Verbinal quitting and starting), failing on the code before: no confirmation to a
    listen (E1, "refused"); a permission changed while connected, not told (E2). Then:
    - `MCPCore/ListSubscriptions`: `subscriptions/listen` for the one kind Verbinal sends,
      `toolsListChanged`: the confirmation first, every notice with the subscription's id, nothing after
      a cancel, the `complete` answer when the person closes the connection. `ToolsFingerprint` tells two
      lists apart, the same whichever way their JSON came.
    - The bridge holds its client's subscriptions across restarts, and the fingerprint of the last list
      its client got or was told of. Its introduction carries that fingerprint (and `subscriptions:
      true`); the app answers with a notice when its list is another. The bridge no longer tells every
      client the list changed at every reconnection: E2 forbids the extra notice when the list is the
      same.
    - The app (`ToolListNotices`, one per connection): the list's computations one after another; each
      change told to a relay with the fingerprint, to a direct client on its subscriptions, or plainly
      on the older handshake. `server/discover` says `listChanged: true`, the bridge's too.
    - The app watches what the list is made from (`ToolInputsWatch`: the permissions and the AI Guide's
      descriptions and guide tools), and each connection looks whether its list changed.
    - The four `ResilientBridgeTests` that waited for the old notice after every reconnection were
      wrong under E2: they wait for the bridge to relay instead, and the first checks the app's notice
      reaches an older client plainly.
    - Checked: the oracle at 1,000 histories a law; three faults put in by hand, each caught by the case
      written for it; the gap check (`scripts/oracle-gaps o6`), 53 of 53 killed after its first run's
      9 survivors led to a rules test, a test of the computations' order, whole numbers fingerprinted
      exactly (`Int64(exactly:)`, not a bound), and the version refusal left to plan 25's tests; the
      real 280 tools' list keeps its fingerprint across the wire on both handshakes
      (`StartupRegistrationTests`); the kit (750 tests), the app (2,948, 0 failures; 93 on-screen
      tests skipped, the screen locked), the iOS build.
- **Tier 1: the stream.** `AgentEventStream`, cursors, the catalogue's types and schemas; fed from what the
  hub hears today: services, activity, changes, decisions, proposals, hints, sign-in. `list_events` reads
  it, with `wait_seconds`. E2, E5.
  - **Built (2026-12-16), committed in 02769189.** After tier 0, "keep working" (the person).
    - Kit, `Agents/Events/`: `AgentEventStream` keeps the newest 5,000 events (at least one) of this
      launch; a cursor is `<launch>.<token>`; a read gives the events after it that match, at most so
      many, the cursor after the last event it looked at, `hasMore`, and `truncated` when the cursor is
      another launch's, older than what is kept, ahead of the stream or not a cursor at all. A read can
      wait for its first match: woken by the event, or answered empty when its time is up or it is
      cancelled. `EventCatalogue`: each type's arguments and data fields, given as JSON Schemas (the
      extension's `inputSchema` and `payloadSchema`); names and families (`request.*`); an argument
      is refused only when no named event takes it or its value, and an event that cannot hold the
      value matches none.
    - App: `AppEventCatalogue`, 17 events (`request.finished`, `service.failing|recovered`,
      `activity.started|paused|resumed|finished`, `change.made`, `decision.made`, `proposal.*` (six),
      `hints.dismissed`, `signin.changed`); `mine` is on by default for requests, activity, changes and
      proposals (D3). `AgentEventFeed` turns what the session log's hub hears into events, in its
      order: each task's last state tells a start, a pause, a resume and an end apart; a sign-in renewed,
      lost or kept offline is told by its decision. Data are ids (the session log's `request`, `call`,
      `task`, `proposal`), states and numbers (D6). Each proposal event carries its session
      (`AgentEventEntry.session`, from `ProposalStore`). The tool context carries the stream in place of
      the event log.
    - `list_events`: `events`, `arguments`, `cursor` (none: the oldest kept; `now`), `max_events`,
      `wait_seconds` and `describe: true` (every event, its arguments and data). The wait is at most
      40 s, not 50: Verbinal answers every call within 45 s (`answerWait`) and puts a longer one on the
      activity bar. Its class stays `proposalLifecycle`: a `read` asked again with the same arguments
      is answered from the call still running, and this answer depends on the session asking.
    - The oracle first: O6's tier 1 in the kit (`EventsStreamOracleTests`: the real stream, kept
      small so events fall out, and the catalogue's choosing and filtering, against a model of the
      extension's cursor rules) and in the app (`AppEventsOracleTests`: the real hub and its sources —
      the request ledger, a task registry, the change and decision logs, a proposal store, the sign-in —
      driven under two sessions' causes, every free text planted as CANARY, read through the real
      `list_events` by both sessions and a reader with none). The old `list_events` could not be read
      this way at all, so faults were put in by hand instead, each caught by the case written for it:
      a waiter never woken, a gap untold (twice), `hasMore` never said, a cursor stopping at the last
      match, a value refused when one named event takes it, the assistant's requests told as nobody's,
      a proposal's arrival without its session, a pause untold, a task's stage leaked into the data.
    - The gap check, two entries. `o6s` (the kit, all 90 mutants): 82 killed at first; the survivors led
      to `now` and cursors ahead of the stream or joined wrongly in the world, an argument taking any
      text, a waiting read given 1 s to be answered (four mutants had hung it, not failed it), tests of a
      cancelled wait and of the bounds, trimming one event at a time, and the launch's name by
      `String(format:)`; all killed after, but two left to `except`, equivalent: a wait of no seconds,
      and a deadline cancelled. `o6e` (the app, all 55): 12 did not compile; the survivors led to causes
      that link a proposal and a task, an assistant's change in a task of its own, a service failing by
      timeouts, a task counted, every field an event may leave out checked exactly, and each event's time
      within its step (steps 3 ms apart); 42 of 42 killed after, one left to `except`: the feed
      forgetting a finished task, memory only. Simpler for it: one linking rule for every event, and
      `request.finished` now names the proposal being applied.
    - Checked: both oracles at 1,000 histories a law; the kit (755 tests, 0 failures, the one old skip,
      no warnings); the app (2,954 tests, 0 failures; the 93 on-screen tests ran on an unlocked screen
      earlier in this tier, and were skipped, the screen locked, in the last run; one old skip); the iOS
      build. Two app tests failed along the way and were the code's fault: `describe_app` named
      `wait_seconds` in backticks, read as a tool, and went over its 600 lines; both fixed in its text.
    - Open: D7's measure of a busy day's events (5,000 kept for now) goes to the QA handout of tier 5.
- **Tier 2: Events over MCP.** `events/list`, `events/poll`, `events/stream`, heartbeats, termination,
  sessions. E1, E2, E6.
  - **Built (2026-12-16), committed in 1b71cdf2.**
    - MCPCore `EventsWire`: the extension's methods, notices and frames (`active`, `event`, `heartbeat`,
      `terminated`, the stream's `complete` answer), its errors (NotFound −32023, Forbidden −32024), and
      a subscription read from its params (`name`, `arguments`, `cursor`, `maxAgeMs`, `maxEvents`,
      `heartbeatMs`), each refused in words when wrong. `ServerCapabilities` carries `extensions`.
    - Kit `EventSubscriptions`, one per connection: `events/list` (every event, its delivery `push` and
      `poll`, its schemas; one page); `events/poll` (null: from now, as the extension says, where
      `list_events` reads from the oldest kept; at most `maxEvents`, 50 unless asked, 200 at most;
      `nextPollMs` 2,000); `events/stream`, a task of its own outside the cap of 8 calls: `active`
      first, with where it starts and whether that is a gap; the events, each with its cursor; a
      heartbeat when nothing came for its interval (30 s unless asked, 5 to 120 s granted); a fresh
      `active` with `truncated` when a gap comes mid-stream; a cancel ends it, unanswered. The event
      named is one type's, exactly: a family or an unknown name is NotFound. `maxAgeMs` skips the events
      older than it, and says so.
    - Sessions (E6): a poll or a stream needs a session the person allows; the gate is asked whether it
      is allowed (`AgentSessionGate.isAllowed`), never used: listening does not keep a session from
      ending. A session's end (`SessionApprovals.onEnded` → `AgentsService.sessionEnded` → the roster →
      `MCPBridgeService.sessionEnded`) ends its streams, `terminated` with Forbidden and the words a
      refused call gets, then answered; one that ended unsaid (idle, found late) is found at the stream's
      next read, before anything is sent. The person closing a connection ends them with the reason.
    - `server/discover` offers `io.modelcontextprotocol/events` (`{}`: no list-change notices, the
      catalogue is fixed for a launch) when the connection has the stream and the catalogue; without,
      `events/*` is "method not found", as the extension says.
    - Tier 1's stream, mended on the way, the oracle first: a reader waiting while more events than the
      stream keeps came that it did not ask for was told `truncated`, though nothing it asked for was
      lost. A waiter is now woken with the position up to which nothing it asks for came. The kit oracle
      got the flood that shows it (`flood` in a waiting read, the model's `owedAfterWait`: a gap only
      when an event that matches was dropped), failing first.
    - The oracle: `EventsWireOracleTests` (E1, E2, E6) drives a client on 2026-07-28 at the real
      `MCPBridgeService` with the real stream, small, and a catalogue, and a gate the world allows and
      ends, said or unsaid; it polls, opens, cancels, waits out heartbeats, and the person closes or the
      client hangs up. Its world is `EventsWireWorld.swift`; `testTheChecksRejectWrongAnswers` holds the
      checks to doctored transcripts. Seven faults put in by hand, each caught by the case written for
      it: no confirmation first; a cancel that does not stop; a poll from null reading the oldest; a
      stream ignoring `maxAgeMs` once open; an unsaid end never looked for; a said end not passed on
      (the stream ended only at its next heartbeat); listening counted as a call. Three of those slipped
      past the first cases, which were made sharper: events before the poll from now, an old event told
      to an open stream, and a long heartbeat for the said end, which is not waited for.
      `EventsWireTests`: discovery with and without events, `events/list`, the refusals, the frames.
      App: `AgentConnectionRosterEventsTests` (a session's end and the person's close, through the
      roster, over a socket pair) and `SessionApprovalTests` (listening is not a call; the idle end is
      found and said).
    - The gap check, `o6w` (the kit, all 76 mutants): 60 killed at first. The survivors led to a stream
      asked for under the id of one still open, now refused (it had replaced the first, which could go on
      sending under the same id); `endAll` ending each stream as a session's end does, taken out first, so
      no event can follow its `terminated`, and no order across streams claimed; a dead branch for whole
      numbers written as `.double` (JSON's whole numbers are read as `.int` however written), gone; tests
      of an early heartbeat, of a stream's task left waiting after its cancel, its end or its
      connection's close (`waitingReaders`), and of a call cancelled beside the streams. 65 of 65 killed
      after; left to `except`, equivalent: a stream no longer open sends nothing until its next read; the
      table of a closed connection's streams; a stream's cancel going on to the calls, which find none;
      and a log line. `o6s`, rerun with tier 2's tests: 22 judged, all killed, when Claude Code stopped it,
      the Mac short of memory; the rest waits for the person's word.
- **Tier 3: the bridge.** Subscriptions across a restart, `verbinal.closed` and `verbinal.back`. E3.
  - **Built (2026-12-16), committed in 1b71cdf2.**
    - The oracle first, `EventsBridgeOracleTests` (its world in `EventsBridgeWorld.swift`). A client on
      2026-07-28 talks to the real `ResilientBridge`, which reaches the app's real `MCPBridgeService`, with the
      real stream, small. Verbinal quits and starts again (another launch, its stream new), or the bridge
      loses its link while Verbinal runs on and is told events; the person ends the session, while Verbinal
      runs or is away, or closes the connection; a call is cancelled before Verbinal goes. Laws E1, E3, E6,
      nine named cases. Failing on the bridge before: a stream answered with an error when Verbinal quit
      (E1), never resumed (E3), never ended when its session had (E6).
    - MCPCore `HeldStreams`, the bridge's. Each `events/stream` passes to the app and is kept, out of the
      requests answered when the app goes; the app's frames for it tell the bridge where the client has got
      to (the last cursor the app told) and its heartbeat.
      - The bridge loses Verbinal: every stream stays. One the app had not confirmed the bridge confirms;
        the streams of `verbinal.closed` are told it; the bridge beats for each, at the cursor it told last
        (`StreamBeats`).
      - Verbinal is back: each stream is asked again from that cursor, and its new `active` passed on:
        `truncated` when Verbinal cannot replay (always after a restart, a cursor of another launch), never
        for the bridge's own events. Then `verbinal.back` to the streams of it. The tool list's notice stays
        tier 0's: the app says so when its list is another.
      - Refused when asked again (its session ended, its event gone), a stream ends as streams end:
        `terminated` with Verbinal's code and words, then its answer. The person closing the connection ends
        every stream, saying so.
      - A stream asked for while Verbinal is away the bridge confirms, and asks of Verbinal from now when it
        is back, told `truncated`: what came before is not replayed, since some of it came before the stream
        was asked for.
      - A notice for a stream the bridge no longer holds (cancelled as it was sent) is dropped.
    - `verbinal.closed` and `verbinal.back` are in the app's catalogue (`EventCatalogue.bridge`), kept
      nowhere (`EventType.kept`): Verbinal checks the session and the arguments when a stream of them opens
      or resumes (E6), and the bridge tells them. `events/list` gives them `delivery: ["push"]`; a poll of
      one, and `list_events` naming one, are refused, saying where they are told; `list_events` describes
      what it can read.
    - While Verbinal is closed the bridge offers the extension in discovery and answers `events/list` with
      the list Verbinal gave last, kept beside its tools (`mcp-tools-events.json`). A poll says Verbinal is
      not running.
    - Mended on the way, the oracle first: a call the client cancelled was answered "Verbinal closed before
      answering" when Verbinal went (the bridge kept it as waiting). A cancel now forgets it.
    - Plain tests: `BridgeStreamsTests` (the list and discovery while closed, a poll while closed, a stream
      refused when asked again, a stream asked for twice or wrongly while closed); `EventsWireTests` (the
      bridge's events pushed only; a reader of what is kept never given them); `ListEventsToolTests` (the
      bridge's refused by name; `describe` compared with the kept events now, the test changed with the
      design, since `list_events` cannot read the bridge's).
    - The bridge stays under 600 lines: the timers and a stream's own checks live in `HeldStreams.swift`.
    - The gap check, `o6b` (the kit, 107 mutants): 74 killed at first. The survivors led to:
      - code that did nothing, gone: a `contains` no one called; `appClosed` writing back a stream it had
        just read; a cancel's answer, which stopped a beat that ends by itself when its stream is gone, and
        `StreamBeats.stop` with it; discovery's `isList`, whose answer carries the list's lifetime already;
        a poll's default for an event name the check before it has refused.
      - tests, in `BridgeStreamsTests`: a stream Verbinal ended whose answer it took with it as it quit; a
        stream it had not confirmed when it quit, and one it should have refused; the beats, at each
        stream's interval, once, a stream asked for again and through Verbinal coming and going; a cancel
        passed to Verbinal, and what it sends after dropped; discovery as Verbinal answers it; each closing
        an event id of its own; a refused or answered stream's id free again.
      - left to `except`, equivalent: a timestamp's precision; the beats stopped as the bridge stops (its
        streams are answered and forgotten first) or as Verbinal is back (a beat sends nothing while it is
        there, and a stream's new timer replaces its old); a send that fails (the link's reader finds it
        closed and does the same); a timer's own ends.
      - The survivors rerun by id (`--ids`), 17: 16 killed, the last excepted. Not the whole entry again.
- **Tier 4: the other sources.** Platform sessions and jobs, Remote Compute, search, sync, the screen,
  settings, network, exports, `agentSession.ending`. E4 and the guardrail.
  - **Built (2026-12-16), committed in 1b71cdf2.**
    - One channel, `AppHappenings` (`Verbinal/Helpers/AppHappening.swift`, both targets): each source tells
      it where its change happens, without knowing who listens; the session log's hub hears it, with the
      work under way as the cause, and the feed makes events of it (`AgentEventFeed+Happenings.swift`).
      A status or a type the platform gives is told only as a word the catalogue lists, else `unknown` or
      `other` (E5). The types, in `AppEventCatalogue+Sources.swift`:
      - The Portal's list and the batch-job monitor: `session.status_changed` and `job.status_changed`,
        each move between two reads (appeared, changed, gone; the first read is no news, as for the
        notifications), with `settled`; `jobs.ended` when more end at once than are notified by name.
      - Remote Compute: `compute.state_changed` (as `get_compute_state` says it); `compute.run_finished`,
        once, as the run store records a verdict, the runner's or Verbinal's.
      - `search.finished`, the form's or ADQL's, refused ones too; `mine` by its cause.
      - The sync: `sync.finished` at a round's end, not paused; `sync.conflict` per collection when
        conflicts begin waiting, with counts, not ids: a conflict's id holds a file's name (D6). The ids
        are `list_sync_conflicts`'s.
      - `export.finished` where the bundle is written, whoever asked.
      - The screen, the viewers, Settings and the network: one `AppSurface`, read under observation; what
        moved since the last read is told (`screen.changed`, `viewer.opened` and `viewer.closed` by tab
        id, `settings.changed` by section, `network.changed`).
      - `agentSession.ending`: five minutes before an idle end, once a quiet stretch, told only to the
        session it is about (`EventType.ownOnly`). Listening is not a call; this is how a session that
        only listens learns to make one.
    - E4 made checkable: `NotificationService.sent` hears every notification, by the id it is about
      (`Notice`). A test run never shows the person a notification.
    - Oracle `AppSourcesOracleTests`: the real Portal list and job monitor read a platform list served by
      `MockURLProtocol`; E4 (each notification has its event, in its read), E2 (each move once, exactly),
      E5 (every platform word planted as CANARY). Failing first, before the sources told anything: E4 (a
      session's "ready" notification without its event), E2 (two moves, none told), E5 (its case no longer
      reached an event); passing after, 1,000 histories a law too.
    - Part G, `AgentEventsGuardrailTests`: every case of `AppHappening` and of the hub's sources is told
      or named as the log's own; every notification tells `sent` and has its event; every `TaskKind`,
      `Decision.Rule` and compute state has its word; the catalogue only grows (each type's fields kept,
      by kind and whether required).
    - Plain tests, `AppSourcesTests` and `SessionApprovalTests`: the surface's moves, a run's end once, a
      search's end, an export, conflicts by collection, status moves, the idle end coming.
    - The gap check, `o6a` (the app, 57 mutants; NotificationService and ExportService narrowed first to
      their telling lines): 41 killed at first, one that did not compile. The survivors led to:
      - tests: a run's verdict and a search's rows as the event tells them (`ok`, `exitCode`, `rows`);
        Remote Compute's state, each move from where the last went; a sync round's end, whether it
        failed; a run that changes after it ended, or while it runs, told once; the idle warning's
        edges, five minutes left exactly and none.
      - code: the idle warning's sessions in no order (each is told only to its own); the conflicts'
        collections in their names' order, with no comparison of its own to mutate.
      - the run store's span narrowed to what tier 4 added: its `save()` is the store's keeping.
      - The 11 left rerun by id: 11 killed.
- **Tier 5: the person's view and the words.** Settings ▸ AI Agent ▸ Connected Assistants shows what each
  assistant listens to, and can end it. `AGENTS.md`, `describe_app`, the manual's chapter 12 (English and
  French). A QA handout for the person's agents: Claude Code with events on, subscribing to
  `session.status_changed` and `request.finished` and reacting.
  - **Built (2026-12-16), committed in 9eb4968d.**
    - The oracle first: tier 2's `EventsWireOracleTests` has a new step, the person stops one stream, and a
      case of it. Against a stop that did nothing, E2 (an event after it) and E6 (no word of why) failed;
      they pass after.
    - The kit: `OpenStreams`, what a session listens to, told to `AgentSessionRecorder.listening` as each
      stream opens and ends (not as its connection closes: its row goes with it). Each list carries an order
      that rises across connections, so a list arriving after a later one is dropped.
      `MCPBridgeService.endStream` ends one, `terminated` with the person's words, then its answer.
    - Connected Assistants: each row lists its streams, "Listening to <event> since <time>", each with
      **Stop** (an item of the list, so its button says whose). Stop goes through `AssistantConnections`,
      `AgentsService.endStream` and the roster to the connection that serves the session. `describe_app` →
      `connection.listening` gives an assistant its own; the parity matrix has both rows, Stop the person's
      own (an assistant cancels its own stream).
    - The words: `describe_app`'s brief has an "Events" section, and its anti-feature now says to listen
      instead of asking again. The brief moved to `DescribeAppTool+Brief.swift`: the tool's file was at 600
      lines. AGENTS.md has the same, shorter. The manual's chapter 12, English and French: "What your
      assistant hears", Connected Assistants' streams, and Stop among the ways to stop an assistant.
    - Plain tests: `EventsWireTests` (the person sees each stream, stops one, the others go on);
      `AssistantConnectionsTests` (the list, a late list dropped, the stop, the row's words, `describe_app`).
    - The gap check, `o6w` on tier 5's new lines, by id: 9 of 11 killed at first. A stop that left its
      stream's task waiting is now tested (`testAStreamThatEndsStopsListening`); the streams, sorted by
      when each opened, are kept in that order instead, which leaves no comparison to mutate. 5 of 5
      killed after.
    - [QA 96](./96-qa/README.md), for the person's Claude Code with events on: E-1 to E-14 (finding,
      subscribing, hearing, no one's words, Verbinal quitting, Stop, the session's end, the idle warning,
      `list_events` waiting, the tool list), and D7-1, a busy hour's count for D7.

Each tier: laws first, cases failing first, the full suite, then commit ("commit as you go", the person).

## Part G: guardrails

- Every case of `AppEventHub.Event`'s sources, every `TaskKind`, every `NotificationService.send…` and
  every `DecisionLog` rule maps to an event type. A new one without an event fails the build's tests.
- The catalogue's schemas are additive: a test keeps each type's fields and fails if one is removed or
  retyped (the spec's rule for a subscription that outlives the list it came from).

## Decisions for the person

- **D1 Scope.** All events of the app. *Decided by the person, 2026-12-16.*
- **D2 Delivery.** (a) Push and poll; no webhook (a local app has no address to call). (b) Push only.
  *Recommended: (a).* Claude Code's beta may use either.
- **D3 What a session hears by default.** (a) For services, activity, changes and proposals: what its own
  calls caused, with an argument to widen it to everything; for the platform, compute, sync, sign-in and
  the screen: everything, as its tools can read it anyway. (b) Everything by default. *Recommended: (a):*
  a sync round alone makes many requests.
- **D4 The person's say.** (a) No new setting: listening is reading, which an approved session may do;
  Connected Assistants shows each subscription and can end it. (b) A switch in Settings ▸ AI Agent to
  allow listening at all. *Recommended: (a).* Claude Code asks the person before each subscription too.
- **D5 The person's own actions as events.** (a) Screens, viewers opened and closed, hints; not
  selections, typing or scrolling. (b) None of them. (c) All. *Recommended: (a).*
- **D6 Payload text.** (a) No text a service or another person wrote: ids, states, numbers, the app's own
  words; names and messages through the existing tools. (b) Names included. *Recommended: (a).* Events
  can wake an assistant while the person is away; that is where words someone else wrote do most harm.
- **D7 Across an app restart.** (a) The stream is in memory: after a restart a resumed subscription is told
  `truncated: true`, and the assistant reads the state again with its tools. (b) Kept on disk and
  replayed. *Recommended: (a) now;* (b) if the person's agents miss events in practice. The buffer grows
  from 500 to what a day of a busy session needs; tier 1 measures it.
- **D8 Clients on the older handshake.** (a) Part W: the full catalogue in `list_events`, with
  `wait_seconds`. (b) Nothing for them. *Recommended: (a).*
- **D9 The laws.** E1–E6 as written above, or changed by the person.
- **D10 Branch and release.** (a) A branch `events` from `oracles`: O6 needs OracleKit, and plan 95's
  fixes P1–P14 come with it. (b) From `1_4_4`, with plain tests and no OracleKit. Which release it goes
  in is the person's call: 1.4.4 was meant for the legal changes alone (plan 94's D1 asks about that).
  *Recommended: (a).*

## Sources

- MCP 2026-07-28 changelog and Subscriptions:
  https://modelcontextprotocol.io/specification/2026-07-28/changelog.md,
  https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/subscriptions.md
- The Events extension: https://modelcontextprotocol.io/extensions/events/overview.md, SEP-3415
  https://modelcontextprotocol.io/seps/3415-events-extension.md
- Client support: https://modelcontextprotocol.io/extensions/client-matrix.md
- Claude Code: "Subscribe to events from an MCP server", "MCP client runtimes" and "Notification streams on
  the v2 runtime" in https://code.claude.com/docs/en/mcp.md; channels in
  https://code.claude.com/docs/en/channels.md
- In the code: `AppEventHub` (plan 23), `EventLog`, `RequestLedger`, `ChangeLog`, `DecisionLog`,
  `TrackedTask`, `AuthLifecycleController`, `SessionListModel`, `HeadlessMonitorModel`, `ComputeState`,
  `NetworkPathMonitor`, `NotificationService`, `MCPBridgeService`, `ResilientBridge`, `MCPProtocol`.
