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
  - **Done 2026-12-14** (record below), committed 75034079.
- **Tier 1 — O1, the sync.** *Done 2026-12-14, not committed: 21 findings, each a case of the oracle, all
  fixed; the six laws hold (record below).*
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
- **Limits:**
  - One collection, Research's notes; two or three Macs.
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
