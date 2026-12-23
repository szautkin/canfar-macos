# Plan 95 — Oracles: laws, models and generated histories that find our bugs

**Date:** 2026-12-14. **Branch:** `oracles`, from `1_4_4` (D7). **From:** "let's get back to bugs search and
code, UI/UX improvements, could we look at tanstack oracle? how can we implement the same within our app?" (the
person).

**Decided (2026-12-14):** "agree with all recommendations, start tier 0" (the person). D1–D7 are taken as
recommended below. **Status:** tier 0 committed (75034079); tier 1's probes done, three findings.
**Decided (2026-12-14):** the person approved S1–S6, and took D8 (a) and D9 (a). **Tier 1 done, not
committed:** the oracle found 18 more; all 21 are its cases, 15 of them bugs in the released sync, all
fixed; the six laws hold (record below). Two of the laws' words changed.
**Decided (2026-12-15):** "ok, go on when the suite is done" (the person): D10 (a), D11 (a), D12 (a).
Tier 1 committed (c7977f78); tier 2 started. **Added 2026-12-15:** U4 (O4), from a gap the person found.
**Decided (2026-12-15):** "agree with both recommendations" (the person): D13 (a), D14 (a). U4 comes right
after tier 2. **Tier 2, first sample done** (record below): cases G1–G6, the 1.4.3 update in the histories,
two bugs it found fixed (G4, G6).
**Decided (2026-12-15):** "agree with all four recommendations" (the person): D15 (a), D16 (a), D17 (a),
D18 (a). **Done:** D15 (S7), D17, D18; G7–G9, one more bug (G9) fixed. S7 kills M031. Campaign 0x95b2
passes all seven laws; 0x95a1 found G10. **Open for the person:** D19 (G10), D20 (M022 is not where D16
said; D16's record world waits on it).
**Decided (2026-12-15):** "agree with both recommendations" (the person): D19 (a), D20 (a). **Done:** S3's
D19 limit and G10; the clear step, G11 and G12; M022 is caught (S1, G11). **The clear found two failures
with one cause, D21, open for the person;** the record world (D16) after it.
**Decided (2026-12-15):** "agree with the recommendation" (the person): D21 (a). **Done**, with three more
the clear's histories found (record below); G13–G17. The gap check kills M022 (S1). **Open for the
person:** D22 (G18, a false conflict on 1.4.3's data).
**Decided (2026-12-15):** "agree with the recommendation" (the person): D22 (a). **Done:** S3's D22 limit,
G18 among the cases. **Then D16's record world** (record below): G19, G20. Its campaigns found G21 and G23
(fixed) and G22/G24. "keep working" (the person): D23 (a), done. Then G25–G28; **both campaigns pass;
tier 2's sync work is done.** U4 next.
**Tier 2b, U4: done** (record below). It failed on Saved Queries on (a)–(c) and at (d)'s last call; it
failed on Recent Searches too. Both are fixed: tags, two tools moved to Saved Queries, and a `place` on the
areas, for the tools only. The gap check now has U4 too: 12 of 12 mutants killed. **Open for the
person:** D24 (which sections U4 knows).
**Decided (2026-12-15):** "ok, go on when the run is done" (the person), answering "Shall I add the
Sections table to `COVERAGE.md` (D24 (a))?": D24 (a). No run was going; the work went on at once.
**D24 (a): done** (record below). The Sections table has 21 rows on 9 screens. U4 failed first on 19 of
them; four of its errors were its own and are corrected. Now there are 17 more tags, the Additional
Constraints label and the areas' places. U4 holds. The gap check kills 35 of 41; the 6 survivors are
places that back each other up. Full suite: 2918 tests, 0 failures. **Open for the person:** D25 (does
(d)'s walker need the reply that names a screen to tie it to the start?).
**Committed (2026-12-15):** "commit work as well as verified correctness" (the person): tier 2, U4 and D24
in 83b1b2eb. **Goal set by the person (2026-12-15):** "complete the oracle work", going on without asking.
D25 is taken as recommended, (a), as every decision before it was; the person may still reverse it.
**D25 (a): done** (record below). The gap check kills 39 of 41; the 2 left are equivalent by D25's own
words. Committed d2e5cba8.
**Tier 3: done** (record below). O2 (G1, G2 in two halves, G3) and O3 found P1–P8: 8 classes, each a case
first, all fixed. D26 and D27 are taken under the goal as recommended. Full suite: 2929 tests, the AX
tests skipped (the screen was locked). Committed 0f574c95.
**Tiers 4–6: done** (records below). O4's FlowLayout law, U1–U3, O5 with C3 in the app, and the guide
(`docs/oracles.md`), the files' marks and the gap check for every oracle that owns code. They found P9–P12:
- P9 and P10, the numbers, and P11, the wire;
- P12, the gate taking a folder of more than 500 for all of it.

D28 is taken under the goal as recommended. The gap check's survivors are each killed, equivalent, or held
by a named test. Full suite: 2946 tests, 0 failures, 94 skipped: 89 accessibility tests and 4 window
pictures (the screen was locked), and 1 with no `/usr/bin/python3`. Kit: 627 (1 skipped), 33 and 77; the
iOS build succeeds. Committed 718ce794.
**U1 listed, U2 on screen and U3 on an unlocked screen: done** (record below). Their first run found P13,
the Portal's spinner running the window's height away, and three faults of the oracle's own windows; all
fixed, the case first. They pass. Committed 97858daf. Its retest found P14, three symbols the system does
not have, and a test window taller than the screen, which made the main thread wait; both fixed (record
below). Full suite, unlocked: 2948 tests, 0 failures, 1 skipped.

## What TanStack Oracles is (read 2026-12-14)

Sources: tanstack.com/oracles (Overview, Understanding Oracles, Try Oracles, Adopt Oracles, Writing an oracle,
Gap check and replay, Roadmap), its `oracles-explore` agent skill (GitHub `main`), and TanStack DB's
*Oracle guide: cases, terms and sources*.

- **The method.**
  - You state a **law**: one promise about how the code behaves, over every input or sequence of actions.
  - An independent **model** says what should happen: a constraint, a reference calculation or a small
    simulation.
  - Generated **histories** (sequences of operations) drive the real code.
  - A **check** compares what the code did with what the model predicts, at each **checkpoint**.
- **It tests the tests.**
  - **Reach:** a constructed history proves that the important situation actually happens.
  - **Calibration:** a known wrong answer must be rejected by the check.
  - **Gap check:** faults are put into copies of the production code (mutation testing), and each one the
    oracle misses starts an investigation. "Enforcement gaps are not waived."
- **The agent's loop.**
  1. Probe the real code with small scripts.
  2. Present each finding as a *class* of bugs, with its authority quoted (docs, tests, a decision).
  3. The person approves the laws. A behaviour nothing decides becomes a design question for the person.
  4. The bug goes into the oracle first, and only then is it fixed ("oracle first").
  5. The gap check points at what to cover next.
- **What it is not, for us.**
  - The toolkit is JavaScript/TypeScript only: Vitest, `oracle-gaps` and `oracle-replay`. A port to other
    languages is on their roadmap, with no date.
  - Nothing of it runs in Swift. We take the method and build the small parts it needs ourselves.
- **Where it came from.** TanStack DB has 211 oracle test files across 15 packages. Its guide reports
  bugs that comparing final states had hidden. One example: checking the messages published along the
  way, not only the final map, exposed bugs the final state did not show.

## Why it fits Verbinal

- **We already have half of it.**
  - Plan 63 asks for saboteurs (C2) and property-based tests (C4). Its tier 3 is a sampled mutation pass.
  - Our plans already hold the authorities: "Decided" lines, decision tables and the person's dated
    choices. Plan 45's table is a law, written down.
  - Our test seams are in place. `StorageRemote` lets tests give the sync a VOSpace of their own, and
    `StorageSyncTests.FakeVOSpace` and `FakeResearch` already run two Macs in one test.
- **Our worst bugs were sequences, not single inputs.**
  - A save before an await that swaps the project writes to the old one (the debounced-save lesson).
  - An expired session that did not ask to sign in.
  - Plan 45's sync race: two Macs both write revision n+1.
  - Example tests pin one ordering. Histories try thousands.
- **Part C of plan 45 needed a second Mac.** A simulated Mac in a test is free, and so are three of them,
  with every interleaving.

## How it looks in Swift

No new dependency, and it builds on Xcode 16.4 (CI). A small library, `OracleKit`, in `shared/VerbinalKit`.
Only test targets link it: the kit's and MCPCore's tests, and the app's.

| Oracles idea | Ours |
| --- | --- |
| `oracleProperty` (law, authority, limits) | `OracleLaw(id:statement:authority:limits:)`. The authority is a plan line, the manual, a doc comment, or the person's decision with the date. |
| Generated histories, fixed seeds | `Gen<T>` on a seeded SplitMix64: ints, elements, weighted choices, arrays, and strings with the odd cases (unicode, empty, very long, French). Each history comes from one seed and a path. |
| Constructed and fixed histories | Plain arrays of operations, named for their finding (plan/QA id), kept for good. |
| Model, driver, observation, check | Kept apart: `model.apply(op)` and `driver.apply(op)`, then `check(observe(), expected())` at each checkpoint. A difference is a `violation`, with both sides printed. |
| Shrinking | Greedy: drop chunks of the history, then simplify each operation, while it still fails. |
| `oracle-replay` | Each failure prints a line to run it again: `TEST_RUNNER_ORACLE_SEED=… TEST_RUNNER_ORACLE_PATH=… xcodebuild test -only-testing:VerbinalTests/<Oracle>/<law>`. xcodebuild passes `TEST_RUNNER_` variables on to the test host. For the kit, the same with `swift test --filter`. |
| Calibration | Each oracle has a test that feeds its check a corrupted observation (two tied items swapped, a field dropped), which must be rejected. |
| `oracle-gaps` | `scripts/oracle-gaps` (D2): sampled mutants of the files an oracle owns, in a separate worktree. It writes `summary.md` with each mutant killed, survived, not compiled, or timed out. |
| The explore skill | Our guide for agents (D5): probe, findings as classes, laws for the person to approve, oracle first, gaps. |

A sketch, so the shape is clear:

```swift
/// Plan 45, step 4: "Nothing is lost without a conflict to show."
func testNothingIsLostWithoutAConflict() async throws {
    try await Oracle.run(.syncNoLostWrite, histories: SyncHistory.gen(devices: 3, items: 2, length: 4...40)) { history in
        var model = SyncModel(devices: 3)          // fields, bases, storage: no JSON, no hashes, no files
        let world = await SyncWorld(devices: 3)    // real StorageSync per Mac, one FakeVOSpace
        for op in history {
            model.apply(op)
            try await world.apply(op)
            if op.isCheckpoint { try Oracle.check(world.observe(), model.expected()) }
        }
    }
}
```

## Where first: the candidates

Ranked by what a bug would cost the person, the worst first.

### O1 — Sync across Macs (plan 45) — recommended first

- **Owns:**
  - files: `StorageSync`, `CollectionKind`, `SyncMerge` and `SyncRevision`;
  - behaviour: what each Mac's collection holds, what storage holds, and which conflicts the person is
    shown.
- **The model:** each field's value in storage, and each Mac's copy and base, under plan 45's table, field
  by field. It has no JSON, hashes, envelopes or state files: it is independent of the code.
- **Histories:**
  - 2–3 Macs and 1–3 items;
  - edits to a note's text, rating and tags; removals; re-adds;
  - syncs (`.signedIn`, `.changed`, `.asked`) and relaunches (a new `StorageSync` on the same state file);
  - choosing mine or theirs;
  - someone deleting the file in storage;
  - **races:** another Mac's write landing between a sync's read, write and read-back, through a hook in
    the fake VOSpace.
- **Potential laws (for the person to approve):**
  - **S1 — Nothing is lost.** For every history, each value a Mac wrote either stands at the end, or was
    replaced by a write made after that Mac's value was seen, or waits in a conflict the person is shown.
    *Authority:* plan 45, "Writing, checked", step 4.
  - **S2 — The Macs agree.** Once nobody edits, every Mac has synced twice and every conflict is chosen,
    every Mac holds what storage holds.
  - **S3 — No false conflict.** A conflict names exactly the fields two Macs changed differently from
    their common base. *Authority:* decided 1 and 2.
  - **S4 — A change beats a removal**, and the list says the other Mac removed it. *Authority:* decided 3.
  - **S5 — Never a clock.** Shifting one Mac's clock by any amount changes no outcome. *Authority:* plan
    45, "Why the clock goes".
  - **S6 — Verbinal never deletes a file in storage.** *Authority:* the table's last row.
- **What I'd find out first (no answer needed):**
  - whether a write that lost a race unseen is merged as a sibling when three Macs race, not two;
  - whether a relaunch between a write and its read-back (`mine = true` in the state file) loses the
    change;
  - whether choosing "mine" on one Mac, while another Mac changed the same field again, raises a new
    conflict or replaces that change silently.

### O2 — The gate: what applies at once and what waits

- **Owns:** every write tool's route through Pending, `ChangeKind`, and the appliers.
- **G1:** for every permission setting and every write call, the call applies at once exactly when its
  kind is allowed. "What every assistant is told" always waits. *Authority:* `ChangeKind.isSettable` and
  plan 30 A.
- **G2 — A call's kind is what it does.**
  - Each write tool is driven against a fake world, and whatever it removed, replaced or stopped is
    observed.
  - A call that removed, replaced or stopped something must have a destructive kind.
  - A `filesOnMac` call never writes over a file: its summary promises "as new files — never over one".
  - This catches a tool filed under the wrong kind, which no declaration test can see.
- **G3:** a proposal applies at most once, whatever happens to it: approved twice, approved after it is
  withdrawn, or approved after its session ends.

### O3 — Saving while the project changes

- **Owns:** the debounced saves of Research and projects.
- **Histories:** edits, project switches and saves, with awaits in between.
- **Law:** every edit lands in the project it was made in, and once things are quiet, the disk holds what
  the model holds. *Authority:* the debounced-save lesson, and plan 67's "references, not moves".

### O4 — UI/UX laws

Oracles' own first example is a UI law: "The header must never cover the page content."

- **FlowLayout.** A pure check, fast, with no window. For every list of sizes and every width:
  - no item crosses the right edge, unless it alone is wider than the width;
  - no two items overlap;
  - the reading order is kept;
  - an item starts a new line only when it does not fit on the current one;
  - the reported height reaches the bottom of the last line.
- **U1 — Nothing leaves its window or covers another control.**
  - The histories cover every screen, window sizes from the minimum up, English and French, and long
    content: target names, project names, paths.
  - The check reads each AX element's frame, in the real-window AX tests we already have.
- **U2 — Cards flow 4→3→2 a line, never squeezed.** *Authority:* the person's rule ("flow full-size
  items 4→3→2 a line; never squeeze"). The model gives the count a line for a width.
  - **Found 2026-12-14**, before tier 4. The full suite failed on macOS 27.2.1:
    `testEveryScreenFitsHalfALaptop` had Research's scroll view 2.5 points past the window.
  - The cause was Research's actions row, an `HStack` with a `Spacer`. At 720 points, 8 of its 9 buttons
    were cut to their icons: "Open in FITS Viewer" was 31 points of 147, "Remove File…" 27 of 100.
  - No test saw the cutting. The AX names stay whole, and `wordsCut` leaves buttons out, since many are
    icons by design.
  - **Fixed:** the row is a `FlowLayout`, as Search's detail has been since plan 55.
  - **New check:** `testResearchActionsAreAsWideAsWithRoom` compares each button at 720 with the same
    button at 1600. A button that is an icon by design passes; one cut to its icon fails. It failed before
    the fix and passes after. Tier 4 runs this comparison on every screen.
- **U3 — What an assistant can name is there.** After `navigate_to`, every target that `list_ui_targets`
  names for that screen is on screen (agent↔UI parity).
- **U4 — What the person sees, an assistant can find.** U3 the other way round. *Proposed and approved
  2026-12-15 (D13 (a)); done right after tier 2 (D14 (a)).*
  - **Where it came from.** The person, 2026-12-15: a smaller model, using Verbinal's tools, could not
    find the Saved Queries section. The person asked for an oracle rather than a fix: "we know the gap
    exist. Can the new oracle catch it?"
  - **Authority.**
    - `AGENTS.md`: "Everything a person can do in it, an agent can do too."
    - The person's rule: what the person can do in the UI, an assistant can do; a missing tool twin is a
      parity bug, and only a permission holds an assistant back.
    - Plan 27's hand tags (`Pointable.swift`): "the ids that stay the same across runs, languages and
      redesigns, for the elements tours and handouts name."
  - **The model.** It is made from what was written for people, apart from the tools:
    - `docs/manual/COVERAGE.md`, the manual's map of the screens, sheets, Settings sections and panels.
      Its row `Search — side panel` says "Recent searches and saved queries".
    - `docs/agent-ui-parity.md`, which pairs each control with the tool that does what it does.
  - **What is observed:** `list_apps`, `describe_app` for each area, `search_tools`, the screens
    `navigate_to` takes, and `list_ui_targets` on each screen.
  - **The law, in four parts.** For every section the manual names:
    - **(a)** Every area of `list_apps` leads to a screen `navigate_to` takes, and says where on it
      its section is.
    - **(b)** On that screen, `list_ui_targets` names the section by a stable id, in every state of
      its list (empty, one entry, many) and on every tab that shows it.
    - **(c)** A tool that does what a section's control does is in that section's area: `describe_app`
      for the area lists it.
    - **(d)** A walker that follows only words reaches the section. It starts from the section's name as
      the person reads it: its title on screen, its heading in the manual, or its words in
      `COVERAGE.md`. It may call `search_tools`, `list_apps`, `describe_app`, `navigate_to` and
      `list_ui_targets`. It follows only an area, tool, screen or target whose name or description holds
      every word of where it started (case and plural ignored), or that a reply it has read names. It
      must reach the section's id within 5 calls. It stands in for the weakest assistant.
  - **Histories.** Every screen and every tab; each list empty, with one entry and with many; panels
    folded and open; the walker's three starting points for each section.
  - **Its first case: Saved Queries.** U4 must fail on it before anything is fixed. If it passes, the
    oracle is blind. It fails each part today:
    - **(a)** `list_apps` has an area "Saved Queries" (`AIGuideCatalog`, id `queries`), and `navigate_to`
      has no screen for it. Its `search` screen is described as "CADC archive search form" alone.
    - **(b)** The section is a box in the Search screen's side panel (`SearchRootView.sidePanel`). It has
      no hand tag: only each saved query is a target (`pointableItem`). With none saved, all
      `list_ui_targets` shows is the text "No saved queries".
    - **(c)** `run_saved_query` does what each query's Run button does, and it is in the Search area
      (`AIGuideCatalog`), not in Saved Queries.
    - **(d)** No reply on the way says the section is in the Search screen's side panel. Only
      `run_saved_query`'s description says "side-panel Run", in the other area.
    - Recent Searches, in the same panel, looks the same. U4 will say which other sections do.
    - Saved Queries stays as it is until U4 fails on it. Then each section it names is fixed, and the
      fixes are the gap check's mutants: drop a tag, move a tool to another area.
  - **What it cannot say.**
    - (a)–(c) compare data, with no model: what they report is so. (b) needs the AX tests, which skip
      while the screen is locked.
    - (d) is a stand-in, not a smaller model: tests run no AI model. It says the words lead there, not
      that a given model follows them.
    - The proof with a real smaller model stays with the person's QA agents: a task in a QA handout, "find
      Saved Queries", run by a small model. Plan 93's meter (stashed) counts its calls.

### O5 — The numbers people read, and the wire (kit, fast with `swift test`)

- **Coordinates:**
  - `parseDMS(formatDMS(d))` is within half a unit of the last printed digit, for every d in [−90, 90];
  - the same for hours, including the wrap at 24h and −0°30′;
  - a pair from `searchPair` is read back by Search as the same position.
- **Velocity axis (plan 64):** radio and optical conventions round-trip, and the LSRK correction has the
  sign the reference gives.
- **WCS:** pixel → sky → pixel returns the pixel, across the projections we read.
- **MCP framing (`FrameCodec`):** for every list of payloads and every split of the stream into chunks,
  the decoder gives back the payloads in order.
  - **Design question for the person:** the code comment says "Skip empty lines", but the decoder yields an
    empty payload, and the bridge passes it on to the app. *Answered by D28 (a), under the person's goal.*

## Tiers (each one commit on the person's word, tests failing first)

- **Tier 0 — OracleKit.**
  - The generator, runner, shrinker, replay line, law registry and calibration helper.
  - Its own tests: a known-wrong function is caught, a failure shrinks to a few operations, and a printed
    replay line fails again with the same verdict.
  - **Done 2026-12-14** (record below), committed 75034079.
- **Tier 1 — O1, the sync.** *Done 2026-12-14, committed c7977f78: 21 findings, each a case of the
  oracle, all fixed; the six laws hold (record below).*
  1. Probes, and findings presented as classes of bugs, with their authority quoted.
  2. The laws, for the person to approve.
  3. The oracle.
  4. Each bug goes into the oracle before its fix.
  5. Calibrations and a reach history for each boundary.
- **Tier 2 — The gap check.** *Done 2026-12-15, committed 83b1b2eb; it runs on every oracle that owns code
  since tier 6 (records below).*
  - `scripts/oracle-gaps` (D2), run on O1's owned files.
  - Each surviving mutant is investigated: the histories, the observations or the comparison is improved,
    and the check runs again.
  - This is plan 63 tier 3, made concrete (D6).
- **Tier 2b — U4** (D14 (a)), before tier 3. *Done, committed 83b1b2eb; D25 (a) in d2e5cba8.*
- **Tier 3 — O2 and O3.** *Done, committed 0f574c95.*
- **Tier 4 — O4:** FlowLayout first, then U1–U3 in the AX tests (U4 is tier 2b). *Done, committed
  718ce794; U1 listed, U2 on screen and U3 ran on an unlocked screen later, and found P13.*
- **Tier 5 — O5.** *Done, committed 718ce794.*
- **Tier 6 — Keep it.** *Done, committed 718ce794.*
  - The agent guide (D5) and a line in `CONTRIBUTING.md`.
  - Each oracle records the laws it enforces and who decided them, so a later agent finds them when it
    changes that code.

## Tier 0 — what was built (2026-12-14)

- **`OracleKit`** in `shared/VerbinalKit/Sources/OracleKit`, a library only test targets link:
  - `OracleLaw`: the law, its authority and limits. Two laws in one file cannot share an id.
  - `Choices` and `SplitMix64`: every generated value comes from numbers below a bound, and 0 is the
    simplest.
  - `Gen`: ints (simplest first), bools, doubles (edges, −0, specials), text (odd cases), elements,
    weighted choices, lists, and `history`, where each step is generated from the state so far.
  - `Oracle.check`, `Oracle.require` and `Oracle.rejection`, and `Oracle.calibrate` for tests.
  - `Shrinker`: it drops runs of 1–8 choices, sets them to zero, lowers each one, and lowers repeated ones
    together. It keeps to the same failure: a check's name must not hold the values it saw.
  - `Oracle.evaluate`, and `Oracle.run(in:)` for tests: histories made by hand first, with what they must
    reach, then generated ones; a report and a replay line on failure.
  - `OracleConfig`: `ORACLE_SEED` (or `random`), `ORACLE_RUNS`, `ORACLE_REPLAY` with `ORACLE_LAW`, and
    `ORACLE_SHRINK`. Each law has a fixed seed from its id (FNV-1a), so CI runs the same histories every
    time and a red CI can always be replayed.
- **`OracleKitTests`**, 32 tests (0.08 s):
  - Expected values come from outside the code: Rosetta Code's SplitMix64 numbers for seed 1234567,
    FNV-1a's published values, and lengths and orders worked out by hand.
  - A sort that drops repeats shrinks to `[0, 0]`. The leaky store's bug shrinks to two steps.
  - A smaller history that fails another way is refused.
  - A replay of the printed seed gives the same smallest history.
- **Proved by hand**, with a failing law in a temporary test, since removed:
  - The printed `swift test` replay line, run as printed, replays history 1 of 1 with the same steps.
  - The same history replays through `xcodebuild test` with `TEST_RUNNER_ORACLE_LAW` and
    `TEST_RUNNER_ORACLE_REPLAY`. xcodebuild hands them to the test host.
- **Saboteurs on OracleKit itself** (a preview of tier 2): 9 mutants, all 9 killed.
  - They accepted any failure, recorded no choices, skipped the histories made by hand, ignored the
    replay, put negatives first, reported the first history instead of the smallest, dropped the repeats
    pass, checked lengths only, and dropped `TEST_RUNNER_` from the app's line.
  - Lesson for `oracle-gaps`: "did not compile" is read only from `file:line:col: error:` lines. A test's
    own failure text can say "cannot".
- **What the tests found in the harness while it was built:**
  - Plain values printed as `- 4`.
  - The shrinker could not drop a 3-choice step.
  - The shrinker's API let a caller read the choices before they were drawn. It now makes the choices
    itself, so that cannot happen.
- **One test's expected value was wrong, and was changed.** The leaky store was expected to shrink to
  exactly `[set 0 = 0, remove 1]`, but the shrinker promises a small history, not the smallest. Getting
  from `[set 1 = 0, remove 0]` to that list takes two choices changed at once. The test now checks what
  its name claims: two steps, the simplest value, and the keys 0 and 1.
- **Wired in:**
  - `project.yml` gives `VerbinalTests` the `OracleKit` product, and the app's test bundle builds with no
    warnings.
  - The kit and its tests build for the iOS Simulator (CI's kit step).
  - The kit's suites pass: 617 (1 skip, plan 63 D2), 74 and 32.
- **D4, time:** OracleKit's own suite takes 0.08 s. Each law's cost is measured when it is written,
  starting with the sync in tier 1.

## Tier 1 — what the probes found (2026-12-14)

Three probes on the real `StorageSync`: two fake Macs on one fake VOSpace, with scripted races
(`VerbinalTests/SyncProbeTests.swift`). They are kept out of git until the oracle holds what they found.

**F1 — A second conflict on an item drops the first one's waiting value.**
- *Class:* possible bug.
- *Authority:* decided 1, "This Mac's value waits as a conflict, shown to the person until they choose."
- The history:
  - Mac A sets the text to "from A", Mac B to "from B". B reaches storage first.
  - A conflict waits on A, and A holds "from B", as decided.
  - Before the person chose, both changed the rating: 4 on A, 5 on B. A conflict on the rating.
- The rating's conflict replaced the text's. "from A" is on no Mac, not in storage, in no conflict.
- *Cause:* `StorageSync.sync(_:declared:)`: "an item's conflict found again replaces the one before".
  The match is by the conflict's id, kind/file, whatever fields it holds.

**F2 — A write landing just after this Mac's read-back is lost.**
- *Class:* possible bug (cause 2); inconsistency (cause 1, D9).
- *Authority:* "Writing, checked", step 4: "this device sees R at n+1 with a hash that is not its own.
  That is a sibling … Nothing is lost without a conflict to show."
- The history:
  - A sets the rating to 4, B to 5: files of the same size.
  - A writes and reads its write back. Then B's write lands over A's, and A's sync ends.
  - Each Mac syncs twice. A holds 4, B and storage hold 5, and no conflict says so.
  - A then changes the text. Storage holds "later" and 4: B's 5 is gone, with no conflict.
- *Cause 1:* the sync cannot tell two writes of one size apart.
  - `known(listed:seen:written:)` takes a file of the size this sync wrote as its own write, so A never
    reads B's write. Its comment names the hole: another device's write over this sync's is still to
    come only with "another size".
  - `Stamp ==` takes two writes in one second at one size as one (2026-10-16, against refetching
    every item at each launch).
- *Cause 2:* the checked write's read before compares `rev` only.
  - B's write is `rev` n+1, as A's base is.
  - A writes over it, though its device and hash are not A's: the sibling of step 4, unseen.

**F3 — "Keep This Mac's" after a newer edit keeps the older value.**
- *Class:* design question; no plan decides it (D8).
- The history:
  - A conflict on the text: "from A" waits.
  - The person edits the text again on A, "newer on A", then chooses Keep This Mac's.
- A and storage hold "from A". "newer on A" is gone, and nothing showed it.

### The laws — approved by the person, 2026-12-14

They are checked at the end of a history, once nobody edits and the Macs have synced in turn until a
round of syncs writes nothing (first "every Mac has synced twice": F14 below). Writes land in the
middle of other syncs; VOSpace has no "write only if unchanged", so the laws ask for the end, not every
moment.

- **S1 — Nothing is lost.**
  - Every value the person entered on a Mac ends in one of three ways:
    - it is in storage;
    - a value entered later, on a Mac that had it, replaced it;
    - it waits in a conflict shown on that Mac.
  - A removal ends with no item in storage, or waits as a removal notice on a Mac, as decided 3 shows
    it. (Added in the oracle; first "ends in storage", which called a removal whose mark was then
    deleted lost.)
  - *Authority:* "Writing, checked", step 4; decided 1.
  - F1 and F2 break it; F3 depends on D8.
- **S2 — The Macs agree.**
  - Every Mac's item is storage's. A value waiting in a conflict is in the conflict, not the item.
  - *Authority:* plan 45's table ("unchanged | B | changed: taken").
  - F2 breaks it.
- **S3 — No false conflict.** A conflict names exactly the fields two Macs changed differently from
  their common base. *Authority:* decided 1 and 2.
- **S4 — A change beats a removal,** and the list says the other Mac removed it. *Authority:* decided 3.
- **S5 — Never a clock.** Shifting one Mac's clock by any amount changes no outcome. *Authority:* "Why
  the clock goes".
- **S6 — Verbinal never deletes a file in storage.** *Authority:* the table's last row.
- **S7 — A choice is final** (added 2026-12-15, D15 (a)). Once the person chooses on a conflict, that
  conflict is not shown again on that Mac: not after a sync, not after a relaunch. A change made after
  the choice can make a new one. *Authority:* decided 1, "shown to the person until they choose"; the
  conflicts are "kept on this Mac with the sync's state".
- **Limits:**
  - S3: a conflict found in a sync that read the item as 1.4.3 wrote it, without write counts, is
    1.4.3's (D18 (a)).
  - S3, D19: a Mac that never had the revision a written-back copy was made from may ask. D21: a clear and
    a change of a note are one conflict on the whole note. D22: a conflict whose search passes a revision
    1.4.3 wrote may be asked.
  - One collection a history: Research's notes, or a record kind's records (D16); two or three Macs.
  - VOSpace answers every call, and a write is whole. Failures and partial writes come later.
- **After approval:**
  - The oracle comes first: a model of each field per Mac and in storage, and generated histories.
  - F1–F3 are kept as its constructed cases, and it is calibrated.
  - It must fail on F1 and F2 before their fixes. Each fix is its own commit.

## Tier 1 — what the oracle found, and the fixes (2026-12-14)

The oracle is `VerbinalTests/SyncOracleTests.swift`: the six laws, a model of what the person typed
and had in hand, and the real `StorageSync` on two or three fake Macs and one fake VOSpace. Histories
mix edits, removals, syncs, races of two Macs in a chosen order of storage calls, relaunches, choices,
waits and files deleted in storage. It runs 200 histories a law in CI (D4), in about 50 s.

**Every finding is a constructed case** that reaches its situation. Each was run against this branch
and against HEAD's sync code (75034079): it breaks its law at HEAD (a bug in 1.4.3's sync), or it came
from tier 1's own code on the way and guards its fix.

| | What happened | Law | At HEAD | The fix |
|---|---|---|---|---|
| F1 | A second conflict on an item replaced the first: its waiting value lost | S1 | breaks S1 | Rows of an item merge by field |
| F2 | A same-size write after this Mac's read-back, unseen | S1, S2 | F2c breaks S1 | The write before compares revision and hash; this Mac's write's stamp is listed before its read-back (D9). F2a, F2b: the same race in today's order of calls; F2c: in the order that found it |
| F3 | Keep This Mac's after a newer edit kept the older value | S1 | breaks S1 | D8 (a) |
| F4 | A deleted file written again, the same content: the base lost | S3 | breaks S3 | A revision saying what this Mac wrote counts as its write standing |
| F5 | Removed here, its file gone: B wrote it again | S1, S4 | breaks both | The removal is written as a mark |
| F6 | Two writes of one size within a second, taken as one | S2 | breaks S2 | Stamps to the millisecond (D9 (a)) |
| F7 | Two writes on top of a Mac's own before it synced: a false conflict | S3 | breaks S3 | Revisions count each Mac's writes (D10) |
| F8 | A removal whose mark was deleted came back, unasked | S1, S4 | breaks both | The Mac keeps knowing it removed it, and writes the removal again |
| F9 | A removal notice took the place of a field choice on the item | S1 | breaks S1 | Removal notices are their own rows; a choice waiting counts as a change here |
| F10 | A removal, its file deleted, then a change: no notice | S1, S4 | breaks both | The removal is known by the base the Mac had |
| F11 | An older copy written back after a delete | S1 | holds | Guards the merge's base below; found by reasoning on tier 1's code |
| F12 | An older copy written back over two writes: a false conflict | S3 | breaks S3 | The merge's base is what both sides were made from, from the Mac's last 4 revisions |
| F13 | The same, over an imported value: a Mac that typed nothing was asked | S3 | holds | A value taken from another Mac's write, changed there too, is taken from there; that Mac asks |
| F14 | Three quiet rounds, not two (C removes; B, with a choice waiting, keeps it; A sees it next round) | S2 | — | None: the model's mistake. S2's words changed (D11) |
| F15 | Typed over an import, the file deleted: asked about a value typed after it | S3 | breaks S3 | A write that took another Mac's writes whole says it holds them |
| F16 | A change over a removal was written whole: the remover's last change undone | S3 | holds | The change goes onto what was removed, field by field |
| F17 | A merge's write overwritten: merged from its parent, an import claimed as this Mac's | S3 | breaks S3 | The base comes from the line of revisions, not the parent |
| F18 | Keep the Other's on an item removed here since: nothing to keep | S1 | breaks S1 | Such rows are not listed, and go at the next sync |
| F19 | Two deletes; a Mac read both lines and took one for the other's base | S1 | holds | The base must be of both sides' lines |
| F20 | A revision read again lost the revisions before it | S3 | holds | The same revision read again keeps them |
| F21 | Removed here, changed twice there: the removal lost, no notice | S1, S4 | breaks both | The removal is known by the base the Mac had (with F10) |

So 15 of the 21 are bugs in the released sync: F1–F10 (F2 by F2c), F12, F15, F17, F18 and F21. Eight of
them lose what the person typed or removed with no notice: F1, F2, F3 and F9 lose a value; F5, F8,
F10 and F21 undo a removal. The rest ask the person about a value typed after the other (S3), or
leave the Macs apart (F6).

**What changed in what is stored** (D10):
- **Each item's revision** gains `writes`, by installation id: how many of each Mac's writes it was made
  from. 1.4.3 builds read it as a field they do not know, carry it back unchanged, and its content
  hash leaves it out. A revision without it (an older build's) is decided by plan 45's rule, as before.
- **The state file** keeps, per item, its revision's `writes` and the last 4 revisions with their
  content (`earlier`); both optional. Past 4, or with no counts, the merge has no base and the person is
  asked where the two sides differ: no value is lost.
- **Stamps** gain `modifiedMilliseconds`; stamps saved before keep the 1-second rule (D9).
- **Removal notices' ids** end in `:removed`. The id is computed, so rows saved before take it.

**Tests changed, and why** (only where proven wrong):
- **S1's removal rule** — a file deleted after a removal ended with nothing anywhere, which the check
  called lost. A removal now also stands with no file.
- **S2's quiet phase** — F14: under decided 3 a write answers another, and an earlier Mac in the
  round sees it only in the next. The Macs sync until a round writes nothing, at most 8; never
  settling breaks S2.
- **F2's order of calls** — a write now lists the folder before its read-back. Its reach check guards
  it.
- **`StorageSettingsOnScreenTests`** — the removal row's targets carry the new id.
- **`SyncConflictsTests.testAWaitingConflictIsNamedAsItsItemReadsNow`** — it kept a conflict listed
  after its item was removed here, with the words it was found with. F18 showed its choices did
  nothing; such a row is no longer listed. Its checks of the title as the item reads now stand.

**Also:** `CollectionSync` moved out of `CollectionKind.swift` into its own file: the guardrail's
600-line budget.

**Campaigns:** each law also ran 800–1500 histories from five other seeds; the last sweep, four
seeds of 800, found F20, and holds since.

## Tier 2 — the gap check (started 2026-12-15)

**Decided (2026-12-15):** "then start tier 2" (the person), after tier 1 was committed (c7977f78).

`scripts/oracle-gaps <oracle>` (D2 (a)):
- **What it owns.** Each oracle names the code it owns, with its tests. For the sync:
  - whole files: `CollectionKind`, `CollectionSync`, `SyncRevision` and `SyncMerge`;
  - regions of others: `StorageSync`'s `known`, `resolve`, the sync of one kind and the conflicts'
    listing; `StorageRemote`'s stamps and the remote that notes writes.
  - The real VOSpace client, pausing, progress and the manifest are not the sync oracle's: its fake
    storage stands in for the first, and its laws say nothing of the others.
  - Lines that only report — the log's causes and words, progress, pausing — are left out for the same
    reason.
- **The mutants.** One change each:
  - comparisons flipped (`==`/`!=`, `<`/`>=`, `>`/`<=`) or moved by one (`<`/`<=`, `>`/`>=`);
  - `&&`/`||` swapped; a `!` dropped; `true`/`false` swapped; `min`/`max` swapped; `+ 1` made `+ 0`;
  - `mine` and `theirs` swapped on a line;
  - an `if` or `guard` negated; a one-line statement dropped.
  - A sample is drawn from each kind in turn, from a seed, so a rare kind is not crowded out. `--list`
    gives every candidate with an id; `--ids` runs chosen ones again.
- **Where it runs.** A git worktree outside the repository: HEAD, with this working tree's changes copied
  in, so a case just written to kill a survivor is in it. It has its own build folder and a copy of the
  packages the main build fetched. This working tree and its build are never touched, and the worktree
  goes when it ends. A mutant is never committed.
- **Verdicts.** First the oracle runs unchanged and must pass. Then each mutant is killed (a law
  failed: which), survived, not compiled, or timed out. `summary.md` lists each survivor with its diff.
- **A survivor** is investigated: the histories, what is observed or the comparison is improved, and it
  runs again by its id. One that cannot change what any law observes is written down here as equivalent,
  with why.
- **What it leaves out of the sync's code:** the manifest's `declaredWhenFound` and Export All's
  `exported()` (another feature's), and the lines that only report.

**The first sample** (seed 95, 40 of 334 candidates, 200 histories a law): 37 compiled; the oracle
killed 21 and 16 survived. Each survivor:

| Mutant | Where, and the change | What it was | What was done |
|---|---|---|---|
| M009 | `CollectionKind`, the imported-fields rebase: `whole = false` → `true` | A gap in the histories: no history had a Mac write a value of its own beside an import an older copy changed | G1 |
| M030 | `StorageSync.resolve`: an item's rows cleared, `&&` → `\|\|` | A gap: reached only with 1,000 histories a law, which shrank it | G2 |
| M017 | `CollectionKind.write`, this Mac's count: `max` → `min` | A gap: two writes, a delete and an older copy | G3 |
| M037 | `SyncBase.writesOf`: `max` → `min` | The same | G3 |
| M010 | The F8 branch's fallback for revisions without counts: `&&` → `\|\|` | A gap: no history started from data 1.4.3 left. With the 1.4.3 update it still survives: only a Mac that received a removal made on 1.4.3 reaches that line, and the Mac that made it is told by its own write's parent first. No law may see it | The 1.4.3 update (below); G5 covers a 1.4.3 removal written over. Open |
| M022 | `CollectionSync.item`: `from`'s fields kept, `&&` → `\|\|`: a cleared field comes back from the copy it was made from | A gap in the oracle's world: it never clears a note. (First written as "the record kinds": wrong, as a record's fields are inside its `record`, which a merge gives whole; see D20) | D20 |
| M031 | `StorageSync.resolve`: the state not saved after a choice | A gap in the laws: after a relaunch, the choice is asked again, and no law says a choice is final | D15 |
| M001 | `declaredWhenFound` | The manifest's, not the sync's | Left out of its code |
| M013 | `exported()`: `<` → `<=` | Export All's | Left out of its code |
| M005, M006 | The conflicts sorted by id: `<` → `<=`, `>=` | Equivalent: the ids are unique, and no law reads the list's order | — |
| M008 | "It stood": `within == true` → `== false` | Equivalent: that branch only clears the base's own flags, which nothing after it reads. The clause could go | — |
| M023 | `CollectionSync.item`: `!fields` → `fields` | Equivalent: `from` is never a removed item on any path, and the revision's fields it would carry are written over at the write | — |
| M032 | `StorageSync`: `sent > 0` → `>= 0` | Equivalent: the folder listed once more | — |
| M036 | `SyncBase.removed`'s default: `false` → `true` | Unreachable: only a base kept as a bare hash takes it, which no release wrote (1.4.0 had no sync; 1.4.1 kept revisions) | — |
| M038 | `Choice`: `case mine, theirs` reordered | Equivalent: stored by name | — |

**The 1.4.3 update.** A quarter of the generated histories start from what 1.4.3 left, and every Mac then
updates: after the setup, or between two steps. Storage's revisions lose their write counts; each Mac's
state loses its counts and earlier revisions, its stamps go back to whole seconds, and its items lose the
counts they kept. It found two bugs in this branch's sync:

| | What it broke | Found | The fix |
|---|---|---|---|
| G4 | S3. Synced by 1.4.3: B writes, then C on top. A, whose last write was its own, cannot tell what is there was made from it, and asks about every field that differs, having typed none. The first sync after the update, on any item two others wrote since this Mac's last write | The 1.4.3 start; shrunk to 2 steps | The first counted write made from a 1.4.3 revision carries an entry for it in `writes`: `~<rev>.<hash, 16 characters>`. A Mac whose base is that revision finds its entry; where it is not there, the old rule decides, as before |
| G6 | S3, the same, one revision further: on 1.4.3, A wrote over B's write; after the update A writes again, and B is two writes behind | The update between steps; shrunk to 4 steps | That write also carries the entry of the revision the 1.4.3 one says it was made from |

Each fails on the code without its fix and passes with it. **Stored format:** `writes` may now hold these
entries beside the devices' counts. Builds before carry `writes` unchanged, and `imported` reads only this
Mac's own count, so they are passed over. A Mac asleep through two or more 1.4.3 writes before the update
is still decided by plan 45's rule, as 1.4.3 decided it.

**Campaigns** (seeds 0x95a1 and 0x95b2, 1,000 histories a law). The first runs failed on the oracle's own
emulation: it gave each Mac's stamps the new sizes, even a stamp of an older file the Mac never saw, and
the Mac took the file for one it had. Now a stamp of the file as it was is of the file as it is, and the
rest stay as 1.4.3 kept them. Then both campaigns still fail, in histories with the update only, on two
classes of 1.4.3's own bugs that last past it:

- **S3, plan 45's limits on uncounted writes.** A Mac's last write was its own; two writes on 1.4.3 came
  after it. Nothing in storage says what they were made from, as nothing counted them: after the update,
  the Mac asks about every field that differs, as 1.4.3 itself asked (F7's class). No code can know
  better from that data. D18.
- **S2, D9 through 1.4.3's stamps.** A stamp 1.4.3 kept has whole seconds. A write of the same size in the
  same second stays unseen, and the Mac keeps the older item until the file changes again. A Mac can know
  better: it reads once each file whose stamp 1.4.3 kept. D17.

**After:** the oracle kills M009, M030, M017 and M037. Of the first sample's 37: 25 killed, 9 equivalent or
another feature's, M010 open, and 2 wait for D15 and D16. The default run passes; the campaigns pass only
once D17 and D18 are settled.

**D15–D18 done (2026-12-15):**
- **D18:** S3's limits say it: a conflict found in a sync that read the item as 1.4.3 wrote it is 1.4.3's.
  The fake storage notes each read of a revision without counts; such a conflict is reached ("a conflict
  on 1.4.3's writes") and not judged.
- **D17:** `StorageSync` reads a kind's item when its kept stamp is to the second (`Stamp.toTheSecond`: not
  exact, and dated), and keeps the listing's exact stamp after; the manifest the same. **G7** (a write of the
  same size in the second of a 1.4.3 stamp) fails without it and passes with it.
- **D15:** **S7 — A choice is final.** "Once the person chooses on a conflict, that conflict is not shown
  again on that Mac: not after a sync, not after a relaunch. A change made after the choice can make a new
  one." The oracle records each conflict chosen and each shown, by an identity the same each time: a
  field's by its two values, each typed once; a removal notice's by the removal it tells of. Calibrated
  with a choice shown again; **G8** (a choice, then a relaunch).
- **G9 — the parent of a merged write**, found by campaign 0x95a1 with D17 and D18 in. A write made from
  storage's revision named this Mac's older base as its parent. Where counts cannot tell (1.4.3's data),
  a Mac falls back to that parent: B merged from a base older than what it was made from, so A's rating,
  which B had only taken, looked typed on B, and B was asked about it (S3). 1.4.3's own rule had the same
  parent. **Fixed:** a write's parent is the revision it was made from, or with nothing there, the base
  this Mac had. G9 fails without it and passes with it.
- **M031 is killed** by S7 with G8 (and S3). Campaign 0x95b2 passes all seven laws over 1,000 histories.
- **G10 — a base this Mac never had** (campaign 0x95a1, S3; not 1.4.3's data). C writes a rating; B writes
  a text on top; A takes B's, never having had C's. The file is deleted, A types a new rating, and C writes
  its own older copy back. C's copy was made from C's first write, which A never had; A's line holds B's
  write and the item as it was made. A merges from the latest it had that C's copy was made from, the item
  as made, and asks about its own rating against C's, typed before it. Nothing A has holds the content of
  C's first write. D19.

## Tier 2b — U4, what it found and the fixes (2026-12-15)

`VerbinalTests/FindabilityOracleTests.swift`: the model (`ManualModel`), the walker and the checks
(`U4Checks`, pure), the oracle (two tests) and a calibration test that gives each check a wrong answer.

**How the approved words were read.** No law changed. Each reading is the narrower one where the words
allow two:

- **A section** is a bold name opening a list item under the heading `COVERAGE.md` gives a screen's
  interaction area, **which that heading carries**, and which is not the screen's own name. "Saved
  Queries" and "Recent Searches" are sections: "Recent searches and saved queries" carries them. A
  field or a control is not one: "Radius" and "Execute" are named under headings that do not carry
  them. The first build took every bold name and reported 58 failures, nearly all fields and
  buttons. That was the model's error, not the app's.
- **(a) "says where on it its section is"**: the area's summary, place and tools name the screen
  (`navigate_to search`, "the Search screen" or `` `search` ``) and hold every word of its
  `COVERAGE.md` row ("Search — side panel").
- **(c)**: the tools whose names hold the section's name, and those the parity table pairs with it in
  the section's own part of the table (`## Search — side panel`).
- **(d), within 5 calls**: at most three reads (`search_tools`, `list_apps`, `describe_app`), then
  `navigate_to`, then `list_ui_targets`. That last call uses `kind: all`, because its description
  says that adds areas, and a section is an area. The walker does not scroll, so it follows only what
  is in sight. (b) counts what is scrolled away, as `includeScrolled` lists it.
- **Histories**: the Search screen on each of its three tabs (the side panel is on every one), with
  each list empty, with one entry and with three. The panel does not fold. The stores are files of
  the test's own, removed after; `AppState(searchModel:)` exists for that.

**A correction to D14.** It said (a), (c) and (d) need no window. (b) and (d)'s last call read
`list_ui_targets`, whose tags only a live window has: there is no static list of them. They run in a
hosted window, as the AX tests do (`HostedContentView`), and skip while the screen is locked.

**Before any fix, U4 failed on Saved Queries**, as the plan said it must:

- **(a)**: the Saved Queries area said "Save, recall, and edit reusable ADQL queries.", and no screen.
- **(b)**: no hand tag named it, on any tab, with its list empty, with one entry or with three.
  Recent Searches failed the same way.
- **(c)**: `run_saved_query` and `load_saved_search` were in the Search area.
- **(d)**: otherwise than the plan foresaw. The walker did reach the Search screen: `search_tools
  "Saved Queries"` hits `run_saved_query`, whose area (Search) names the screen. It failed at its last
  call: `list_ui_targets` showed nothing to follow.

**The fixes:**

- **The tags**: `search.sidePanel.savedQueries` and `search.sidePanel.recentSearches`
  (`pointableArea`, labelled with the box's title). The id carries the place, so the walker gets
  there from "Search — side panel" too.
- **The areas**: `run_saved_query` and `load_saved_search` are in Saved Queries. `load_saved_search`
  also loads a recent search; `load_recent_search` does that in Search.
- **The place.** The catalogue's categories have a `place`, for the tools only: `list_apps` and
  `describe_app` carry it on the area. Search's names the side panel with Recent Searches and Saved
  Queries; Saved Queries' says it is that box. The tile's summary is unchanged. A first try put the
  place in the summary, but the tile shows two lines of caption, cut with "…", in two languages, and
  the summary's comment says it is the tile's copy alone.
- **What the first fix showed.** From the manual's heading, "Recent searches and saved queries", the
  walker reached the screen and then could not tell which target was Recent Searches. No target holds
  every word of a heading that names two sections, and no reply it had read named Recent Searches.
  Search's place names it now.

After the fixes U4 holds: 2 sections; 10 checks without a window; 9 window states (3 tabs × 3 list
sizes), each checked for both sections from each of their 3 starting points.

**The gap check, now for U4 too.** `oracle-gaps` has a `u4` oracle. What U4 owns is data, so its
mutants are of three data kinds, the plan's "drop a tag, move a tool to another area", and a place
dropped: `untag`, `area` (a Saved Queries tool moved to Search) and `unplace`. 12 mutants.
The first run killed 11 of the 12. **M007 survived:** `save_query` moved to Search. The oracle read the
parity table's `list/get/save/update/delete_saved_query` literally, as `save_saved_query`, which is no
tool. Now each verb takes the first tool its suffix names (`ManualModel.expanded`, calibrated). The
rerun killed M007: **12 of 12**.

**What it cannot say.**

- (Before D24.) Only the sections the manual names under a heading that carries them: two today, both
  in the Search screen's side panel. Other screens' boxes, lists and panels are named under headings that do not
  carry them ("Marks", "The plot"), or not at all. D24 is how to widen it.
- Settings sections and sheets: `navigate_to` takes neither, and the law's (a) is about its screens.
- Tabs only where the model knows them: the Search screen's.
- The walker's words are its rules: "every word, case and plural ignored", read as written. A smarter
  assistant finds more, and a weaker one may find less.

## Tier 2b, D24 (a) — the Sections table: what U4 found, and the fixes (2026-12-15)

**The model.** `docs/manual/COVERAGE.md` has a `## Sections` table: every titled box, list and panel a
screen shows, 21 rows on 9 screens. Each row gives the section's hand tag, its title (an
`Localizable.xcstrings` key: a semantic key is read by its English), its chapter and the heading that
describes it. The screen is the Screens row with that chapter; the parity tools, the interaction-area
row with that chapter and heading; the place, the tag's components but the last. A survey of each
screen's titled regions found them. Storage, Home and Remote Analysis show none as they open.

- `scripts/manual-coverage.py` (CI) checks each row as it checks the others: the title is a key, named
  in the chapter's English and French under that heading. It also checks that the tag is in the app's
  code: a row cannot name a tag nobody wrote.
- The manual did not name the Cube and Spec viewers' **RECENTLY OPENED**; their chapters do now, in
  English and French.
- U4 reads the table, and starts each walk from the section's title, its heading and its tag.
- Its states: the Search screen as before (3 tabs × 0, 1 and 3 entries). Each viewer with 1 and 3
  recent files: with none it shows no list. Remote Compute with an image chosen: before that it shows
  its setup, and no Runs. The rest as they open, signed in where the screen needs it. Every store is
  the test's own. The test seams: `FITSTabHostModel.recentFiles`, `AppState(specViewer:)`,
  `AppState(aiComputeSettings:)` and `HostedContentView`'s `includeScrolled`.

**Before any fix, U4 failed on 19 of the 21 sections** (only Saved Queries and Recent Searches held):

- **(b)**, no tag: Downloads, the three RECENTLY OPENED, all six of the portal's (its three cards,
  Active Sessions, Canfar Images, Recent Launches), Runs, TEMPLATES, MY WORKFLOWS and My Guides.
  Additional Constraints had a tag, labelled "Collection, instrument and filter lists": not its title.
- **(a)**: the Downloads and Storage areas named no screen, so neither said its section was on
  Research or on the portal.
- **(d)**: for 13 of the 14 untagged sections (all but Runs), no words led to the screen. From "The
  search form", the walker reached the Search screen and could not tell which target was Observation,
  Spatial, Temporal or Spectral.

**Four errors of the oracle's own,** found reading those failures, each corrected and calibrated with a
wrong answer. They were the oracle's errors, not the app's:

- **(b) passed what was not the section.** It took any tagged element whose name or id held the
  section's words: "Refresh storage" passed for the Storage card. Now (b) wants the table's tag, on an
  element that says the section's title. The Storage and Batch Jobs cards then failed as well: two
  false passes gone.
- **(c) read a one-word name as a tool's.** "Downloads" took Storage's `download_vospace_file` and
  `download_from_vospace` as the Downloads list's controls, and "Storage" took every `*_storage` tool.
  A name of one word says too little, so it takes only the parity tools.
- **(d) took only the shortest walk.** It went to the screen by the fewest calls, then asked if what it
  had read named the target. The law says within 5 calls: a walk that reads one reply more, and so
  knows which target is the section, keeps to it. The walker now reads on, inside the same calls,
  until what it read names the section. A reply names it by its title's words in order, not anywhere
  in a sentence.
- **(b) refused what is in a list's row.** A sidebar draws a section's header as a row, so Workflows'
  TEMPLATES and MY WORKFLOWS are inside one. Now the element with the section's own tag counts wherever
  it is. A row is still not a section: its id is derived, not a tag.

**The fixes:**

- **The tags** (`pointableArea`, labelled with the title): Downloads, the portal's three cards and three
  lists, Runs, My Guides. RECENTLY OPENED is one view for the three viewers: each passes it its own tag
  (`fits.recentlyOpened`, `cube.recentlyOpened`, `spec.recentlyOpened`). Workflows tags its two
  sections' headers.
- **Additional Constraints**: its label is "Additional Constraints: collection, instrument and filter
  lists" (French: "Contraintes supplémentaires : listes des collections, instruments et filtres"). The
  old key went with it: nothing else used it.
- **The places**, for the tools only, as Saved Queries' was. Search's names the form's five boxes. The
  others say each area's screen and what on it is theirs: Research, Downloads, FITS, Spec Viewer, Cube
  Viewer, Storage (and the portal's Storage card), Sessions (Platform Load, Active Sessions, Recent
  Launches), Headless (Batch Jobs), Image Discovery (Canfar Images), AI Compute (Runs), Agent Control
  (My Guides), Workflows. Remote Analysis has none: no section of the table is on its screen, and a
  place no case asks for is not a fix. (A first version had one; the gap check showed nothing held it.)

After the fixes U4 holds: 3 of 3.

**The gap check's baseline then failed, on the oracle's error.** In the gap check's worktree, Remote
Compute opened without its Runs list. The test took that screen's state from the test host's standard
defaults, so whether Runs showed depended on the Mac it ran on. Now it chooses an image in defaults of
its own (`AppState(aiComputeSettings:)`).

**The gap check, over the table.** The `u4` oracle owns each section's tag line too: 41 mutants
(19 tags dropped, 14 places and `ToolMapTools`' place dropped, 7 Saved Queries tools moved).

- **Its first try counted skips as survivals.** The screen locked partway, so the window test skipped
  and every untag mutant after that seemed to survive, the two it had killed before among them. That was
  the script's error. A run whose tests skipped now gets its own verdict, `skipped`, which is neither
  killed nor survived, and the summary gives the ids to run again. A baseline that skips stops the check.
- **Killed: 35 of 41.** The 16 that skipped were run again by id, with the screen open: all killed.
  Every tag dropped, every tool moved and `ToolMapTools`' place are killed, and so are the places of Saved
  Queries, Downloads, FITS, Spec Viewer, Cube Viewer, Storage, Agent Control and Workflows.
- **Survived: 6, the places of Search, Research, Sessions, Headless, Image Discovery and AI Compute.**
  A throwaway probe dropped each one alone and walked every section from every start: 441 of 441
  walks still reach their section. The walker goes to a screen that any reply names, and other
  places name the same screens. Under the law's words those are equivalent mutants. Whether the words
  should be tighter is D25.
- Remote Analysis's place survived the first run, and no case asked for it, so it went (above).

**The iOS build, broken by U4's seam.** iOS builds `AppState` without Search, so `searchModel:` in
its init did not compile there. That came from tier 2b's first U4 work. Now the parameter's type is
`AppState.SearchModelSeam`: `SearchFormModel` on the Mac and `Never` on iOS, which has no Search. The
iOS app and its tests build, with no warnings.

**The full suite, and AppState's size.** Its first run had one failure:
`CodeQualityGuardrailTests.testFilesKeepToTheirBudget`. The seams made `AppState.swift` 749 lines,
over its ceiling of 737 (736 at HEAD). The rule says split it, so the ceiling stays. The language's
`locale` and `relaunch()` moved to `AppState+Localization.swift`, a job of their own. They use nothing
private; the preference and its writing stay. `AppState.swift` is 727 lines.

**What it cannot say:**

- Only the states it models. A section that shows only with a file, a cube, a spectrum or a project
  open is not in the table ("Marks", "The plot"). Neither is one that shows only after an action.
- Settings sections and sheets, as before.
- The table is the person's to keep: a new titled box is found only once it is a row. `manual-coverage.py`
  holds each row to the code and the manual, not the screens to the table.

## Tier 2b, D25 (a) — the walker follows a screen only from a line tied to it (2026-12-15)

- **The law's words now (D25 (a)).** (d)'s walker follows a screen from a reply only by one line of it, one
  area or one tool, that names the screen and holds every word of the start or the section's title. A
  screen whose own `navigate_to` description holds the start stays as it was.
- **Oracle first.** A calibration in `testU4ChecksRejectWrongAnswers`: Saved Queries' own area names no
  screen; Recent Searches' place names the Search screen and says nothing of Saved Queries. The walker
  went to the Search screen on that line, from the title and from the tag. It failed before the change,
  and passes after: no walk then. With "under Saved Queries" in that place, the walk is `list_apps`,
  `navigate_to search`.
- **The change:** `U4Checks.leads(to:from:in:_:)`, used by `walk`. U4 holds: 3 of 3, every section of the
  table reached. No place needed to change.
- **The gap check** on the six survivors of D24 (`gaps-u4-d25`): 4 killed (search, sessions, headless,
  discovery). Two survive, each equivalent by D25's words:
  - **research's place** (`AIGuideCatalog.swift:47`): its area's title, "Research & Notes", holds no
    section's name, so it has no section of its own. Research's Downloads is reached by the Downloads
    area's place, which names the Research screen and Downloads on one line.
  - **compute's place** (`:76`): `navigate_to` says of `remoteCompute` "the compute session, its runs":
    the screen's own description holds "Runs", which D25 (a) keeps.
- **U4's gap check now:** 39 of 41 killed, 2 equivalent.

## Tier 3 — O2 and O3: what they found, and the fixes (2026-12-15)

- **The laws.** As written under O2 and O3 above, taken under the person's goal as every decision before
  them was. The person may reverse any of it.
  - **O2 G1:** a call applies at once exactly when its kind is allowed. Its kind is what it does: a
    removal is "Remove what an assistant made" only when an assistant made all it removes and the person
    has not made it since. What every assistant is told always waits.
  - **O2 G2**, in two halves (D26):
    - **removals:** a call of a kind that adds or changes removes nothing that was there;
    - **files:** a "Files on this Mac" call makes new files, never over one.
  - **O2 G3:** a proposal applies at most once — approved twice, at once or one after the other, after
    it is withdrawn, rejected or expired, or after a relaunch.
  - **O3:** every edit lands in the project it was made in. Once things are quiet, each project holds,
    where it is kept, the files the person had open in it when they left it and the notes they typed in
    it last (D27). A project opened shows what it holds.
- **The oracles.**
  - `GateOracleTests`: G1, G2's removals and G3. The gate world is the real `AppState` and router, with
    proposals in memory, permissions in a defaults suite of its own, and images and saved queries that
    persist nowhere. G3 drives `AgentsService` with an applier that counts.
  - `NewFilesOracleTests`: G2's files, by each way a tool writes into the download folder. Those ways are
    the session log's applier, `FigureExport`, `SpecExport.toDownloads`, `DownloadsFolder.move` (downloads,
    cutouts, storage files, the search's results) and the research bundle.
  - `ProjectSaveOracleTests`: O3, on the real session, store and Mac place, with storage that can be slow
    or down.
  - Each has calibrations, and a hand-made case for each finding.
- **Seams for them:** `AgentsService(defaults:)`, `AppState(agents:)`, `wireAssistantMade(_:)`,
  `SpecProjectSession.saveDelay`. `AgentsService.autoApplyHook()` is in `AgentsService+Gate.swift` (the
  file's ceiling).
- **What they found.** Each one first as a case that failed, then fixed:
  - **P1 — an assistant's add of what the person had made it the assistant's.** An add left unchanged
    (the person's image), a save or download of an observation the person keeps in Research, a cutout of
    it: each was written down as made by an assistant. Its removal then applied at once under the
    defaults, as "Remove what an assistant made". The appliers now say what they found
    (`AutoAppliedAck.Extra.found`), and `AssistantMade.made(by:)` leaves it out.
  - **P2 — made by an assistant, then made again by the person, it stayed the assistant's.** An image the
    person removed and added again; a file or folder in storage the person uploaded or made over one an
    assistant had made. `UserImageStore.onAdded` and `VOSpaceBrowserService.madeNotification` now forget
    it when the person makes it.
  - **P3 — an edit in the 0.8 s before leaving a project was lost.** Opening another, making a new one or
    closing it cancelled the save that waits for edits to settle. They now save it to the project first
    (`saveSettling`). Close Project and `close_project` use `leaveProject()`; a project being deleted
    still closes without a save.
  - **P4 — leaving while a save's write was on its way cut the write off.** The cancel reached the write
    itself. The write now runs in its own task, and whatever saves next waits for it (`settleWrites`).
  - **P5 — edits kept on this Mac while storage was down were dropped.** The project was opened again
    once storage was back, from storage's copy, and that copy was cached over the edits. The store now
    opens this Mac's unsent copy and sends it, merged by the base it was made from, which is kept with
    it now.
  - **P6 — notes typed in the 0.8 s before leaving were lost.** The Project tab's notes waited in the
    view, and a project switch reset them. They now wait in the session (`typeNotes`), and leaving saves
    them first.
  - **And one of this work's own, found by the shrinker:** `setProjectNotes` stopped the save that
    waits, then made none when the notes had not changed. Its case is "notes typed as they were, and a
    file opened as they settle".
  - **P7 — exports named by the time wrote over one of that second.** The session log is named by the
    minute; figures, tables, the research bundle and a run's exports by the second. Two in one second,
    or one minute for the session log, wrote over the first. So did a run's products, exported again
    into its project, on the Mac or in storage. A download kept a file of its name and took a timestamp,
    and failed on a third in one second. `DownloadsFolder.unused` now adds "-2", "-3", … to a name
    taken, and a run's product in storage takes a name its folder does not list.
  - **P8 — the 21st saved query dropped the person's oldest.** Saved queries were kept to twenty.
    `save_query`, an add that applies at once by default, removed one, and so did a merge from another
    Mac. They are now kept until the person deletes them (D26).
- **G3 found nothing.** Six cases and 150 histories pass.
- **Two tests changed, each said:**
  - `SavedQueryStoreTests.testMaxEntries` held the cap of twenty, so D26 proves it wrong. It is now
    `testEveryQueryIsKeptUntilDeleted`.
  - `PresentationsTests.testAFilePanelIsKnownAndClosedAsCancel` failed after 61 s on a locked screen,
    because a system panel never comes up there. It now skips then, as the AX tests do.
- **Checks.**
  - Full suite: 2929 tests. Two failed, the two above, and pass now.
  - 90 tests skipped. 85 of them are the AX tests, because the screen was locked; they run when it is
    unlocked.
  - The kit: 625, 32 and 77 tests pass. The iOS app builds. No warnings.
- **The gap check** has O2 and O3 now (`scripts/oracle-gaps o2`, `o3`). Their results came after the
  commit (record below).

## Tier 3, the gap check — O3 and O2 (2026-12-15)

- **What the gap check found in itself.** A mutant that makes the search for a free file name loop
  forever times out, as it should. But its test host, launched by xcodebuild outside the run's process
  group, stayed alive, and every later launch waited on it: four more mutants "timed out" with no test
  started. `oracle-gaps` now ends whatever still runs from its build folder after every run, and those
  mutants were run again.

- **O3, first sample: 25 of 119 candidates. 9 killed, 15 survived, 1 did not compile (37%).** Each
  survivor was investigated:
  - **Four new cases, each found by a survivor:**
    - **M017** (the open project in memory not moved on by a save): a save that did not reach storage
      would give the next save the notes from before. Case: notes typed while storage is down, then a file
      opened.
    - **M024** (this Mac's copy left unsent after a save that reached storage): the edits from before
      stood for the project. Case: edits kept while storage is down, then one more once it is back.
    - **M008** (the typed notes' save turned off): no history typed notes and then did nothing else.
      Case: notes typed, then nothing else.
    - **M007** (a refused project's branches swapped): a project with what is open, refused while storage
      is down, must leave the one open as it was. Case of that name.
  - **M025 showed what O3 read too kindly** (unsent edits not sent when the project is left). O3 read
    this Mac's unsent copy whenever there was one, but the law's limit gives that copy only while storage
    cannot be reached. Each history now ends as a person ends the day: storage back, the project open
    left. A storage project must then hold its edits in storage, with nothing unsent on this Mac. No new
    bug: the code sends them. Case: edits kept while storage is down, the project left once it is back.
  - **Outside O3, now left out of what it owns, each with who holds it:**
    - M012, M013: the view a project opens with (the one chosen, the redshift). O3 is files and notes.
    - M018–M023: another Mac's revision, the field merge, a project gone from storage, and the revision a
      save takes. O3 has one Mac; `SpecProjectTests.testAStorageProjectSavesByRevisionAndMergesAnotherMacs`
      holds them.
    - M004, M005: a name refused (plan 67's naming), held by `SpecProjectTests`.
  - **Equivalent:** M014, `reached` set in the catch. Opened from this Mac's copy, the only difference
    is what the activity bar says and a write that cannot reach storage.
  - O3's limits now say both: one Mac, and the view not drawn.
  - **Run again with the new cases:** M007, M008, M017, M024 and M025 are killed, and so is dropping
    `open = current`, M017's neighbour. M014 survives, as its equivalence says.
  - A campaign of 300 histories on seed 0x95c3, with the end of day: O3 holds. No new bug.
- **O3, a second sample: 15 (seed 96). 8 killed, 7 survived (53%).**
  - **One more case, found by two survivors.** No history opened a storage project while storage was
    down, from this Mac's copy, so two mutants went unseen:
    - M010, the read's failure not caught: the project could not be opened.
    - M011, `reached` turned round: this Mac's unsent copy was marked sent, and its edits never reached
      storage.

    Case: edits kept while storage is down, the project opened again from this Mac's copy.
  - **M003: a question to add a file, asked in one project, was kept when a project was made with what
    is open.** Answered then, the file went into the new project. O3 draws no question.
    `SpecProjectMembershipTests.testAQuestionToAddGoesWhenAnotherProjectIsMade` holds it now, and the line
    is left out of O3.
  - **Left out of O3, as before:**
    - M012: the base a project opens with, which matters only when another Mac's revision is merged. O3
      has one Mac.
    - M013: a save forced by default writes the same project again. That changes how many writes, not
      where they go.
  - **Equivalent under O3's law:**
    - M005: the notes' wait before their save. That is when they save, not where.
    - M008: `loadingProject` not set while a project opens. A save made mid-open is written over by the
      open's last save, before anything settles. O3 looks at what is kept when things settle, so it does
      not see this. A project left half-open by a quit (QA 81) is not drawn.
  - **Run again:** M010 and M011 killed. O3 owns 91 candidates now.

- **O2, a sample of 25 of 55. 10 killed, 2 timed out, 10 survived, 2 did not compile (50%).**
  - **P12: a folder of more than 500 was taken for all of it.** VOSpace gives at most 500 nodes of a
    folder, and the gate read a listing of 500 as the whole folder.
    - A folder holding 500 files an assistant made and a 501st of the person's was "Remove what an
      assistant made". With that kind allowed, its delete applied at once, and the person's file went with
      it.
    - An upload over the person's 501st file was taken for a new file, "Add to your storage".
    - Found through M007, M010 and M011. No test of the gate's storage reading saw them: G1's histories do
      not draw storage, and the resolver's tests give it a subtree of their own.
    - Oracle first: `GateOracleTests.testG1AFolderIsAnAssistantsOnlyWhenStorageListsAllInIt`, on a
      storage model that lists as VOSpace does, failed on both.
    - The fix: a listing that fills its page may hold more than it shows, so the gate takes it as "cannot
      say", and asks (`AppState.listingPage`). The gate's resolver is one function now,
      `AppState.kindResolver`, which the test drives.
  - **M004, the app's record not watching storage.** The storage test watched with a record of its own;
    it now takes the app's, as `wireAssistantMade` wires it.
  - **M001, M002 timed out:** the search for a free name went on for ever. The oracle hangs, so it
    catches them.
  - **Left out of O2, each with who holds it:**
    - M003, a free name kept as given: `DownloadsFolderTests.testAFreeNameIsKept` (new). O2 holds that no
      file is written over.
    - M009, the folder an upload writes into, checked before the upload is proposed: `AssistantMadeTests`.
    - M021, M022, the time a save is stamped with and the log's words for it:
      `SavedQueryStoreTests.testASaveIsStampedNowAndLoggedAsNewOrReplaced` (new).
    - M024, the gate with its service gone: Verbinal is closing, and no router has a gate then.
  - **Equivalent:** M018, a removal of what an assistant made, not taken off its record when nothing else
    changed. The key is left for a thing that is not there, and whatever makes that thing again sets or
    forgets the key.
  - **Run again, on the code as fixed:** 9 of 11 killed: M004's watch, and every mutant of the storage
    reading, the page's limit too. Two survive:
    - M018, as its equivalence says.
    - The total cap at exactly 500, `>` made `>=`. It is reached only by folders within folders, and its
      wrong side is the safe one: a delete of exactly 500 asks.
  - O2 owns 52 candidates now.

## Tier 4 — O4: FlowLayout and the screens, U1–U3 (2026-12-15)

- **The laws**, under the person's goal, as written under O4:
  - **FlowLayout:** for every list of sizes and every width, no item crosses the right edge unless it
    alone is wider than the width; none overlap; the reading order is kept; an item starts a new line only
    when it does not fit on the current one; the height reported reaches the bottom of the last line.
    After the gap check (below) the law also says: every item is at its full size, and the width reported
    is all that was offered, or the widest line's when that is wider.
  - **U1:** on every screen, at every window size from the least, in English and French, with long names,
    nothing leaves its pane or the window, none is narrower than it asks, none covers another. Two halves:
    the window's own views (AppKit's controls and splits), which runs anywhere, and **U1 listed**, as
    `list_ui_targets` reads it (no control over another, no word cut).
  - **U2:** Home's tiles flow as a wrapping flex box at full size: as many as fit, five at most, two at
    the least, every line full but the last, the order kept. **U2 on screen:** the tiles drawn so, and on
    every screen a button keeps its words — narrower than with room only while still as wide as its words.
    That is `testResearchActionsAreAsWideAsWithRoom` (2026-12-14) on every screen.
  - **U3:** after `navigate_to`, every target `list_ui_targets` names is there: on that screen, inside the
    window, with room to be seen, and named by an id no other target has.
- **The oracles:**
  - `FlowLayoutOracleTests`, on FlowLayout's own arithmetic, with no window. `FlowLayout`'s rows, frames
    and size are now pure functions of the views' sizes, which the layout and the oracle share.
  - `ScreenOracleTests`: U1, U1 listed, U2, U2 on screen and U3. The histories are a screen, a window
    size from the least (720 × 600) to 1800 × 1100, English or French (SwiftUI's locale), and plain or
    long names. Long names are French target names of 70 characters, and file names of 60.
  - What a person has open (signed in, a cube with a mark, a FITS image, a spectrum, Research's downloads)
    is `EverythingOpen`, shared now with `HalfScreenLayoutTests`.
  - Each law has calibrations.
- **A window takes two seconds to lay out**, so these laws run a dozen histories, not 200, and shrink
  within 20 to 30 runs. `Oracle.run` now takes a law's own `shrinkBudget`; `ORACLE_SHRINK` still says
  last. A test of its own.
- **What the calibrations found: the window checks see AppKit's controls only.** On macOS 26 and later,
  SwiftUI draws buttons, sliders and toggles itself: their window holds only key-view proxies, no
  `NSButton` or `NSSlider`. U1's first calibration was two sliders laid over each other, and the check
  accepted it.
  - `LaidOut`'s window checks are right about what they read: segmented pickers, pop-ups, fields, tables,
    splits and scroll views. They had no calibration before this tier.
  - U1's limits now say so, and its calibration lays two segmented pickers over each other, as a layout
    bug would.
  - SwiftUI's own controls are read through the accessibility tree: U1 listed, U2 on screen, and
    `HalfScreenLayoutTests.testEveryScreenAsListedFitsHalfALaptop`.
- **Results.**
  - FlowLayout: 3000 histories, two cases. No bug.
  - U2's arithmetic: 2000 widths, two cases. No bug.
  - U1's window half: 14 histories each run (20 s), and a campaign of 62 on seed 0x95c1. No finding.
- **The accessibility tree cannot be read on a locked screen.** U1 listed, U2 on screen and U3 skip then,
  as the AX tests do. The screen was locked all through tier 4. They ran on an unlocked screen on
  2026-12-16 and found P13 (below).

## Tier 4, the gap check — FlowLayout (2026-12-15)

- **20 of the arithmetic's candidates. 15 killed, 5 survived (75%).**
  - **The law said too little.** M002 and M003 (an item wider than the line not offered the line's
    width) left that item at its ideal, alone on its line. The law allowed that, though FlowLayout's own
    words and the person's rule say an item is at its full size: its ideal, or what it gives itself in
    the width. M017 and M020 (the width reported) went unseen, because the law read only the height. The
    law now says both. New calibrations: an item squeezed, and a width reported short.
  - **Equivalent:** M001. An item exactly as wide as the line, offered that width, gives back the same
    size.
  - **Run again:** M002, M003, M017 and M020 killed. M001 survives, as its equivalence says.

## Tier 5 — O5: the numbers people read, and the wire (2026-12-15)

- **The laws**, under the person's goal, as written under O5:
  - **C1, C2:** a declination, or a right ascension, written and read back is the same place, to half a
    unit of its last digit. Every angle, every number of second digits, both styles, and the wrap at 24h.
  - **C3:** a position written for Search (`Sexagesimal.searchPair`: Copy Details, the viewers' Search
    Here) is read back by Search's own parser as the same position, with Search's radius.
  - **W1:** a pixel taken to the sky and back is the same pixel, to a millionth of a pixel. Each projection
    Verbinal reads (TAN, SIN, STG, ZEA, the linear fallback), with SIP or without, every reference and CD
    matrix.
  - **V1:** a velocity axis gives back what it was given, to a part in 10⁹. **V2:** the LSRK correction has
    the reference's sign. **V3:** an axis kept by its id reads back as the same axis, whatever its line
    is called.
  - **F1:** for every list of payloads and every split of the stream into chunks, the decoder gives back
    the payloads in order, an empty one as an empty line (D28), whichever line end a peer writes, LF or
    CR LF (the codec's own "tolerate \r\n line endings"; added after the gap check, below).
- **The oracles:** `NumbersOracleTests` (kit: C1, C2, W1, V1–V3), `SearchPairOracleTests` (app: C3),
  `FramingOracleTests` (MCPCore: F1). Each has calibrations, and a case for each finding.
- **What they found, each a case first:**
  - **P9 — an axis kept by its id was lost when its line's name held a bar.** A mark on "Hα | broad"
    kept its velocity axis in the project; opened again, `SpectralUnit.velocity(id:)` split the line's
    words too and gave nil. The line is last in the id and is the person's words, so the id now splits
    five times at most (V3).
  - **P10 — by the pole, a pixel came back 1.1e-6 px off.** TAN at the south pole, at 0.036″ a pixel:
    the declination came from `asin`, which loses digits as sin δ nears ±1. It now comes from `atan2` of
    the same terms (W1).
  - **P11 — an empty line from the client reached the app.** The app dropped it as a malformed frame and
    logged it. The bridge now drops a line of only spaces, tabs or a CR, as a keep-alive, and the codec's
    comment says what it does (D28). `ResilientBridgeTests.testAnEmptyLineFromTheClientNeverReachesTheApp`
    failed first: two frames reached the app.
- **C1, C2, C3, V1, V2 and F1 found nothing.**

## Tier 5, the gap check — O5 (2026-12-15)

- **`oracle-gaps` runs kit oracles now**, with `swift test` in its worktree and no app test host. O5
  owns the formatting and parsing of positions, WCS from pixel to sky and back, SIP, the velocity axis,
  Doppler, the LSRK correction, the framing, and the bridge's keep-alive line. Header reading, the
  readouts and C3's `searchPair` are not O5's: 226 candidates.
- **First sample: 40. 29 killed, 11 survived (72%).** Each survivor was investigated:
  - **Three generators that never went where the code does, now widened, each with a case:**
    - M010: the decoder takes CR LF as a line end ("tolerate \r\n line endings"), and no history wrote
      one. F1 now says "whichever line end a peer writes, LF or CR LF". Case: CR LF line ends, split
      between CR and LF.
    - M035: no history reached the speed of light, where the relativistic convention has no wavelength
      to give. V1's velocities now reach ±c. Cases: the speed of light, away and toward.
    - W1's SIP stopped at 1e-6 a pixel²; HST's ACS is near 1e-5. It now reaches 1.2e-5, and W1 holds.
  - **Equivalent:**
    - M001, a `Data(capacity:)` one byte short: capacity is a hint.
    - M007: the empty line is answered before that line, so the end is never at 0 there.
    - M012: an empty header line has no colon, and is passed over either way.
    - M029–M032, the SIP inverse's Jacobian. The iteration still converges to the same pixel; a wrong
      Jacobian only slows it, by about the distortion's slope, under 0.1 for any camera.
  - **Left out of what O5 owns, each with who holds it:**
    - M024: decimal degrees a person types, which Verbinal never writes (SexagesimalTests).
    - M038: an id no axis could have, a rest of 0 (VelocityAxisTests, which now says so for 0 and for a
      rest that is not finite).
  - **Run again:** M010 and M035 are killed. M007, M012 and the Jacobian's four survive, as their
    equivalence says; the larger SIP did not change that.
- **A second sample: 30 (seed 96). 19 killed, 11 survived (63%).**
  - Seen before and equivalent: the capacity hint, the header's empty lines, and the Jacobian's four
    (and M024 there, a derivative's term skipped, for the same reason).
  - Equivalent: M016, the CTYPE split keeping empty pieces. The projection is the last piece that is not
    empty either way, and no CTYPE ends in a dash.
  - **Outside O5, now held by unit tests that say so:**
    - M013: a position typed with no seconds ("at least hours and minutes"), which Verbinal never writes.
      `SexagesimalTests.testStrictParsersTakeAPositionWithNoSeconds`.
    - M025, M028: a rest of 0 passed to Doppler. No axis has one; `VelocityAxisTests` now says Doppler
      gives nothing for it, in every convention.
    - M008: the decoder's 16 MiB limit, left out of O5 with the other size limits; `FrameCodecTests`
      holds them.
  - O5 owns 211 candidates now. Every survivor of both samples is killed, equivalent, or held elsewhere,
    and says which.

## Tier 6 — Keep it (2026-12-15)

- **`docs/oracles.md`**, the guide for agents (D5). It says which oracle owns which code, with its laws
  and who decided them, how to run and replay one and read its report, and the loop for a new oracle.
  It is a repository document: the docs site publishes the manual only.
- **`CONTRIBUTING.md`:** a line pointing there. It says that a law changes only on the maintainer's word.
- **Each owned file says so**, under its licence header: which oracle holds it, and to read the guide
  first. That is 24 files: the sync's, U4's, O2's, O3's, FlowLayout, and O5's kit files.
- **Each oracle states its laws in code** (`OracleLaw`: statement, authority, limits), and each finding
  is a case named for it. An agent changing the code finds them there.
- **A local skill**, `.claude/skills/oracles`, points the agents working in this checkout to the guide.
  `.claude/` is not in git.
- **The gap check runs every oracle that owns code:** the sync, U4, O2, O3, O4 (FlowLayout) and O5. O5 is
  the kit's: `oracle-gaps` now runs a kit oracle with `swift test`, with no app test host. U1–U3 own every
  screen, which mutants of code do not reach: their calibrations stand for them.
- **The suite's one warning, fixed.** `CodeEditorOnScreenTests` warned of a priority inversion in every
  run (4 of 4 alone): the main thread waited on the spell checker's first, lower-priority load. The test
  now warms the checker with a request it awaits before typing, then checks as before (718ce794). Alone:
  0 of 4, the three tests pass. The full suite after it: 2946 tests, 0 failures, 94 skipped (the same 89
  accessibility, 4 window pictures, 1 no `python3`), and no warning.

## U1 listed, U2 on screen and U3 on an unlocked screen — P13 (2026-12-16)

- **The first run, unlocked (10:26).** `HalfScreenLayoutTests`: 6 of 6. `ScreenOracleTests`: 7 pass, and U1
  listed ends the test host. AppKit threw: a window "marked as needing another Update Constraints in Window
  pass" more times than it has views, 720 wide and 53,642 tall.
- **The window was not the history's.** U1 listed was on the Portal at 1628 × 1035; the window that threw was
  720 wide, Spec Viewer's from an earlier history on the same state. It was closed, and still drew the state:
  moved to the Portal, its height ran away.
- **Probes** (each a test of its own, run once, then removed):
  - Any screen, then the Portal, in a window already open: the height runs away. From Spec Viewer, Home or
    Research; 720 or 1200 wide; English or French. The Portal opened on its own does not, but its window
    took 149 points of height for 600 asked.
  - Not animated, no run-away. In the screen's animation, `AuthenticatedRootView` runs away with any
    transition, even none. The dashboard and each of its cards, inserted alone, do not.
  - The spinner. `ProgressView("Loading...")` at its own size, swapped out in the animation, runs away, even
    swapped for a plain colour. Filling its room (`maxWidth`/`maxHeight: .infinity`, as Storage's spinner
    does), it does not.
- **P13: going to the Portal ran the window's least height away.** In a window as the app's (below),
  Research → Portal at 1200 × 800 left the window 864 tall, the screen's limit. Where a window cannot grow,
  AppKit throws and the process ends. *Fixed:* the Portal's spinner fills the screen's room.
- **The oracle's own faults, each proven by a probe, fixed:**
  - **The test window was not the app's.** An `NSHostingView` as it comes sizes its window to its content's
    ideal size. The app's `WindowGroup` holds its window to the content's least size only (`contentMinSize`,
    Apple's default for it). U1 listed and U3 read the Portal in a window 149 tall for 600 asked.
    `HostedContentView` and `LaidOut` now make the window as the app's: resizable, held to the content's least
    size and no more; `HostedContentView` adds the app's least window.
  - **A closed window kept drawing the state.** Both drop their content as they close.
  - **The histories asked for windows larger than the screen**, up to 1800 × 1100. A person's window never is:
    one asked larger is held to the screen, and is read at another size than its history's. The histories now
    draw sizes this Mac's screen holds (1512 × 863 here), and the laws' limits say so.
- **The oracle now.** A history may go to its screen from another, in the screen's animation, as a person
  does. Every read requires the window to keep the size it was given. U1, U1 listed and U3 share a case named
  for the finding: "The Portal, gone to from Research".
  - Before the fix, it failed in U1 listed and U3 (observed 1200 × 864). After, it passes.
  - U1's window half passed it even before the fix: `LaidOut`'s window does not show P13; the listed reads do.
- **An open suspicion, not a finding.** In the first run after the window change, before the fix and with
  sizes not yet held to the screen, U2 on screen's first window (Home, asked 1600 wide, held to 1512) ran its
  width away to 5,384 and threw. It has not been seen again:
  - Home at 1600, read the same way, after the fix: held to 1512, 23 targets listed.
  - U2 on screen without the fix, with sizes the screen holds: passes.
  - The rerun with the fix and the sizes not held was cut short by the screen locking.

  A person's window is never wider than its screen. A window moved from a larger display to a smaller one
  may be, for a moment: that is a question for the QA agents, live.
- **Results.**
  - Unlocked, after the fix: `ScreenOracleTests` 9 of 9, U1 listed, U2 on screen and U3 among them.
  - Full suite (the screen locked again): 2946 tests, 0 failures, no warnings. 90 skipped: 89 accessibility
    tests and 1 with no `/usr/bin/python3`; the 4 window pictures ran and pass.
  - The iOS build succeeds.
  - Committed 97858daf.

## The retest after P13 — P14 and the FITS panel's wait (2026-12-16)

The person asked to commit and retest. The six window classes, unlocked, in a build of their own (Xcode's
Run had rebuilt the app the tests ran from, and its test bundle no longer loaded): 36 tests, 0 failures. Two
things more were in the run's output.

- **A priority inversion.** `ViewerLayoutTests.testTheFITSPanelKeepsToItsWidth`: the main thread waited on
  a lower priority as `LaidOut`'s window closed. Probes (each in a fresh test host, then removed):
  - Every fresh host showed it (12 of 12), whatever the teardown: dropping the content before or after
    closing, or after ordering the window out. Not dropping it, the wait moved to the next window's showing.
  - No control of the panel alone shows it: text, number and text fields, stepper, slider, segmented and
    menu pickers, the pair in `ViewThatFits`, the swatches, a tooltip, a button toggle, a sheet, a shortcut.
  - The whole panel at the test's 1400 tall: 4 of 4. At 860: 0 of 4. Plain text at 1400: 0 of 4.

  The screen holds 863: the test asked for a window that cannot be, as the oracle's histories had (P13).
  AppKit holds such a window to the screen once it shows; with the FITS panel in it, the main thread then
  waited. *Fixed in the harness:* `LaidOut` and `HostedContentView` make every window at a size the screen
  holds (`LaidOut.held`, the screen oracles' `largest`, now shared). The tests' sizes stay as written; on
  this Mac they were held all along: the FITS and Cube panels (1400, 1200 tall), three viewer sizes 878
  tall, Half Screen's 1600 × 900. After: the FITS test 8 of 8 in fresh hosts, no inversion.
- **P14: three symbols the system does not have.** SwiftUI logged "No symbol named 'doc.badge.minus' found
  in system symbol set": an icon that draws nothing. A guardrail now reads every symbol the code names (at
  `systemImage:`, `systemName:`, `systemSymbolName:`, `symbol:`, `icon:`, and what a property named for its
  icon or symbol returns, past its cases' patterns) and requires each to be the system's, or one of the
  app's own where it goes through `Image(symbol:)`; and to have come by macOS 14.4 and iOS 17.0, the least
  the app runs on, by Apple's own list beside the symbols. A calibration reads a made-up source.
  - It failed first, on exactly these: Research's Remove File… and Remove Files… (`doc.badge.minus`), the
    file browser's ask for a folder (`lock.folder`), About in Settings (`telescope.fill`). None of the
    three is in any release's list.
  - *Fixed:* `minus.circle` for Remove (the record's Delete beside them is `trash`), `lock` for the folder,
    and the app's own icon in About, as the About window shows it. The person may choose others.
  - Every other name the code uses came by macOS 14.4 and iOS 17.0.
- **Results.**
  - The six window classes and the guardrails, unlocked: 48 tests, 0 failures, no warnings, no missing
    symbol.
  - Full suite, unlocked, every accessibility test run: 2948 tests, 0 failures, no warnings, no priority
    inversion, no missing symbol. 1 skipped, with no `/usr/bin/python3`.
  - The iOS build succeeds.

## Decisions for the person

- **D1 — The harness.**
  - (a) Our own `OracleKit`, about 400 lines, test-only, no new dependency.
  - (b) A property-testing package: a new dependency. None that I know of covers models, histories,
    calibrations and replay together, on Xcode 16.4.
  - *Recommended: (a).*
- **D2 — The gap check.**
  - (a) Our own script. It makes sampled mutants of the owned files only: flip a comparison, drop a
    statement, swap `mine` and `theirs`, move a boundary by one, invert a condition. It builds in a
    separate worktree, so this working tree is never touched, and runs only the owning oracle with
    `-only-testing`.
  - (b) Muter, a Swift mutation tester installed with Homebrew.
  - *Recommended: (a).* A mutant is never committed.
- **D3 — Which first.** (a) O1, the sync; (b) O2, the gate; (c) O4, UI. *Recommended: (a), then (c) for
  the UI work.*
- **D4 — In CI.**
  - (a) Each law runs its constructed histories, fixed seeds and about 200 random histories in CI.
    Longer campaigns run here, through `TEST_RUNNER_ORACLE_RUNS`.
  - (b) Here only.
  - *Recommended: (a)*, with each suite's time measured in tier 0.
- **D5 — The agent guide.**
  - (a) `docs/oracles.md` in git: the loop, the words, how to read a failure and replay it. A local
    `.claude/skills/oracles` points to it. `.claude/` is gitignored, as `.verbinal/dev-checks` is.
  - (b) A local skill only.
  - *Recommended: (a).*
- **D6 — Plan 63.** Its tier 3 (saboteurs) becomes this plan's gap check, and its C4 is met by the oracles.
  Its guard and triage stay as they are. *Recommended: yes.*
- **D7 — The branch.**
  - (a) A new branch `oracles` from `1_4_4`, so the fixes it finds can go into whichever release the
    person chooses.
  - (b) On `1_4_4`, beside plan 94.
  - *Recommended: (a).*
- **D8 — What Keep This Mac's keeps (F3)**, when this Mac's value changed after the conflict was found.
  - (a) This Mac's value when the person chooses, and the conflict's row shows that value.
  - (b) The value the conflict found, as now. The row shows the newer value as a second choice.
  - (c) The newer edit ends the conflict by itself, written as this Mac's choice.
  - *Recommended: (a).* What the person picks is what they see, and nothing they typed is dropped.
    (c) would drop the other Mac's value without showing it.
- **D9 — Two writes of one size, close together (F2, cause 1).**
  - (a) S2 holds for them too. The fix learns each write's own stamp, by listing it before the
    read-back, to the millisecond VOSpace gives. Stamps saved before keep the 1-second rule, so nothing
    is fetched again at launch.
  - (b) A limit of S2: they are taken as one, as `Stamp` has done since 2026-10-16. With cause 2 fixed,
    the Macs differ only until one of them writes that item again; that write merges and shows the
    conflict.
  - *Recommended: (a).* Two Macs syncing on waking, each changing a rating from 4 to 5, is ordinary.
    The cost is one listing for each item written.

- **D10 — The sync's new bookkeeping (F7, F12, F15, F17).**
  - (a) Keep it as built: `writes` in each item's revision and 4 earlier revisions in the state file
    (above).
  - (b) Back to plan 45's rule, one revision back. Those four stay as limits of S3: the person is asked
    about a value typed after the other — nothing is lost. F11, F13, F19 and F20 go with it.
  - *Recommended: (a).* F7 is ordinary: a Mac asleep while another writes twice, then a conflict
    on waking over a value typed after it.
- **D11 — S2's words.** "Every Mac has synced twice" becomes "until a round of syncs writes nothing,
  which comes" (F14).
  - (a) Agree.
  - (b) Keep "twice". Then a removal meeting a choice waiting on another Mac must settle in two rounds,
    and that needs a change to decided 3.
  - *Recommended: (a).*
- **D12 — Commits.** The plan said one commit per fix. The fixes share `CollectionKind`'s decide
  function, so one fix's hunks sit in another's lines.
  - (a) One commit for tier 1: the oracle, its 22 cases and the fixes, with this record.
  - (b) Split by hand into about 8 commits, each building with its own cases.
  - *Recommended: (a).*
- **D13 — U4's words** (O4, above).
  - (a) Approve U4 as written: the four parts, the manual and the parity table as its model, Saved
    Queries as its first case.
  - (b) Approve (a)–(c) only, and leave the walker (d) out until the QA agents' small-model task shows
    it is needed.
  - (c) Change the words.
  - *Recommended: (a).* (d) is what catches a section that has a tag and an area, and still no words that
    lead to it.
- **D14 — When U4 is done.**
  - (a) Right after tier 2, before tier 3. It is cheap: (a), (c) and (d) need no window. It already has a
    known gap to fail on.
  - (b) In tier 4, with the rest of O4.
  - *Recommended: (a).*
- **D15 — S7, a choice is final** (tier 2, M031).
  - The law: once the person chooses on a conflict, that conflict is not shown again on that Mac, after
    a sync or a relaunch. A change made after the choice can make a new one. *Authority:* plan 45,
    decided 1: "shown to the person until they choose"; the conflicts are "kept on this Mac with the
    sync's state".
  - (a) Approve S7; the oracle records each choice and checks every list after it.
  - (b) No law: a choice asked again after a relaunch stays possible.
  - *Recommended: (a).* Today's code saves the state at the choice; S7 is what keeps it so.
- **D16 — O1 drives the record kinds too** (tier 2, M022).
  - Today the oracle drives Research's notes only. Eleven of the twelve synced kinds are records (saved
    queries, recent searches, workflows, guides, bookmarks, marks, images, launches, portal defaults,
    compute and job history), and their fields can be cleared, which a note's cannot.
  - (a) A second world for O1: a record collection with a field the person can clear. The model takes a
    clear as a value typed, like any other: S1–S6 unchanged, their limits widened from "Research's notes".
  - (b) Leave it: the oracle says nothing of the record kinds, and its limits say so.
  - *Recommended: (a).* The record kinds are most of what syncs.
  - *Later (2026-12-15):* the record world does not reach M022, as I said it would; D20.
- **D17 — Stamps 1.4.3 kept** (tier 2 campaigns, S2).
  - (a) After the update, each Mac reads once every file whose stamp 1.4.3 kept, and keeps the exact
    stamp after. Once per Mac: every synced file read (the 2026-10-16 log counted 288 package lists and
    474 runs on one Mac).
  - (b) Leave it: S2's limits say a write of the same size in the same second as a stamp 1.4.3 kept may
    stay unseen until the file changes again.
  - *Recommended: (a).* D9 (a) chose to tell such writes apart; this keeps that true for the data 1.4.3
    left, for the cost of one read of each file.
- **D18 — S3 on 1.4.3's writes** (tier 2 campaigns).
  - (a) A limit on S3: a conflict found against a revision 1.4.3 wrote (no write counts) is 1.4.3's,
    decided by plan 45's rule. The oracle checks every conflict found against a counted revision, as
    now; G4 and G6 keep their fixes checked.
  - (b) No limit: S3 fails on those histories, and the update histories leave S3 out.
  - *Recommended: (a).* It says exactly what the code can know: nothing in an uncounted revision says
    what it was made from.

- **D19 — G10, a base this Mac never had** (tier 2 campaigns, S3).
  - (a) A limit on S3: after a file is deleted in storage and written back from an older copy, a Mac
    that never had the revision that copy was made from may ask, as it cannot merge from it. Nothing is
    lost: the person chooses. The oracle can tell the case: the file names the revision it was made from,
    and the fake storage knows what each Mac read and wrote.
  - (b) Each file carries its parent's content beside its own, so a Mac can merge from a revision it never
    had. Files about twice their size; a change of the stored format.
  - (c) Per field, a value this Mac had in its line counts as unchanged there. It decides G10 right, but
    when a value comes back that this Mac once had (rating 3, then 4, then 3 again elsewhere), the change
    back is taken as no change, and lost unasked. The oracle cannot see that: every value it types is new.
  - *Recommended: (a).* It takes a file deleted by hand in `.verbinal` and a Mac that skipped a write; the
    person is asked, and nothing is lost. (b) costs every file for a rare case; (c) trades an extra
    question for a silent loss.

- **D20 — M022 needs a clear at an item's top level** (tier 2; corrects D16's premise).
  - Found before building D16: M022 brings back only a field absent at an item's top level. A record
    kind's fields are inside its `record`, which a merge gives whole: a field cleared there stays cleared,
    mutant or not. The record world would not see M022.
  - Research's item has such a field: its `note`. Clearing a note (the note editor's Clear, or saving an
    empty note) leaves the item without one. M022 brings it back in two places:
    - a merge built from storage's copy: A clears the note, B writes the same content again (its copy
      written back after the file was deleted: a new revision, so "changed"), A syncs;
    - Keep the Other's on a conflict whose other side is a clear: the choice is built from this Mac's item.
  - (a) Research's world gets a step, "Mac A clears item 0's note". The model takes a clear as one value
    per field, typed with what was there in hand. Every clear says the same, so an item without a note
    holds any clear; a field left empty ("", no rating, no tags) reads as cleared, as the person sees it
    (no value the oracle types is empty). A case for each path above. The record world follows, as D16
    (a), with the same model of a clear: its nested clears are worth driving, though M022 is not there.
  - (b) The record world only, as D16 (a) says. M022 is written down as open: no world reaches it.
  - *Recommended: (a).* It reaches a gap we know of, in a world already built. To know: after a clear,
    typing in the note makes one whose other fields are empty; if the merge takes them as typed, S3 will
    say so, and that is a finding for the person to weigh.

**D19 and D20 done (2026-12-15):**
- **D19:** the fake storage keeps each file's revisions: what each was made from (`base`, `baseHash`), and
  whether it was written where the file had been deleted. It knows each revision each Mac read or wrote. A
  conflict found in a sync that read a file made from a written-back copy, itself made from a revision
  that Mac never had (with nothing between that it had), reaches "a conflict on a base this Mac never had"
  and is not judged. **G10** is a case.
- **D20:** a step "Mac A clears item 0's note", as the note editor's Clear. In the model a clear is one
  numbered value per field. As read, every clear is the same (`cleared(0)`), and an empty field reads as
  cleared. Where a value as read stands for "some clear", the model links it to every clear of that field,
  in a second set of links only S1 follows (to call a value kept), never S3 (to call a conflict false). A
  conflict on the whole note (one side cleared it) is read field by field. The fake Research store drops
  an empty note, as `ObservationNoteStore.save` does. **G11** (a clear over a copy written back) and
  **G12** (Keep the Other's on a clear). M022 planted by hand: S1 fails on G11, "A value the person typed is
  lost"; without it, G11 passes.
- **The clear's first run, two failures, one cause.** A clear on one Mac and a change on another are one
  conflict on the whole note (`SyncMerge`: an object against an absent one is one value).
  - S3, G12: A changed the text, B cleared the note. A is asked about the whole note, its rating and tags
    too, which only B changed.
  - S1, generated (four steps): C typed a rating; A cleared the note; they synced. C's note waits whole,
    and C now has storage's, cleared. C types a text in the empty note, which makes one with no rating.
    Kept current (D8), the conflict's side becomes that new note whole: the rating C typed is gone,
    nowhere in storage and not waiting.
  - D21.

- **D21 — A clear against a change** (tier 2, the clear's findings).
  - (a) One question on the whole note: "keep your note, or its clearing?" A clear is one intention.
    S3's limits say so: a conflict on the whole note is true when a field of it was changed apart from
    the clear. And a whole-note conflict kept current keeps the fields the person did not type again: a
    field a note made by typing leaves empty is not typed. A change in `CollectionSync.carried`, for a
    conflict whose side was absent in the base.
  - (b) Field by field, as D20's model reads a clear: the merge takes a clear key by key; only the fields
    the other Mac changed are asked, the rest are cleared. For Research, an empty field counts as no value
    in the merge (files keep all three fields, for 1.4.3). Changes `SyncMerge` for every kind (an object one
    side removed) and Research's content; S1 and S3 unchanged.
  - *Recommended: (a).* Someone cleared the note on one Mac while you changed it on another: asking about
    the note whole keeps each intention whole. (b) would apply half a clear unasked: the rating gone, the
    text asked about.

**D21 done (2026-12-15):**
- **S3's limit:** "A clear and a change of the note are one conflict on the whole note: it is true when a
  field of it was changed apart from the clear." The check reads the whole note field by field and holds
  if one field is a true conflict.
- **Kept current field by field** (`CollectionSync.carried`): a conflict on a whole structure (each side
  one, or none) typed again here keeps, field by field, what was typed again (it differs from the base,
  and is not what a new one starts with where the base had none); the other fields keep what waited, a
  field the clear took emptied. The first of the clear's S1 failures, and its mirror the next runs found:
  B cleared, A changed; B, the changed note brought back, typed a text in it, and its whole side became
  that note, its clear of the rating and tags gone. **G13**; unit test
  `testAWholeNoteKeptCurrentKeepsWhatWasNotTypedAgain`, both ways and typed twice.
- **A structure made anew on both sides** (`SyncMerge`): the bug D20 foresaw. After a clear, B made a note by
  typing a rating, A by typing a text; the base has no note, so the merge took each note's empty fields
  as typed and asked A about the text and the rating. Now, in a structure the common base did not have, a
  field left as a new one starts ("", 0, false, nothing) was not typed: the other side's stands. With no
  common past at all, nothing changes (`testNoCommonPast`). **G15**; unit test
  `testAStructureMadeAnewOnBothSidesTakesWhatEachTyped`. The Spec project's merge (`SpecProject`) uses
  `SyncMerge` too: its suites pass.
- **The model, for S1:** every clear says the same, so what came of one clear came of them all. B cleared
  and typed a new text; A, not having seen it, cleared too: A's clear is storage's already, and B's text came
  after it. **G14.** S3 still tells clears apart, so it raises nothing on a guess.
- **Keep This Mac's on a whole note, typed in since** (`CollectionKind`, the choice): it took this Mac's
  note whole. Both ways the campaigns found it: A's clear waiting, A typed a text in the note B's change
  brought back, and kept this Mac's: A's clear of the rating came undone (**G16**); B's change waiting, B
  typed a text in the note A's clear left empty: B's rating was emptied (**G17**). It now goes field by
  field, as a waiting one is kept current.
- Each of G13, G15, G16 and G17 fails without its fix and passes with it.
- **The gap check kills M022** (S1), its baseline passing: 380 candidates now.

**G18 — a copy written back over 1.4.3's write** (campaign 0x95a1, S3). On 1.4.3's data, B's rating (rev 2,
B's write in 1.4.3's days) stood; the file is deleted; A, which never read rev 2, types, and after the update
writes its copy back (made from rev 1, its writes naming rev 1 only) while B syncs. B looks for what both
were made from: its line is rev 3 (its own write-back in that race) and rev 2, which counts no writes. Of rev
2, nothing says whether A's copy was made from it, so B stops there and merges with no base: it asks about
every field the two differ in, its own rating among them, typed with A's in hand. Nothing is lost: the
person is asked. The base was rev 1, which A's copy names as what it was made from (`base`, `baseHash`).
D22. G18 is written, not yet in `SyncCases.all`.

**Campaigns after D21 (2026-12-15):** 0x95b2 passes all seven laws over 1,000 histories each; 0x95a1 passes
all but S3, which stops at G18 (history 798). The sync, storage and Spec project suites pass (159).

- **D22 — G18, past a revision 1.4.3 wrote** (tier 2 campaigns, S3).
  - (a) A limit on S3, beside D18's: a conflict found where this Mac's line, back to what both were
    made from, goes through a revision 1.4.3 wrote (no write counts). Nothing there says whether what is
    there was made from it, and the person is asked; nothing is lost. The fake storage can tell it: it
    knows each revision's parent, and which 1.4.3 wrote.
  - (b) A fix: when what is there names the revision it was made from (`base`, `baseHash`) and this Mac's
    line holds it, merge from that one, past a revision 1.4.3 wrote. Exact for a copy written back (one
    parent). A merged write names only storage's revision as its parent, so there a too-old base could
    let a change back to an earlier value (3, then 4, then 3) go unasked.
  - *Recommended: (a).* It needs 1.4.3's data, a file deleted outside Verbinal, and a Mac writing back a
    copy it never brought up to date; the person is asked and nothing is lost. (b)'s gain is one question
    in that case; its risk is a silent loss elsewhere.

**D22 done (2026-12-15).**

- **S3's limit:** "A conflict found where this Mac's line, back to what both were made from, goes through a
  revision 1.4.3 wrote: nothing there says whether what is there was made from it (D22)."
- **How the oracle tells it:** the fake storage marks every revision there at the update as 1.4.3's, and
  keeps each Mac's latest revision of each file (read or written). On a read, it walks the Mac's line back
  until it meets an ancestor of what was read; it skips a conflict if a revision 1.4.3 wrote lies on that
  way ("a conflict past a revision 1.4.3 wrote").
- **G18** is in `SyncCases.all`, and reaches that limit.
- **Campaign 0x95a1** at 1,000 histories, Research only: all seven laws pass. The 0x95b2 run was stopped:
  a rebuild for the record world started under it, so what it ran could not be told.

**The record world (D16), done (2026-12-15).**

- **Two collections.** A history drives Research's notes or a record kind's records (`SyncHistory.world`),
  drawn half and half. Each Mac's collection is an `OracleStore`. `ResearchStore` is Research's fake, as
  before. `RecordStore` is a `RecordCollection` in a `CollectionKind`, wired as the record kinds are
  (`savedQueries` in `.verbinal/queries`).
- **The record** (`OracleRecord`): its text and rating are gone from it when cleared, its tags empty, as the
  kinds keep theirs; its date of change inside, which the sync takes as bookkeeping.
- **The clear in a record** is of one field, the generator naming which. The model takes it as D20 says:
  every clear says the same, and a value typed with one in hand replaced them all. S1–S7 read the
  record's fields as a note's (`record.text` beside `note.text`).
- **The oracle's own error the record world found:** S1 looked for a waiting value under `note.` only,
  so a record's text waiting in a conflict read as lost. Fixed, with its calibration ("S1: a value
  waiting under another field").
- **Calibrations:** S3 on a record's field, both ways; a record's text gone reads as cleared.
- **Cases:** G19 (a record's text cleared on one Mac, typed on another, Keep the Other's), G20 (two
  fields of a record cleared on two Macs, then one typed again).
- **No bug in the app** found at the default run (200 histories, both collections).

**Campaigns with both collections (2026-12-15),** 1,000 histories each: three findings.

- **G21 (0x95a1, S1), fixed.** On 1.4.3's data, B's text stood; the file was deleted and A wrote its older copy
  back. B's base counts no writes, so `leads(to:)` could not tell, and B took the copy whole: B's text lost.
  Fix: `SyncBase.isOlder(than:)`, where the writes cannot tell and what is there says it was made from an older
  revision, it was not made from this base; the common base is looked for as for a copy written back. Then
  B is asked (D22's limit). Kept local: the "took its place unseen" branch still merges from the parent.
- **G23 (0x95b2, S1 and S3), fixed.** A's rating waited; B's clear came; A typed a text in a new note.
  `carried` per field read the new note's rating 0 as typed again, so A's rating was lost. Fix: D21's rule
  in the per-field branch too: what a structure made anew starts with, where the base had none, was not typed.
- **G22 (0x95a1, record world, S3) and G24 (its variant, S1): open, D23.** A's own 1.4.3 write made the
  item and was never seen standing; what is there was made from it, through 1.4.3 writes. `leads(to:)`
  cannot tell, the branch "another device's write took its place unseen" merges from the write's parent,
  none, so with no common past. A field only one side has is taken (`testNoCommonPast`, decided), and
  C's clear is written back away unasked (G24). Both are written, held out of `SyncCases.all`.
- The oracle's own: S3's per-field label said `note.` for a record; fixed.
- Tests: G21 and G23 each fail without their fix; unit tests for both. Suites: 161 tests, 0 failures.
- **Gap check on the record collection** (`SyncCollection.swift`'s `RecordCollection`, now in the sync
  oracle's files): its two candidates both drop a one-line function's body, and neither compiles. Its logic
  is one-line closures the gap check's operators do not reach; the record world drives them all.

- **D23 — A Mac's own 1.4.3 write, never seen standing, and what is there made from a revision at or after
  it** (G22, G24).
  - (a) Ask where the history cannot tell: merge from the write's parent where the write did not change
    a field, and ask about every field the write changed where the two differ, an absent one too.
    Nothing is lost either way; some questions at the update, which D18 already allows.
  - (b) Take it as made from this write: no questions in G22 and G24. When a write raced this one in
    1.4.3's days, took its place, and more followed before this Mac synced, this write's changes go
    unasked. That is a loss S1 does not allow: it would need a limit on S1.
  - *Recommended: (a).* No law changes, and nothing is lost.

**D23 (a) taken (2026-12-15).** The person, asked D23, said "keep working"; I took it as going on with the
recommendation, (a), which changes no law.

- **The branch:** a Mac's own write never seen standing, what is there counting no writes of it. Made from
  a revision numbered after the write: from it, or from one that took its place, not known which, so
  `CollectionSync.uncertain(written)` is the base. Made from an older one, or one of the write's number
  with another hash: it took its place unseen, merged from the write's parent, as before.
- **The uncertain base:** where the write left a field as its parent had it, that value; where it
  changed one (made the item: every field), a value no item holds, leaf by leaf through structures, so
  the person is asked wherever the two differ, a field one side cleared too.
- **G22 and G24** are in `SyncCases.all`. Without the change G24 fails S1 and G22 fails S3; with it both
  pass. A's questions there are on 1.4.3's writes (D18). Unit test: `testAnUncertainBaseAsksWhatTheWriteChanged`.
- Suites: 162 tests, 0 failures.

**Campaigns after D23 (2026-12-15),** 1,000 histories each: three more.

- **G25 (both seeds, S1), fixed.** A text waited; the person cleared the note, then chose Keep the Other's.
  The choice put the text into a note that was not there: a note with a text only, which a Research note
  could not be read from, so `resolve` applied nothing, and said nothing. Fix: `ResearchItem.Note`
  reads a field missing as a new note has it ("", 0, no tags). Unit test.
- **G26 (0x95b2, S3), fixed.** B's rating, C's clear, the file deleted, C's copy written back. A had only
  taken B's rating; with the base found below, what A took is storage's now: but storage's note is
  gone, and A's note, the rating alone taken out, still differed from the base, so A was asked about
  the whole note. Fix: a structure cleared there, of which this Mac has only what it took from others'
  writes, is cleared here too. Typed in here, it is asked, as D21 says.
- **G27 (0x95a1, S3): the oracle's.** D23 asks about what this Mac's own 1.4.3 write changed. **I said
  these questions were D18's; that holds only where what is read is a 1.4.3 write.** G27 reads a counted
  write made from this Mac's 1.4.3 write through other 1.4.3 writes, which names it nowhere. D22's
  wording covers it ("nothing there says whether what is there was made from it"), but the oracle
  stopped at the line's end. Now: the line's end counts when it is this Mac's own 1.4.3 write that what
  was read names nowhere, not as its base nor by a `~rev.hash` mark. S3's limit text says so.
- Without its fix G25 fails S1 and G26 fails S3. Suites with Research's: 234 tests, 0 failures, 1 skipped
  by design (it needs the sandbox).

**Campaigns after G25–G27 (2026-12-15):** 0x95a1 passes all seven laws over 1,000 histories, both
collections. 0x95b2 found one, the oracle's:

- **G28 (S1), the oracle's.** B cleared and typed a new text; A, not synced, typed a text and cleared it.
  Storage ends with B's text. A's text came to A's clear, and B's text was typed with a clear in hand:
  by D20 it replaced them all. S1 took every clear as one only for a lost clear, not for a clear met on
  the way. Now it goes on until no new clear is reached. Calibrated both ways: rejected without A's
  clear, accepted with it.

**Tier 2's sync work done (2026-12-15).** Both campaigns, 0x95a1 and 0x95b2, pass all seven laws over
1,000 histories each, in both collections (0x95a1 on the build before G28's oracle change, which only
widens what S1 accepts of clears; the app is the same). Cases G1–G28 in `SyncCases.all`. The sync,
storage, Spec project and Research suites: 234 tests, 0 failures, 1 skipped by design. Next: U4 (tier 2b).

- **G29 (S3), fixed (2026-12-22, plan 98).** B clears a note and types a new text, so its rating and tags
  are left empty; A, with a text of its own, clears the note once it has read B's. A was asked: its clear
  against B's text, though the text was cleared with B's in hand. The merge took "the whole note cleared
  here" and "the rating and tags emptied there" for two different changes. Fix (`SyncMerge.field`): where
  one side cleared a whole structure and the other, field by field, only emptied some of it, the clear
  stands and nobody is asked; a field typed there is still asked about, as D21 says. The same history
  fails on the code before plan 98. Case G29 in `SyncCases.all`; unit test in `SyncMergeTests`.
- **G30 (S3), the oracle's: D29 (a) (2026-12-22, plan 98).** B types a text and syncs; A types one, so
  A's waits against B's. A clears the note, then chooses Keep the Other's on what waited: B's text again.
  B, which has not synced since, types another text over its own. B is asked: its text, or A's clear. That
  question is a true one: B never saw the clear. S3 calls it false: in the model A's choice puts B's text
  in place of the clear for everyone at once, so what B typed over its text counts as typed "with the
  clear in hand". The code before plan 98 gives the same answer to the same history. Plan 98 only changed
  how many storage calls a sync makes, and with it the histories the seed gives.
  The law's own seed reaches it: `testS3NoFalseConflict` failed until D29. Case G30 in `SyncCases.all`.
- Since plan 98 each sync also asks whether the collection's own folder is public (a public one is not
  synced), so the hand-made race orders of `raceOrder`, F2c and G18 name that call too. The laws and what
  the cases reach are as they were.

- **D29 — A choice another Mac has not heard of** (O1's model, from G30). *Asked, and taken as recommended,
  (a), on the person's word to go on, 2026-12-23; the person may reverse it.*
  - (a) The model notes which choices each Mac may have heard of: its own, and those of the Macs that synced
    before it did. S3 follows a choice only from a value typed where it had been heard of. S3's words, its
    limits, and what S1 accepts stay as they are. Calibrated both ways: B's question is accepted when B had
    not heard of the choice, and rejected when it had. Tried in a copy: all seven laws pass, G30 with them.
  - (b) Keep the model, and give S3 a limit: a conflict after a choice made on another Mac is not judged.
    Shorter, but S3 would then miss false questions the app could really ask.
  - *Recommended: (a).* The app does what plan 45 says, and the law keeps all it catches today.

- **D24 — U4's reach: which sections it knows** (tier 2b).
  - Today U4 knows the sections the manual names under a heading that carries them. There are two,
    Recent Searches and Saved Queries. It catches the gap the person found. Whether it catches the next
    one depends on whether the manual names that section the same way, and most are not.
  - (a) Add a "Sections" table to `docs/manual/COVERAGE.md`. It lists every titled box, list and panel
    on each screen, by its title on screen, with its screen, its tabs and the heading that describes it.
    U4 reads it as its model. U4 then fails on each section without a tag, without an area that says
    where it is, or without words that lead to it. Each is fixed as Saved Queries was, oracle first.
    Tier 2b grows by the table (about 11 screens) and the fixes U4 asks for.
  - (b) Keep the model as it is. A section joins when the manual names it under a heading that
    carries it.
  - (c) (a), for the screens the person names first.
  - *Recommended: (a).* It is what "the manual's map" means for sections, and the person can check it.
    It is also what makes the plan's "U4 will say which other sections do" true.

- **D25 — U4 (d): must the reply that names a screen tie it to the start?** (tier 2b, from D24's gap
  check)
  - The approved (d) lets the walker follow a screen "that a reply it has read names": any reply, about
    anything. `list_apps` names the portal in three areas' places. So from "Canfar Images" the walker
    goes to the portal whether or not any reply says Canfar Images is there, and the target that holds
    the start's words does the rest. The walker also knows which screen it wants. It goes there the
    moment a reply names it, where an assistant would have to choose among every screen named.
  - So the places back each other up. With any one of seven dropped, every walk still reaches its section
    (441 of 441), and the gap check calls those mutants survivors.
  - (a) Tie it: the walker follows a screen only from one line of a reply (one area, or one tool) that
    names the screen and holds every word of the start, or the section's title. A screen whose own
    description holds the start stays as it is ("Runs" is in what `navigate_to` says of
    `remoteCompute`). Each place then holds its own sections, and the gap check can kill its mutant.
    Walks that fail then are fixed as the others were, oracle first.
  - (b) Keep the words as approved, and write the seven down as equivalent mutants.
  - *Recommended: (a).* The law says the walker "stands in for the weakest assistant", and a weak
    assistant does not go to the Portal for Canfar Images because the Batch Jobs line names the Portal.

- **D26 — G2's reach** (tier 3). *Taken under the person's goal as recommended, (a); the person may
  reverse it.*
  - G2 says "a call's kind is what it does". To check it for all 280 tools would need a fake of every
    service they call.
  - (a) G2 in two halves.
    - **Files:** every way a tool writes into the download folder, by the promise of "Files on this Mac":
      "as new files — never over one".
    - **Removals:** what the gate world can see (images, saved queries). Recent searches and recent
      launches are histories, where the oldest going as a new one comes is what "recent" says. An edit of
      a record's fields is a change, as ChangeKind files it under "Adds or changes".
    - Saved queries are kept until the person deletes them: the cap of twenty dropped one (P8).
  - (b) Every write tool against a fake world: a fake of each service first.
  - *Recommended: (a)*, (b) as the fakes come.
- **D27 — O3 and the notes** (tier 3). *Taken under the person's goal as recommended, (a); the person may
  reverse it.*
  - (a) The notes typed in the Project tab are edits too, saved as they settle: O3 draws them (P6). A
    title is saved as the person commits it, and is not drawn.
  - (b) Titles and notes are left out, as first written.
  - *Recommended: (a).*
- **D28 — An empty line from the client** (tier 5, O5's design question). *Taken under the person's goal as
  recommended, (a); the person may reverse it.*
  - What happens now: `FrameCodec` gives an empty line back as an empty payload, though its comment says
    it skips them. The bridge passes it to the app, which drops it as a malformed frame and logs it.
  - (a) The decoder stays the inverse of `encode`, as F1 asks: an empty payload framed is an empty line,
    and it decodes back to one. The bridge drops a line of only spaces, tabs or a CR from the client: it
    is a keep-alive, not a message. The comment says so.
  - (b) The decoder skips empty lines, as its comment said. F1 then holds only for payloads that are not
    empty, and a peer's empty payload is lost without a word.
  - *Recommended: (a).* A keep-alive is the bridge's business, and the codec stays a plain inverse.

## Rules (as plans 59 and 63)

- Commit only on the person's word.
- Oracle first: a bug a probe finds goes into the oracle before it is fixed.
- A law changes only on the person's decision, and that is recorded.
- A test is strengthened, never weakened. A failing oracle means the code is fixed, unless the model is
  proven wrong, and then that is said.
- Every finding has a probe the person can run again; a claim without one is a suspicion, and says so.
- No warnings, no failing tests, no unexplained skips at the end of each tier.
- Oracles run in the test host, never against the person's running Verbinal.
- XcodeGen for new files. CI is Xcode 16.4.
