# Plan 97 — Events with signal: an assistant hears its own work, and the work, not each request

**Date:** 2026-12-17. **Branch:** `events`, after plan 96 (local, not pushed). **From:** "review report
dev_info/qa_review_subs.txt; suggest a plan for improvments" (the person). The report is a QA review by the
person's Claude Code (Opus 5.5), 2026-12-17, about 14:30–14:50 UTC. During a 20-step workflow it held a
push stream of `request.finished` and waited on `compute.run_finished` with `list_events`. The report stays
in `dev_info/`, out of git.

**Status:** tiers 0–5 built and committed (2026-12-17, 37cee715). Left: QA 97
([handout](./97-qa/README.md)), run by the person's agents.
**Decided (2026-12-17):** "agree with all recommendations, start tier 0" (the person): D1–D4 (a), and the laws
F1–F4 as written. D5, after tier 4: **(c) leave as is** (the person, asked with tier 4's reading).

## What the review found, checked against the code

| # | The review says | What the code shows | Verdict |
|---|---|---|---|
| 1 | Waiting on `compute.run_finished` by `execution` with `wait_seconds`: about 4 s for a 1.9 s run; 7 of 7 runs answered on the event; cursors never skipped or repeated (§3). | As designed (plan 96, part W). | Keep. Make it the documented pattern (tier 1). |
| 2 | Storage-sync requests carried one `set_workflow_step` proposal's id long after that step; read alone, the events blamed one checkbox for 40+ requests (§4.3). | **A bug, and the main source of the volume.** `collectionChanged` runs from `withObservationTracking`'s `onChange`, inside whatever changed the collection: here, the apply of an assistant's proposal. `Task {}` inherits task-locals. So the debounced `run(.changed)`, its retries and every request of the run take that apply's `Cause.current` (session, call, proposal) and `Initiator.current` (`StorageSyncModel.swift` 440–442 and 508–516; `RequestLedger.swift:139` records `Cause.current`). `mine` is decided by that cause's session (`AgentEventFeed.swift:40`). The app's own sync was told as the assistant's own work, with the first proposal's id and without the bar's task. Meanwhile the activity bar says "app" (`beginTask` uses `Cause()`). | Fix (tier 0). This also takes the sync's ~300 requests out of a `mine` stream (§4.1). |
| 3 | 300 `request.finished` in 15 minutes, none needing action; about 22 wake-ups, then the client paused them; a full queue on return (§4.1, §4.2). | Most were the sync's (row 2). The queue is Claude Code's. Verbinal's part is what it tells and how it advises subscribing. | Row 2, then guidance (tier 1). |
| 4 | Wants one event per operation: a sync, a run (R2, §4.5). | Most exist: `activity.finished` for every line of the activity bar, `sync.finished`, `compute.run_finished`, `export.finished`, `jobs.ended`, `session.status_changed`. The reviewer found only `compute.run_finished`: `list_events`'s description still names only tier 1's events, and nothing says which to choose. `sync.finished` has no `task` and no `seconds`; no operation event counts its requests. | Words (tier 1); fill the gaps (tier 2). |
| 5 | Ids only, so "what is this traffic for" needs another tool; asks for a coarse, safe label (R4, §4.4). | `request.finished` has `call`, `proposal` and `task`, all ids. A word from a fixed set is safe under E5: the tool's name for a call, the bar task's kind for a task. | Add (tier 2, D3). |
| 6 | No event when the window comes back; the person had to type "back" (R6, §4.6). | True: `screen.changed` tells moves between screens, not the window shown or hidden. | Add (tier 3, D4). |
| 7 | Coalesce N requests into a summary (R5). | It would break "each event once, in order" and make the stream and `list_events` differ. Rows 2 and 4 remove the need. | Not done (D2). |
| 8 | A volume hint per event type (R7). | Descriptions can say it at no cost. | Words (tier 1). |
| 9 | Cube: `windowLo`/`windowHi` are p0.1–p99.9, not min–max as the workflow assumed (§8). | `set_cube_view` already says so, in its description and each argument (`CubeViewerControlTools.swift` 196, 219), and its range error gives min and max. "Astronomy 201" is the person's local workflow, not in the repository. | No code. Correct the workflow's step (the person, or an assistant with `update_workflow`). |
| 10 | Argument names guessed wrong; each error gave the schema (§8). | As designed. | Nothing. |
| 11 | Six FITS files that `run_code` wrote are public (`isPublic: true`); a file from `upload_text_to_vospace` is not (§8). | Verbinal's uploads set no ACL (`VOSpaceBrowserService`), so the service's default applies. Files a session writes on its own disk take what CANFAR gives them, probably the folder's. Not yet shown. | **Privacy: find the cause first** (tier 4, D5). |

## Laws (proposed)

- **F1.** Work the app starts on its own carries the app's cause, whoever's change woke it: `startedBy`
  app, no session, no call, no proposal, and its activity-bar task. Work someone asked for (Sync Now,
  `sync_storage`, resume, an apply that does the work itself) keeps the asker's cause, with the task added.
- **F2.** A request made for a line of the activity bar names that line (`task`).
- **F3.** `mine` holds only what this session's own calls did, and what applying its own proposals did
  directly; never later work the app did by its rules.
- **F4** (plan 96's laws, unchanged). Each event once per cursor, in order; data are ids, states, numbers and
  the catalogue's words. A tool's name and a task's kind are catalogue words.

## Decisions

- **D1. A sync woken by an assistant's change.** (a) The app's (F1), with a `decision.made` (rule: the
  storage sync) that links the change that woke it, so `explain_log_entry` still finds the chain.
  (b) The first proposal's, as today. (c) Every proposal batched into the run. **Recommended: (a).** It is
  what the bar already says, and (c) has no bound.
- **D2. Coalescing (R5).** (a) Not done: correct `mine`, operation events, `failedOnly`. (b) An opt-in
  `request.summary`. **Recommended: (a).**
- **D3. What a request was for (R4).** (a) `tool`, when a call caused it, and `taskKind`, when it ran for a
  bar task: words already in the catalogue. (b) A new purpose word at every site that sends a request.
  (c) Nothing. **Recommended: (a).** It is free once F2 holds, and (b) touches every client.
- **D4. The window (R6).** (a) A new `window.changed` with `state`: shown, hidden, minimized or closed.
  (b) A field on `screen.changed`. **Recommended: (a).** A screen and a window are different things, and an
  assistant blocked on a hidden window subscribes to that alone.
- **D5. Public files from `run_code`.** Decided after tier 4 shows why. Likely choices: (a) say it:
  `run_code`'s output and `get_vospace_node` show `isPublic`, and the brief warns that a session's files
  take the folder's ACL; (b) Verbinal makes what it writes private unless asked; (c) leave as is.

## Tiers

Oracle first in each: a failing case before the fix (plan 95). Gap check on each tier's lines.

- **Tier 0 — attribution (F1–F3, D1).**
  - The oracle: an assistant session applies a proposal that changes a synced collection. None of the
    sync's requests may be `mine` for that session; each must be `startedBy` app and carry the bar's
    `task`. It fails today.
  - The fix: syncs nobody asked for (`.changed`, retries, at start) run under the app's cause with the
    task; asked-for runs keep the asker's cause and gain the task. Done in `run(_:)` and
    `scheduleRetry`, and `collectionChanged` no longer passes on the cause it inherited.
  - Audit every other place an observer or a debounce starts work that sends requests: research files to
    storage, workflows and projects kept in storage, autosaves that upload, notification observers. Each
    is the app's or its asker's, by F1. A test per site found.
  - **Built (2026-12-17).**
    - The oracle, O7 (`SyncAttributionOracleTests`): the real sync model and sync watch saved queries.
      They run over a VOSpace in memory that notes, at each call, the cause and initiator the request
      ledger would record, and the sync's line on the bar then. Assistants and the person change and
      ask, and a change can come while a sync runs (held at a listing). There are laws F1, F2 and F3,
      calibrations, and five cases, the review's among them.
      - Before the fix all three failed. F1: the sign-in's sync was the person's. F2 and F3: the app's
        sync read and wrote under the assistant's proposal (`why change-1`, its session, call and
        proposal), without its line.
    - The fix:
      - `StorageSync.attributed`: each run of the sync's loop is its asker's when asked for, else the
        app's (`WorkContext.apps(StorageSync.rule)`, no asker). This covers a change taken on behind a
        running sync, which ran as its starter's.
      - The model's `run` begins the same way, so the status read after a run and what waits on it
        (Spec projects listed once storage is known) are the app's too.
      - `OnTheLine` gives every call to storage the sync's line (`SyncLine`), which the model shows as
        its line begins and ends.
      - D1 (a): an assistant's change that wakes the sync is a `decision.made`, rule `syncWoken`, under
        that change's cause. The person's own change needs no word.
    - The audit:
      - **The pollers.** The Portal's loop, begun in whatever call first listed the sessions, made every
        poll after it that call's: an assistant's `list_sessions` made all later polls its own. The
        batch jobs' monitor ran as whoever signed in. Both now begin as the app's
        (`startPollLoop`, `startMonitoring`). `CadencedPollerTests` failed first.
      - **The bar's Retry,** pressed by the person or by `retry_activity`, is a sync asked for, the
        retrier's. The app's own try after its wait stays the app's. `WorkSyncTests` failed first.
      - **Left as they are.** A project's settling save is the save of the edit that set it going, one
        write; a run's watcher (`run_code`'s result checks) is the run's; the loops of views run as the
        person, never as an assistant. The others found make no request: the strip of Pending, the idle
        warning, blinking, the second-copy check.
    - `WorkContext` gains `begin` (work begun as a context's, a task inheriting it) and `apps(rule)`.
    - Seams for tests: the model's `changeSettles`, and `attach(_:watching:)`.
    - **The gap check** (`scripts/oracle-gaps o7`): 16 mutants, 10 killed, 5 not compiled, 1 survived.
      The survivor dropped `attach`'s showing of the line to a new sync: dead code, since a sync is set
      with no line on the bar (sign-out clears it first, and a test's sync likewise). Removed, not tested.
- **Tier 1 — the words.**
  - `list_events`'s description: every event; `mine`'s default including searches; "outcome events to
    wait on; `request.finished` is for diagnostics, many a minute during a sync: filter by `failedOnly`
    or `service`".
  - `describe_app`'s brief (Events): which to subscribe to, and the pattern of waiting on `run_code`
    (`compute.run_finished` by `execution`, `wait_seconds`), on a sync and on an export.
  - `request.finished`'s own description says it is high-volume.
  - AGENTS.md; manual chapter 12, English and French.
  - **Built (2026-12-17).** As planned; the brief, AGENTS.md and the manual also say that Verbinal's own
    work (the sync, the Portal's list kept current) is Verbinal's even when an assistant's change set it
    going, and the manual that the session log says when it does. The words name no tool in backticks
    but tools (AgentToolCatalogParityTests). That test read `compute.run_finished` in `list_events`'s
    description as a tool, `run_finished`: proven wrong (a name after a dot is an event's), it now skips
    those.
- **Tier 2 — operation events complete (D3).**
  - `sync.finished` gains `task` and `seconds`.
  - `activity.finished` gains `seconds`, `requests` and `failedRequests`, counted from the ledger by task
    (possible once F2 holds).
  - `request.finished` gains `tool` and `taskKind`.
  - The guardrail snapshot and O6 follow.
  - **Built (2026-12-17).**
    - The feed counts, as it tells them, the requests made for each line while it is on the bar, and
      tells them with the line's end, with `seconds`. A request names its line's kind while the line
      runs (`taskKind`), and its call's tool (`tool`), which the hub now tells the feed as each call
      begins. A guide tool's name is the person's words (E5): not told. The newest 500 calls are kept.
    - `sync.finished`: `seconds` from the round's start, and `task`. A failed round, or one that found
      conflicts, is on the bar whatever it moved: its line now begins before its end is told, so the
      event names it. A quick quiet round has none.
    - Also: `activity.*` take `task`, one line by its number, as `list_activity` gives it. The kit's
      event arguments gain a whole-number test (`EventArgument.Test.number`) for it.
    - O6 follows: two new steps, a request made for a line (`work`) and a session's call of a tool,
      Verbinal's or a guide tool (`call`), with three cases (a line's requests counted at its end; a
      call's tool named, a guide's not; one line by its number) and the `task` filter in its model.
      The sync's end test now checks the line and the time. The kept snapshot has the new fields.
    - **The gap check** on the new lines (`o6e`, `o6a`, by `--ids`): 21 mutants. Three survived first and
      are killed now. The count of failed requests inverted (the named case had one success and one
      failure, the same count either way: it now has two successes and one failure). The feed's `task`
      on `sync.finished` (no test read the event through the feed: `testASyncRoundsEndIsToldWithItsLineAndTime`).
      The feed's forgetting of calls 500 old is memory only: excepted. — the window (D4).**
  - `window.changed`, from AppSurface: the main window shown, hidden (⌘H), minimized, closed or
    reopened.
  - `list_ui_targets` and `open_ui`, answering that no window shows, name the event to wait on.
  - **Built (2026-12-17).**
    - Not from AppSurface: AppKit tells a window hidden, minimized, closed or on another desktop by
      notifications, not by state the app observes. `WindowWatch` hears them (the app's hide and unhide,
      a window minimized, restored, closing, made key, its occlusion, the desktop changing), looks
      again, and tells only a move; the first look is no news.
    - The states: shown, hidden, minimized, closed, and **elsewhere** (a window shows, on another
      desktop), which the no-window answer already named. `AppHappening.WindowState.of` decides, and
      `AXElementSource.anyShowing` is now `windowState == .shown`: one definition for both.
    - Tests: each state from its windows (`testWhereTheWindowsAreIsOneState`), and the watch telling
      each move once, nothing at first and nothing once stopped.
    - **The gap check** (`o6a`): its 9 mutants killed. A watch started twice keeps more observers, which tell
      nothing more (a look tells only a move): excepted. — public files (D5).**
  - Read `run_code`'s write path and what CANFAR does with a session's files.
  - A QA case for the person's agents: a folder that is not public; `run_code` writes there;
    `get_vospace_node` reads each file's ACL; the same with `upload_text_to_vospace`.
  - Then D5.
  - **Read (2026-12-17).** Verbinal's uploads (`upload_text_to_vospace`, Move To, the sync) go through
    the storage service's REST API, which makes a new file private. `run_code`'s code runs in the compute
    image's watcher on the session and writes through the session's `/arc` mount (the image spec,
    `dev_info/verbinal-compute-image-spec.md`). Neither Verbinal nor the spec sets a umask there, so a
    file takes the session's default, commonly 022 (readable by others), and the storage service likely
    reports that as `isPublic`. The same holds for code the person runs in their own Notebook or
    desktop sessions: it is CANFAR's behaviour, not Verbinal's. **Not yet shown:** that `isPublic`
    follows the mode, and that such a file opens without signing in.
  - The QA case: QA 97 S-8 writes from bash and Python, uploads one, and writes one under `umask 077`,
    and reads each file's mode and `isPublic`.
  - **D5 decided (c), leave as is** (the person, 2026-12-17). S-8 is optional now: it says why, should the
    person want to know. The choices were, if the mode is the cause: (a) say it, in `run_code`'s description and the
    brief (a run's files take the session's permissions; `get_vospace_node` says whether one is public;
    `set_vospace_acl`, or `umask 077` in the code, keeps it private); (b) the image's watcher runs code
    under `umask 027`, a change to the image, outside this repository; (c) leave it. Recommended: (a)
    now and (b) in the image. Verbinal rewriting the code it sends (a `umask` line before it) is not
    offered: it changes what the person or the assistant wrote.
- **Checks (2026-12-17).** The kit's tests pass, the iOS app builds, and the full app suite ran 2,991
  tests, 77 skipped, 1 failure. The failure was `EveryScreenNamedTests`: the screen locked during its
  read, and macOS stopped answering for its window ("lower than shield"). The test checked that
  accessibility answers only at its start; it now checks again when a read finds no window, and skips
  as at the start. Run again unlocked, it passes in full.
- **Tier 5 — QA 97.** The review's workflow again, with a `mine` push stream of `request.finished`.
  - Expected: no sync request in it; the run's own requests only.
  - `sync.finished` and `activity.finished` with their task.
  - `window.changed` when the person hides the window and brings it back, and the assistant going on by
    itself.
  - The same with `list_events` alone, for Claude Desktop.
  - **Written (2026-12-17):** [97-qa](./97-qa/README.md): part S, S-1 to S-9, in Claude Code with
    events on; part D, D-1 to D-4, in Claude Desktop with `list_events` alone.

## Not in this plan

- Coalescing (D2 a). Claude Code's queue and its pausing of notices.
- The cube tool's wording, which already says it (row 9). The person's "Astronomy 201" workflow is theirs
  to correct.
