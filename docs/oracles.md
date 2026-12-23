# Oracles — a guide for agents working on Verbinal's code

Some of Verbinal's code is held by an **oracle**: a law, a model of what should happen, and generated
histories that drive the real code against the model. When the code breaks the law, the oracle fails,
prints the smallest history that shows it, and prints a line to replay it. This guide says which code
is held, how to read a failure, and how to add an oracle. The plan with every decision and finding is
[plans/95-oracles.md](plans/95-oracles.md).

## Before you change code an oracle owns

1. Find the oracle in the table below. The gap check's table, `ORACLES` in `scripts/oracle-gaps`, lists
   the exact files and regions each one owns. An owned file says so in a comment under its header.
2. Run that oracle before and after your change.
3. If it fails, read the report (below). Your change broke the law, or it found a bug that was already
   there. **Fix the code, not the oracle.**
4. **A law changes only on the person's word.** Its words, its limits and what its model expects are the
   person's decisions, with the date, in plan 95. If a law seems wrong, say so and ask. Do not loosen a
   check, a tolerance or a generator to make it pass.

## The oracles

| Oracle | Its laws | Tests | Owns | Decided |
| --- | --- | --- | --- | --- |
| O1, the sync across Macs | S1 nothing is lost; S2 the Macs agree; S3 no false conflict; S4 a change beats a removal; S5 never a clock; S6 never deletes; S7 a choice is final | `VerbinalTests/SyncOracleTests`, its parts in `VerbinalTests/SyncOracle/` | `StorageSync/Services`: the collections, revisions, the merge, the sync's resolve | The person, 2026-12-14 and 15 (plan 95 tier 1, D8–D23) |
| U4, findability | (a)–(d): what the person sees, an assistant can find, in 5 calls of words | `VerbinalTests/FindabilityOracleTests` | The sections' hand tags, `AIGuideCatalog`'s areas and places, `ToolMapTools.areas` | The person, 2026-12-15 (D13, D24); D25 under their goal |
| O2, the gate | G1 a call applies at once exactly when its kind is allowed, its kind being what it does; G2 an adding call removes nothing, and a "Files on this Mac" call writes over no file; G3 a proposal applies at most once | `VerbinalTests/GateOracleTests`, `VerbinalTests/NewFilesOracleTests` | `AgentsService+Gate`, `AssistantMade`, `AppState+AssistantMade`, `DownloadsFolder`, `SavedQueryStore.save` | Under the person's goal, 2026-12-15 (D26) |
| O3, saving a project | Every edit lands in the project it was made in | `VerbinalTests/ProjectSaveOracleTests` | `SpecProjectSession+Projects` (the settling save, leaving a project, notes), `SpecProjectStore` (open, save) | Under the person's goal, 2026-12-15 (D27) |
| O4, layout | FlowLayout: every item at full size, none past the edge, none overlapping, order kept, a new line only when needed, the size reported all the width offered (or the widest line) by the height down to the last line | `VerbinalTests/FlowLayoutOracleTests` | `Helpers/FlowLayout.swift` | Plan 95 O4, under the person's goal |
| U1–U3, the screens | U1 nothing leaves its pane or the window, none squeezed or over another, every screen, size, English and French, long names, opened on the screen or gone to from another, the window keeping its size; U2 Home's tiles flow at full size, and a button keeps its words; U3 what `list_ui_targets` names is there, by an id of its own | `VerbinalTests/ScreenOracleTests` | Every screen; Home's `columnCount` and `lines` | Plan 95 U1–U3, under the person's goal. The parts that read the accessibility tree skip while the screen is locked. Windows as the app's: resizable, held to the content's least size, never larger than the screen |
| O5, numbers and the wire | C1–C3 a position written is read back the same, by Search too; W1 pixel → sky → pixel; V1–V3 velocity axes give back what they were given, LSRK's sign, an axis kept by its id; F1 framing round-trips | `VerbinalKitTests/NumbersOracleTests`, `MCPCoreTests/FramingOracleTests`, `VerbinalTests/SearchPairOracleTests`, and `ResilientBridgeTests.testAnEmptyLineFromTheClientNeverReachesTheApp` (D28) | `Sexagesimal`, `FITSWCSTransform`, `SIPDistortion`, `SpectralUnit`, `Doppler`, `RestFrames`, `FrameCodec`, `ResilientBridge.fromClient` | Plan 95 O5, under the person's goal (D28) |
| O6, the tool list's changes | E1 a subscription's first message is its confirmation, every later one carries its id, nothing after it ends; E2 a subscriber gets exactly what it asked for — tier 0: each change of the tool list, Verbinal's restarts included, and none that is not one | `VerbinalKitTests/EventsOracleTests`; a client at the app without a relay holding its subscriptions, `VerbinalKitTests/ListSubscriptionsTests` | `ListSubscriptions`, `ToolsFingerprint`, `ToolListNotices`, `ResilientBridge`'s subscriptions and its client's last list | The person, 2026-12-16 (plan 96 D9) |
| O6, the app's events | E2 a reader gets exactly the events that match its names and arguments, each once and in order, a gap told as `truncated` — mine by default for requests, activity, changes and proposals (D3); and what an operation's events say: a request its line's kind and its call's tool, a line's end its time and its requests (plan 97 D3); E5 a payload holds ids, states, numbers and the app's own words, never what a person or a service wrote (D6), nor a guide tool's name | `VerbinalKitTests/EventsStreamOracleTests` (the stream, its cursors, waiting, the catalogue's choosing and filtering) with `AgentEventStreamTests` (a cancelled wait, the bounds); `VerbinalTests/AppEventsOracleTests` (the real hub and its sources under a session's cause, every free text planted as CANARY, read through `list_events`; requests made for a line, and calls of Verbinal's tools and of a guide tool) with `ListEventsToolTests` (`describe`'s schemas, the refusals) | `AgentEventStream`, `EventCatalogue`, `AppEventCatalogue`, `AgentEventFeed`, `AppEventHub`'s feeding, `ListEventsTool`, each proposal event's session, the calls' tools | The person, 2026-12-16 (plan 96 D9); 2026-12-17 (plan 97 D3) |
| O6, events over MCP | E1 a stream's first message is `active`, every later one names it, nothing after its cancel or its end; E2 a poll or a stream gets exactly the events that match its one event's name and arguments, a null cursor from now, `maxEvents`, `maxAgeMs` and every gap told as `truncated`; E6 only an allowed session polls or streams, its streams end, `terminated`, when it ends (said or found at the next read), the person closes the connection or stops that stream, and listening never counts as a call — tiers 2 and 5 | `VerbinalKitTests/EventsWireOracleTests` (a client on 2026-07-28 at the real `MCPBridgeService`, the real stream and a catalogue, a gate the world opens and ends; its world in `EventsWireWorld.swift`) with `EventsWireTests` (discovery, `events/list`, the refusals, the frames); `VerbinalTests/AgentConnectionRosterEventsTests` (a session's end and the person's close, through the roster); `SessionApprovalTests` (listening is not a call) | `EventsWire`, `EventSubscriptions`, `MCPBridgeService`'s events, the stream's age floor and its waits, `SessionApprovalGate.isAllowed`, the roster's `sessionEnded` | The person, 2026-12-16 (plan 96 D9) |
| O6, events through the bridge | E1 a stream's first message is `active`, nothing after its cancel or its end, and a call the client cancelled is never answered; E3 resumed with its cursor across the bridge's reconnection, a stream gets every event that matches once and in order, or is told `truncated` — each restart, and a lost link only when what it missed is gone; E6 a stream whose session ended while Verbinal was away ends when it is back — and the bridge tells `verbinal.closed` and `verbinal.back`, and beats while Verbinal is away — tier 3 | `VerbinalKitTests/EventsBridgeOracleTests` (a client at the real `ResilientBridge`, the app's real `MCPBridgeService` and stream; Verbinal quits and starts, or the link drops while it runs; its world in `EventsBridgeWorld.swift`); `MCPCoreTests/BridgeStreamsTests` (Verbinal closed: the list, discovery, a poll; a stream refused when asked again); `EventsWireTests` (the bridge's events pushed only) | `HeldStreams`, `StreamBeats`, `ResilientBridge`'s streams, the cached `events/list`, `EventCatalogue.bridge` and `select`'s kept events | The person, 2026-12-16 (plan 96 D9) |
| O6, the app's other sources | E4 every notification the app sends has its event, told in the read that sent it; E2 each status of a session or job that moved between two reads is told once — appeared, changed, gone — and nothing at the first read; E5 a status or type the platform gives is told only as a listed word — tier 4 | `VerbinalTests/AppSourcesOracleTests` (the real Portal list and batch-job monitor reading a platform list served by `MockURLProtocol`; the hub and its stream; notifications heard at `NotificationService.sent`); `AgentEventsGuardrailTests` (part G: every source told, every notification heard, the catalogue only grows); `AppSourcesTests` | `AppHappening` and `AppHappenings`, `AgentEventFeed+Happenings`, `AppSurface`, `WindowWatch` and `WindowState.of` (plan 97 tier 3), `StatusTransitions.moves`, the sources' telling lines, the sync round's time and line, `SessionApprovals.endingSoon` | The person, 2026-12-16 (plan 96 D1, D5, D6); 2026-12-17 (plan 97 D3, D4) |
| O7, whose work | F1 work the app starts on its own carries the app's cause, whoever's change or call woke it, and work someone asked for keeps the asker's; F2 a request made for a line of the activity bar names that line; F3 `mine` holds only what a session's own calls did, never later work the app did by its rules | `VerbinalTests/SyncAttributionOracleTests` (the real sync model and sync watching saved queries, over a VOSpace in memory that notes at each call the cause and initiator the request ledger would record, and the sync's line on the bar; assistants and the person change and ask, a change can come while a sync runs), with `CadencedPollerTests` (the pollers) and `WorkSyncTests` (the bar's Retry, who asked) | `StorageSync.attributed` and its loop, `OnTheLine` and `SyncLine`, the model's line, run, Retry and `woke`; `startPollLoop`, the jobs monitor's start; `WorkContext.begin` and `apps` | The person, 2026-12-17 (plan 97 D1) |

Each oracle states its laws in code (`OracleLaw`, with its authority and limits), and each finding is one
of its cases (`OracleCase`), named for what it found.

## Running them

```sh
# One oracle in the app's tests
xcodebuild test -project Verbinal.xcodeproj -scheme Verbinal -destination 'platform=macOS' \
  -only-testing:VerbinalTests/ProjectSaveOracleTests

# The kit's
(cd shared/VerbinalKit && swift test --filter NumbersOracleTests)
```

- Each law has a fixed seed, made from its id, so CI runs the same histories every time.
- For a longer campaign, or a fresh one, set the number of histories and the seed. The app's test host
  takes the `TEST_RUNNER_` form:
  `TEST_RUNNER_ORACLE_RUNS=2000 TEST_RUNNER_ORACLE_SEED=random xcodebuild test …`. With `swift test`,
  use `ORACLE_RUNS` and `ORACLE_SEED`.
- Tests that read the accessibility tree skip while the screen is locked. Check the skip count.

## Reading a failure

A failure prints, in order:

- **The law, its authority and its limits.** What should hold, who said so, and what it does not cover.
- **The violation.** What was checked, what was expected and what was observed, with the first
  difference.
- **The history.** Either a case made by hand, named for its finding, or the smallest generated history
  that still fails the same way, and how many runs the shrinking took.
- **The replay line.** Run it as printed: it replays that one history, with the same steps. For example:
  `TEST_RUNNER_ORACLE_LAW='O3' TEST_RUNNER_ORACLE_REPLAY=0x… xcodebuild test … -only-testing:…`.

"Never reached: …" means a case no longer gets where it says it does (`reaches:`), so it checks nothing
there. Fix the case or the world, not the reach.

Once you understand a failure, keep its history as an `OracleCase` named for the finding, then fix the
code. The case must fail before the fix and pass after.

## Adding an oracle

The loop of plan 95:

1. **Probe.** Read the code and its authorities: plans, the manual, doc comments, the person's rules.
   Try to break them by hand.
2. **Findings as classes.** Write each one with the authority it breaks, quoted.
3. **Laws, for the person to approve.** A statement, its authority, its limits. Nothing goes in an oracle
   before the person approves its law.
4. **The oracle.** A model that knows nothing of the code; a world that drives the real code, with seams
   for the test's own stores, never the person's data; generated histories; a check at each checkpoint.
5. **Calibrations.** Feed each check wrong answers, and it must reject every one (`Oracle.calibrate`).
6. **Each bug a case, failing first, then the fix.**
7. **The gap check.** Add the oracle to `scripts/oracle-gaps` and run it:
   `python3 scripts/oracle-gaps <oracle> --sample 40`. It puts one fault at a time into the owned code,
   in a worktree of its own, and runs the oracle. A kit oracle (`'kit': True`) runs with `swift test`; an
   app oracle runs the app's test host, so run one app oracle at a time. Each mutant that survives starts
   an investigation: the histories, what is observed, or what is compared is improved, and the check runs
   again. A survivor that cannot matter is written down as equivalent, with why. Code no law speaks for
   is left out of what the oracle owns (`except`), saying who holds it. "Enforcement gaps are not
   waived."

OracleKit is in `shared/VerbinalKit/Sources/OracleKit`, and only test targets link it. Its tests show
what each piece does.
