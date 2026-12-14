# Plan 63 — Tests that prove something: a review of validity and checks

Branch `1_4_3`. Asked by the person on 2026-11-13: "could we have a review our tests on validity and
checks? we do not want tests that check whether folder is not empty.... make a plan for that please;
develop criteria based on the Pragmatic Programmer principles".

Status: **planned**, nothing changed yet. The criteria and the decisions (D1–D6) are the person's to agree
on before tier 1.

## Why

Two tests were skipped on 2026-11-13, and neither proved anything in any run we make:

- **The kit's `testRealProductsWhenThereAreAny`** (`SpectrumReaderTests.swift:267`).
  - It runs only when `VERBINAL_REAL_SPECTRA` names a folder, so it skips in every run, CI included.
  - When it does run, its one check is that the folder is not empty. The rest is printing.
- **The app's `ProbeScriptRunTests`** (`ProbeScriptRunTests.swift:28`). It needs a working
  `/usr/bin/python3` inside the sandboxed test host, so it skips here.

A first scan (below) shows these are not alone. Some tests only check that something is there, not what
it is. Some check nothing. Some make pictures for a person to look at. Some wait by sleeping.

## The criteria

Each criterion comes from a principle of *The Pragmatic Programmer* (Hunt and Thomas, 20th anniversary
edition). It is followed by what it asks of a test, the question that judges it, and an example from our
suites. A test must meet all of them, unless the triage records why one does not apply.

**C1 — Don't Assume It, Prove It; Test Your Software, or Your Users Will.**
A test checks what the code is for: the value, the state, the words the person reads. A check that
something exists (`XCTAssertNotNil`, `!isEmpty`, `count > 0`, "the folder is not empty") is enough only
when existence *is* the behaviour. `ObservationNote.isEmpty` and a bundled sound being there are two such
cases.
- *Question:* could a wrong implementation that returns any non-nil, non-empty value pass?
- *Example:* `VOSpaceXMLParserTests.testParseVOSpaceDatePlainZ` checks only that a date came back. It
  should check that the date is 2024-03-15 10:30:45 UTC.

**C2 — Use Saboteurs to Test Your Testing; Failing Test Before Fixing Code.**
A test fails when the behaviour it is about breaks: we break the code on purpose and watch it fail.
- *Question:* name one change to the code under test that this test catches. If none, it is not a test
  of that code.
- *Example:* `FITSTests.testRenderWithLogStretch` passes with a linear stretch, or with any image at all.

**C3 — Don't Program by Coincidence.**
A test passes for the reason it states, and not because of:
- the order tests run in, or state they share, such as the test host's defaults (the `TermsForTests`
  lesson);
- the wall clock, or a sleep long enough on this Mac;
- what this machine happens to have (python3, an unlocked screen).
- *Question:* would it give the same answer on CI, on a slow machine, alone, and in a different order?
- *Example:* the 129 tests with `Task.sleep` or `Thread.sleep`. Each is judged: a wait for an event, or
  an injected clock, instead of a guess at a duration.

**C4 — Test State Coverage, Not Code Coverage; Use Property-Based Tests to Validate Your Assumptions.**
A test covers the states and boundaries that matter: none, one, many, the edge, past the edge, invalid,
and each transition of a state machine. Numerical code gets known answers from outside the code, and
properties: round trips, invariants, monotonicity, conservation.
- *Question:* which states of this unit are not tested, and does any of them matter?
- *Example:* a validator tested only below its threshold, never one byte past it.

**C5 — Find Bugs Once.**
Every bug fixed has a test that reproduced it, named for its finding (plan or QA id). The test uses the
real shape of the data it came from, such as a fixture cut from the real file.
- *Question:* does each finding in plans 15–62 point to a test that failed for its reason?
- *Example (met):* `PlotSignalRangeTests` and the ESPaDOnS fixture cut from `1525350i.fits` (plan 59).

