# Plan 95 — Oracles: laws, models and generated histories that find our bugs

**Date:** 2026-12-14. **Branch:** `oracles`, from `1_4_4` (D7). **From:** "let's get back to bugs search and
code, UI/UX improvements, could we look at tanstack oracle? how can we implement the same within our app?" (the
person).

**Decided (2026-12-14):** "agree with all recommendations, start tier 0" (the person). D1–D7 are taken as
recommended below. **Status:** tier 0 done, not committed; tier 1 next.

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
    empty payload, and the bridge passes it on to the app.

## Tiers (each one commit on the person's word, tests failing first)

- **Tier 0 — OracleKit.**
  - The generator, runner, shrinker, replay line, law registry and calibration helper.
  - Its own tests: a known-wrong function is caught, a failure shrinks to a few operations, and a printed
    replay line fails again with the same verdict.
  - **Done 2026-12-14** (record below).
- **Tier 1 — O1, the sync.**
  1. Probes, and findings presented as classes of bugs, with their authority quoted.
  2. The laws, for the person to approve.
  3. The oracle.
  4. Each bug goes into the oracle before its fix.
  5. Calibrations and a reach history for each boundary.
- **Tier 2 — The gap check.**
  - `scripts/oracle-gaps` (D2), run on O1's owned files.
  - Each surviving mutant is investigated: the histories, the observations or the comparison is improved,
    and the check runs again.
  - This is plan 63 tier 3, made concrete (D6).
- **Tier 3 — O2 and O3.**
- **Tier 4 — O4:** FlowLayout first, then U1–U3 in the AX tests.
- **Tier 5 — O5.**
- **Tier 6 — Keep it.**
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