**C6 — Test Early, Test Often, Test Automatically; Don't Use Manual Procedures.**
A test runs on its own, in CI and here, with no variable to set and no person to look. A skip is allowed
only for a stated platform condition that is met somewhere we run. A test skipped in every run we make
is a manual procedure. So is a test whose only output is a picture to look at, or lines printed for a
reader. Those move out of the suite, or become real checks.
- *Question:* where does this test actually run, and what does it decide there?
- *Examples:* the two skips above; `PortalCardsLayoutTests.testStoragesBarOnScreen` ("Pictures … to
  look at").

**C7 — A Test Is the First User of Your Code; Design to Test.**
A test uses the code the way the app or an assistant does, through its interface. Its expected values
come from outside the code under test: worked by hand, from a reference, from the spec, or from a real
product. They never come from calling the same code again. When a test can only reach a value through
private state, that is a design finding (make the contract visible), not a reason to check less.
- *Question:* if the code were wrong, would the expected value be wrong with it?
- *Example:* `CoordinatorVOSpaceRecoveryTests.testDefaultForegroundTimeoutIs600s` cannot see the value
  its name promises, so it checks nothing.

**C8 — DRY; Eliminate Effects Between Unrelated Things (orthogonality).**
- One behaviour is checked in one place.
- Tests are independent of each other, so a change breaks only the tests about it.
- Shared helpers build fixtures and ask the questions, but never hide the verdict.
- Long texts pinned word for word break on every edit of the prose. A text is checked for what it must
  say (the image named, the way out, the French), not for every word.
- *Question:* does this test break for a change unrelated to its claim, and does another test already
  check the same thing?

**C9 — Crash Early; Use Assertions to Prevent the Impossible.**
Failure paths are tested like success paths:
- each validator has its refused case;
- each typed error is checked for its kind and for what it tells the person;
- "it doesn't throw" is never the only check of a result.
- *Question:* is the unhappy path of this unit tested, and is the error's content checked?
- *Example:* `SessionDeleteTests.testASessionAlreadyGoingCountsAsDeleted` only doesn't throw. Its name
  says the session counts as deleted, so that is what it must check.

**C10 — Don't Live with Broken Windows; Coding Ain't Done 'Til All the Tests Run.**
A run of the suites shows no warnings, no unexplained skips, and no printed noise. There are no
commented-out tests and no tests that "just shouldn't crash".
- *Question:* would a reader of this run's log see anything to wonder about?
- *Example:* `NetworkPathMonitorTests.testStartIsIdempotent` ("No assertion needed — just shouldn't
  crash").

**C11 — Name Well; Rename When Needed.**
A test's name is a claim, and its body checks that claim, all of it.
- *Question:* does the body prove what the name says?
- *Example:* `BlinkAlignerTests.testAlignedTransform_SameWCS_CentersReferencePoint` checks only that a
  transform came back, not that it centres anything.

## The suites today (scan of 2026-11-13)

A heuristic scan counted, per test function, the checks in its body; the "weak" ones are existence-only
(`NotNil`, `!isEmpty`, `count > 0`). It is a guide to where to look, not a verdict. It misses checks made
in a helper, by `wait(for:)`, or by `numpy.testing`, and it counts `XCTAssertFalse(note.isEmpty)` as weak
even where emptiness is the point.

| Suite | Files | Tests | Checks | No check in body | Only existence checks | Sleep | Skip |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| app (`VerbinalTests`) | 295 | 2663 | 8630 | 16 | 32 | 109 | 5 |
| iOS (`VerbinalIOSTests`) | 11 | 54 | 183 | 0 | 0 | 0 | 0 |
| kit (`VerbinalKitTests`) | 67 | 535 | 2112 | 0 | 3 | 14 | 4 |
| MCPCore (`MCPCoreTests`) | 9 | 74 | 181 | 1 | 0 | 6 | 0 |
| recipes (Python, run on CANFAR) | 12 | 142 | 386 | 3 | 0 | 0 | 4 |

Also: 935 tests have exactly one check. That is not wrong in itself, but they are where C1 and C4 are
most often missed.

Kinds already seen among the flagged tests (each to be triaged one by one):

- **Checks nothing:** "just shouldn't crash" (`NetworkPathMonitorTests.testStartIsIdempotent`); a
  name that promises a value it cannot see (`testDefaultForegroundTimeoutIs600s`); constructs a view and
  stops (`ManifestDetailSheetTests.testSheetConstructsForTypicalManifest`).
- **Only doesn't throw, where a result is claimed:** the `LaunchHeadlessJobValidationTests` passes
  (five), `DeleteSessionsBulkValidationTests.testCapBoundaryAccepted`,
  `ReadVOSpaceFileTests.testHardCapBoundary`, `SessionDeleteTests.testASessionAlreadyGoingCountsAsDeleted`.
- **Only that something exists:** dates that parse (`SharedFormattersTests`, `VOSpaceXMLParserTests`);
  images that render (`FITSTests`, `FITSParserDetailTests`); a transform that comes back
  (`BlinkAlignerTests`); texts that are "non-empty" (`RowStateLabelTests`, `SessionDisplayHelpersTests`,
  `PortalCacheRelativeFormatterTests`, `ListSessionImagesGuidanceTests`); `testPackageVersionIsNotEmpty`;
  the real-products test.
- **For a person to look at:** pictures written by layout tests (`testStoragesBarOnScreen`), and printed
  lines (`testRealProductsWhenThereAreAny`, `PastedCodeTests`, `test_runner.py`).
- **Flagged but sound:** checks made in a helper (`FITSViewSnapshotTests.check`), an expectation waited
  for (`RelayWatchesTests`), `numpy.testing` (the three recipe tests), and existence as the behaviour
  (`AppPolishTests` sounds, `ObservationNote.isEmpty`).

## Tiers

**Tier 0 — The guard (first, so nothing new slips in).**
A guardrail test, `TestQualityGuardrailTests`, in the style of the parity guardrails. It reads the test
sources of all four Swift suites and fails on:
- a test function with no check, and no helper check or `wait(for:)`;
- a test whose every check is existence-only;
- a skip whose condition is not a named platform condition;
- `print(` in a test.

What is there today goes in an allowlist, each entry with its file, line and criterion. The allowlist only
shrinks, and the plan is done when it is empty. Recipe tests are held to the same rules by a check in the
`.verbinal/dev-checks` bundle that runs them on CANFAR, since no Python runs on the Mac.

**Tier 1 — Triage.** Each flagged test, and each of the 935 one-check tests in the modules of D5, is
judged against C1–C11. The verdict goes in a table in this plan:

| Test | Criteria missed | Verdict | Change |
| --- | --- | --- | --- |

A verdict is **keep** (sound; the scan was wrong), **strengthen** (same test, real checks), **replace**
(a different test proves the claim), or **move** (out of the suite: a dev tool or a picture to look at).
A test is never weakened, and a check is never dropped to get green ("Fix code, not tests").

**Tier 2 — Strengthen, one area at a time.** Smallest first: formatters and parsers, then validators and
errors, then renderers, then services. Each change is shown in three steps:
1. a sabotage of the code that the old test lets through;
2. the strengthened test failing on that sabotage;
3. the test passing on the real code.

The sabotage itself is never committed.

**Tier 3 — Saboteurs.** *Moved to plan 95 (decided 2026-12-14, D6): its gap check, `scripts/oracle-gaps`,
does this pass, and its oracles meet C4.* A sampled mutation pass on the modules that decide what the person
sees or what runs:
- `ComputeRunner`, `ComputeDrift`, `ComputeState`;
- `SourceFacts`, `PlotRange`, `MeasuredText`;
- the spectrum readers;
- the proposal gate;
- the recipes (on CANFAR, through `run_code` bundles).

Each mutant is one change: flip a comparison, drop a branch, return a constant, or move a boundary by one.
Every mutant that survives gets a test, or a note in the plan on why it cannot matter.

**Tier 4 — Skips and manual procedures.**
- The real-products test becomes small fixtures cut from the real files, with real checks: orders, air
  or vacuum, units, the correction applied. The opt-in run goes, or moves out of the suite (D2).
- `ProbeScriptRunTests` is made to run in the sandboxed test host, or moved (D3).
- Picture-making layout tests check what the pictures were for, through layout or AX reads, and keep
  writing pictures only as an extra.

**Tier 5 — Time.** Every sleep is judged under C3: a wait for an event, an injected clock, or a stated
reason that it is not a guess. Then the app suite runs three times in a row, and once in random order
where XCTest allows it, with no test changing its answer.

## Decisions for the person

- **D1 — Where the guard lives.** (a) A Swift guardrail test in the app suite: it runs in CI and fails
  the build. (b) A script in `.verbinal/dev-checks`: local only. *Recommended: (a).*
- **D2 — The kit's real-products test.** (a) Fixtures cut from the real files, and the opt-in test
  removed. (b) Kept as an opt-in tool outside the suite. *Recommended: (a).*
- **D3 — `ProbeScriptRunTests`.** (a) Fake both interpreters, so it runs in the sandboxed host without
  `/usr/bin/python3`. (b) Leave it to the machines that have one. *Recommended: (a).* It checks a bash
  script that runs on CANFAR images, and needs no Python of the Mac's.
- **D4 — The recipe tests (Python, on CANFAR).** In this review: (a) yes, judged by the same criteria,
  run through `run_code` bundles; (b) not now. *Recommended: (a).* This touches plan 60's open question
  of whether tests become notebooks too.
- **D5 — How deep tier 1 goes.** (a) Every flagged test, and the one-check tests of the modules in tier
  3. (b) All 3468 tests. *Recommended: (a), then (b) by area as time allows.*
- **D6 — Long texts pinned word for word** (tool descriptions, manual tables). (a) Check what each must
  say. (b) Keep the pins: they catch any change, wanted or not. *Recommended: (a) for prose, (b) for
  generated tables, which must match their source exactly.*

## Rules (as plan 59)

- Branch `1_4_3`; commit only on the person's word.
- A test is strengthened, never weakened; a failing test means the code is fixed, unless the test is
  proven wrong, and then that is said.
- No warnings, no failing tests, no unexplained skips at the end of each tier.
- No Python on the Mac: recipe tests run on the compute image, through `run_code` bundles in
  `.verbinal/dev-checks`, kept and never in git.
- XcodeGen for new files; CI is Xcode 16.4.
