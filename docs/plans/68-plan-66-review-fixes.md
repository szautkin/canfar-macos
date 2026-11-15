# Plan 68 — Plan 66's review: what the science and the flows still get wrong

Branch `1_4_3`. The person, 2026-11-14, after a review of plan 66's commits (732ad72e, a2ff6c44,
4b2c206f, c41ffbbe, 07b99806): "make a dev task to address issues"; then, on the two decisions,
"agree"; then "stop working, just review and dev plan detailed for fixes by the other agent".

This document is the review and the plan, written for the agent who builds it. Read "For the agent who
builds this" and "What is in the working tree" before anything else.

## For the agent who builds this

- **The review was by reading.** No test and no recipe was run for it. Each task starts by showing its
  fault with a failing test; if the test passes on the code as it is, the reading was wrong — say so in
  Status and drop the task, do not bend the test.
- **Tests first, from answers known without the code under test**, each fix shown failing undone
  (plan 63's criteria; the person's rule: fix the code, never the expectation).
- **No Python on the Mac.** The recipes (`Verbinal/SpecViewer/Analyses/Resources/verbinal_analysis/`)
  and their tests (`Verbinal/SpecViewer/Analyses/tests/`) run on CANFAR, through Verbinal's `run_code`,
  as a bundle kept in `.verbinal/dev-checks/` (never deleted, never in git). Make bundles with
  `COPYFILE_DISABLE=1` and `tar --no-xattrs` (plan 66 piece 0: `._` files fail the stray-file test).
  All 159 recipe tests passed there at 07b99806.
- **Outside calls only through Verbinal's tools; test data from CADC's collections first**: JCMT
  16293-2422 CO 2–1 and C¹⁸O 2–1 (`acsis_00018_20070712T061512`), CFHT ESPaDOnS Betelgeuse, SPIRou
  Gl 251 — all already in the person's projects.
- **The gates** (CONTRIBUTING.md), every one, with no warning and no failing test left, old ones too:
  ```bash
  xcodebuild test -project Verbinal.xcodeproj -scheme Verbinal \
    -destination 'platform=macOS' -derivedDataPath .derivedData CODE_SIGNING_ALLOWED=NO
  (cd shared/VerbinalKit && swift test)
  xcodebuild build -project Verbinal.xcodeproj -scheme VerbinalIOS \
    -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
  ```
  At 07b99806: kit 578, app 2735 (1 skipped). An app build that fails on Metal needs
  `xcodebuild -downloadComponent MetalToolchain` — ask the person first. `xcodebuild test` while the
  person's Verbinal runs can disturb its MCP sidecar: tell them before running it.
- **The repo is XcodeGen**: a new file means `xcodegen generate`, never a hand-edited pbxproj.
- **Strings**: new English strings need their French in `Verbinal/Resources/Localizable.xcstrings`,
  keys added by hand; an Xcode IDE build rewrites that file (stale marks) — discard such a rewrite
  after a JSON check, never commit it.
- **A recipe that changes gets its version raised** in the recipe (`VERSION`) and in its descriptor
  (`shared/VerbinalKit/Sources/VerbinalKit/SpecAnalysis/SpectrumAnalyses.swift`); the manual's table
  (chapter 17, English and French) is made from the catalogue's `summary` and `method`.
- **A tool whose arguments or answers change**: `docs/agent-ui-parity.md` and the tool's description.
- **Each piece is seen on the person's rebuild** (`capture_view`, `get_spec_view`, `list_ui_targets`)
  before it is called done. The person builds and launches; do not launch the app yourself.
- **Commit only on the person's word.** Never tag.

## What is in the working tree (2026-11-14, uncommitted, never built, never run)

T1 was started and stopped on the person's word. What is there compiles in the reader's head only.
Either build on it or `git checkout` these files and start T1 clean — the design below is the same.

- **Done, the plumbing** — a run says the unit its spectral parameters are in when it has no band:
  - `shared/…/SpecAnalysis/AnalysisRequest.swift`: `AnalysisRequest.parametersUnit` (and its `init`
    argument), `AnalysisCall.parametersUnit` and `AnalysisCall.spectralParametersUnit`
    (`band?.unit ?? parametersUnit`), `AnalysisRun.parametersUnit` (optional, so an older `run.json`
    reads).
  - `shared/…/SpecAnalysis/AnalysisRunner.swift`: `call(for:)` passes it, only without a band;
    `cacheKey` carries it (absent when nil, so every key from before is the same).
  - `Verbinal/SpecViewer/Analyses/AnalysisSetup.swift`: `AnalysisSetup.parametersUnit`,
    `spectralParametersUnit` (nil unless no band and a spectral parameter is given),
    `analysisRequest` passes it.
  - `AnalysisInspector.swift` (the form's setup) and `MCP/AppState+AnalysisTools.swift` (the tools'
    setup, `check_analysis`'s request, the proposal) give `viewer.runSpectralUnit?.machine`.
  - `MCP/AnalysisTools.swift` (`AnalysisToolRequest.parametersUnit`), `Projects/SpecProject.swift`
    (`Run.Request.parametersUnit`, a failed run's request), `AnalysisRunLoading.swift` (`setup`).
- **Done, the test, expected to fail until the fix:** `VerbinalTests/CanfarEngineTests.swift`,
  `testRangesGoInTheSpectrumsUnitWithoutABand` — no band, `[654.5, 656.0]`, `parametersUnit: "nm"`, a
  spectrum kept in Å: the request sent holds `[6545, 6560]`.
- **Not done:** the fix itself (`CanfarEngine.inDataUnit`), the recipe's part, every other test, and
  the build. See T1.
- **Also there:** `Verbinal/Resources/Localizable.xcstrings` modified before this work — the same
  3,349 keys and content as HEAD, 458 more marked stale: Xcode's rewrite, to discard (T8).

## The review — what holds, so it is not done again

- **Line moments** (`recipes/spec_line_moments.py`): the channel widths, the three moments and their
  first-order σ are right; specutils agrees to 1e-13 (plan 66). The km/s values
  (`AnalysisInspectorParts.velocityRows`, `VelocityValues`) convert intervals through dv/dx at the
  centroid, where the first-order error cancels: good on any velocity convention.
- **Baseline** (`recipes/spec_baseline.py`): `w = 1/σ` is `Polynomial.fit`'s weight for σ; the centring
  and the fit's own domain keep order 7 well conditioned; the rms's degrees of freedom are right.
- **Display smoothing** (`shared/…/Spectral/Spectrum1D+Smoothing.swift`): the kernels, the weights
  renormalized at an edge and beside a gap, √Σw²σ², segments apart; display only.
- **Stack epochs' carried medium and frame**: set only when every epoch shares them.

## The tasks

### T1 — Baseline's Leave out is ignored without a band (a wrong answer, silently)

- **The fault.** `CanfarEngine.inDataUnit` (`Verbinal/SpecViewer/Analyses/CanfarEngine.swift:263`)
  begins `guard let band = call.band … else { return call.parameters }`: a run's spectral parameters
  are converted to the data's unit only when it has a band. Baseline is the first analysis with a
  spectral parameter (`exclude`, `.ranges(unit: .spectral, max: 8)`) and an optional band. With no band
  and the plot in another unit than the file's (nm shown, Å in the file; Hz and GHz the same way), the
  windows go as typed, hold no channel, and the polynomial is fitted through the line. A non-empty
  `exclude` also turns the clipping off (`if not exclude:` in `fit_baseline`), and the recipe says
  nothing of a window that holds no channel.
- **Not touched by it:** a velocity axis (`SpecViewerModel.runSpectralUnit` is the file's own unit
  there) and a run with a band.
- **To do.**
  1. `CanfarEngine.inDataUnit`: convert from `call.spectralParametersUnit` (the band's unit, else
     `parametersUnit`); with neither, as given. Its doc comment says both.
  2. `spec_baseline.fit_baseline`: after the windows are applied, a window that took out no usable
     channel is a warning `("emptyWindow", "The window 654.5–656 holds none of the spectrum's
     channels: nothing is left out for it.", {"lower": …, "upper": …})`; when windows were given and
     none of them holds a channel, `InvalidInput("exclude", …)` — fitting through the line is not an
     answer. `VERSION` and the descriptor to 1.1.0.
  3. `AnalysisWarnings.swift`: `("spec_baseline", "emptyWindow")`, English and French (with T8).
  4. Where a run's parameters are shown back or read by a tool (`get_analysis_run`, the Runs list's
     detail, Show Code's header), say `parametersUnit` beside them when the run has one: a run kept
     with windows and no band is otherwise numbers with no unit. Find the places by where `run.band`
     is said (`grep -rn "run.band\|\.band\b" Verbinal/SpecViewer/Analyses Verbinal/SpecViewer/MCP`).
- **Tests.**
  - App, there already: `testRangesGoInTheSpectrumsUnitWithoutABand`. Show it failing before step 1.
  - App: `AnalysisSetup.spectralParametersUnit` — nil with a band, nil with no spectral parameter
    given (`exclude` empty), the unit otherwise (`AnalysisInspectorTests` or a new small file).
  - Kit: `AnalysisRunnerTests` — the cache key with and without `parametersUnit` differ; a key with
    nil equals the key the code at 07b99806 made (hold one known hash from before the change); an
    `AnalysisRun` JSON without the field decodes.
  - Recipe (CANFAR), `tests/test_baseline.py`: one window off the spectrum beside one on it warns
    `emptyWindow` and still leaves the other out; every window off is refused with input `exclude`.
- **Seen on the rebuild.** ESPaDOnS Betelgeuse (Å or nm in the file — check which), the plot in the
  other unit, The whole spectrum, order 1, Leave out around Hα: the Channels fitted fewer than the
  spectrum's by the window's, the baseline not pulled into the line.

### T2 — Line moments is for emission on a zero baseline, and does not say so

- **The fault** (`recipes/spec_line_moments.py`, `line_moments`). On an absorption line, or a
  normalized spectrum (continuum at 1): moment 0 integrates the continuum; `peak` is the continuum
  (`numpy.argmax(y)`); `lineCut` always fires (`y[0] > CUT * sigma[0]`); a clip leaves no channel of an
  absorption line (`used = y > clip * sigma`). Plan 66 lists "moments of an absorption line" among its
  optical cases; nothing tells the person it is not measured.
- **Decided (D1, the person: "agree"): say it, and stop there.** No `level` parameter, no equivalent
  width in 1.4.3.
- **To do.**
  1. A warning `notOnZero` when both ends of the window sit off zero on the same side: the median of
     the first and of the last `max(3, n // 20)` channels each more than 3 × its σ/√k from zero, same
     sign. Text: "The window's ends are at about {level} {unit}, not at zero: the moments are of a
     line on a zero baseline. Take the baseline or the continuum off first (Baseline; then run on its
     Subtracted spectrum)." Args: `level`. Without σ and without `rms`, no such warning (nothing to
     measure "off zero" against) — the `noErrorColumn` warning already asks for the rms.
  2. When `notOnZero` is said, `lineCut` is not: it is the same fact, and two warnings for it hide the
     one that helps.
  3. The descriptor's `summary`/`method` and the recipe's module words: "of an emission line on a
     zero baseline". The manual's table follows the catalogue; add one sentence under Line moments in
     chapter 17, English and French, naming Baseline as the step before.
  4. A caution before the run, where it can be known without running: the source's flux is
     "normalized" (`fluxUnitText`) → "A normalized spectrum's continuum is at 1: Line moments measures
     a line on a zero baseline." (`AnalysisCaution.swift`, beside `spec_line_moments.noErrorColumn`;
     follow how a caution of one analysis is keyed and tested in `AnalysisCautionTests`.)
  5. `VERSION` and the descriptor to 1.1.0; `AnalysisWarnings.swift`, English and French.
- **Tests.** Recipe (CANFAR), `tests/test_line_moments.py`: a Gaussian over a continuum of 1 warns
  `notOnZero` and not `lineCut`; the same Gaussian on zero warns neither; a window that cuts a line on
  zero still warns `lineCut` only (the two ends are not both off zero — and when they are, on the same
  side, `notOnZero` is the truth). Kit: the caution on a normalized source, none on a K source.

### T3 — What σ(moment 0) covers

- **The fault.** σ(m0) = √Σσ²Δx² is the channels' noise alone, taken as independent. The live
  "130.95 ± 0.08 K km/s" leaves out the baseline's own uncertainty — the usual
  σ·Δv·√N_line·√(1 + N_line/N_base) — the correlation between channels of a smoothed or regridded
  product (ACSIS's among them), and the calibration (10 % and more at JCMT). The formulas are right;
  what they cover is not said, and a reader takes ± 0.08 for the measurement's uncertainty.
- **To do.**
  1. The `method` and the manual say it: "σ from the channels' noise, taken as independent — not the
     baseline's uncertainty unless the baseline's channels are given, never the calibration's".
  2. A new optional integer parameter `baselineChannels` ("Baseline's channels", range 2…, no
     default, `optional: true`, as `rms` is): given, σ(m0) is multiplied by √(1 + N/N_base), N the
     window's channels; σ(m1), σ(m2) are not (a constant offset moves them at second order only for a
     symmetric window — say so in the module's words, do not claim more). The result says it: a text
     output `sigmaCovers` ("the channels' noise and the baseline's, fitted on 6137 channels" / "the
     channels' noise alone").
  3. T5 fills `baselineChannels` from Baseline's run.
  4. Version with T2's (one bump to 1.1.0 if they land together).
- **Tests.** Recipe (CANFAR): seeded draws (3000, as the existing σ test) of a Gaussian line plus
  noise where, in each draw, the mean of N_base line-free noise channels is taken off the window
  before the moments — the scatter of moment 0 agrees with the widened σ within 10 %, and does not
  with the plain one (choose N_line ≈ N_base so the factor is √2, far outside 10 %).

### T4 — Baseline by clipping: what it cannot do, said

- **The faults** (`recipes/spec_baseline.py`, `fit_baseline`, the `if not exclude:` loop).
  - Wings under 3σ stay in the fit: the mask is not grown, and the baseline is pulled up beside the
    line.
  - One spread clips every channel (`clip * spread` on raw residuals), while the fit weighs each by
    its own σ: with unequal σ the noisy stretch is clipped as if it were lines.
  - The clip is about zero (`abs(residuals) <= …`), the spread about the residuals' median.
  - An order of 3 or more with no windows can follow a broad line; nothing warns.
  - Twenty rounds that end before the mask settles are not said.
  - `said` writes "0.3 + -2 (x − 230.53)²".
- **To do.**
  1. Clip on `(residual − median) / σ_i` when the file has errors, against 1.4826 × the MAD of that
     ratio; without errors, as now but about the median.
  2. After each round's clip, grow the left-out runs by one channel each side (a fixed rule, no
     parameter); the ends of the spectrum are not grown past.
  3. Warnings: `curvedWithoutWindows` (order ≥ 3 and no windows: "An order of {order} with no line
     windows can follow a broad line: give the windows, or lower the order."), `notSettled` (the rounds
     ran out: "The clipping did not settle in 20 rounds: give the line windows.").
  4. `said`: a negative coefficient joins with " − " and its absolute value; the first term keeps its
     sign.
  5. The descriptor's `method` says the clip is on residual/σ and the mask grown by a channel; version
     with T1's (1.1.0).
- **Tests.** Recipe (CANFAR), `tests/test_baseline.py`:
  - a Gaussian line with wide wings on the known polynomial, no windows: the baseline's largest error
    under the line is smaller with the mask grown than the bound the ungrown fit breaks (measure the
    ungrown error first, on the code as it is, and set the bound between the two: shown failing
    undone);
  - σ 0.02 on one half and 0.2 on the other, no line: more than 99 % of both halves fitted (as it is,
    the noisy half is clipped away);
  - each warning; `said` for a negative coefficient, exactly;
  - the existing clipping test keeps passing unchanged.
- **Mind** the known answer (`_known_answer`) uses windows, so it does not move; if it does, the code
  is wrong, not the answer.

### T5 — Baseline's rms reaches Line moments

- **The fault.** Plan 66 says Baseline gives the rms Line moments takes; nothing fills the field. It
  arrives only through the Subtracted product, and only when the file had no error column.
- **To do.**
  1. A suggestion kind beside `.bandPeaks` (`AnalysisParameter.suggested`, in the kit; the form's part
     in `Verbinal/SpecViewer/Analyses/AnalysisInspector+Suggestions.swift`): `.fromRun(analysis:
     "spec_baseline", value: "rms")` on `rms`, and `value: "channels"` on T3's `baselineChannels`.
  2. Which run: the latest Baseline run in the open project whose input is the selected source — by
     identity and choice — or, when the selected source is a Baseline product, the run that made it
     (`Spectrum1D.RunProduct.run`). No other source's, ever.
  3. A suggested value is shown as a suggestion is today (the person's typed value stays;
     `AnalysisInspectorModel.suggest`), with where it is from under the field: "from Baseline, run
     20261114-184828-0fe6".
  4. One trap: on a Baseline product whose file had errors, `rms` given overrides the file's σ in the
     recipe (`if rms is not None: sigma = full(rms)`). Suggest `rms` only when the selected source has
     no error column; `baselineChannels` always.
  5. Assistants: `spec_line_moments`' description says the two values come from `spec_baseline`'s
     answer (`rms`, `channels`); `check_analysis` on Line moments names the run they would be taken
     from. Parity document.
- **Tests.** App, `AnalysisInspectorTests`: suggested after a Baseline run of that source; not after
  another source's; not over a value typed; not `rms` when the source has errors; on a product, from
  the run that made it.

### T6 — A product of an as-observed spectrum can be put in a frame

- **The fault.** `Observation.described` (`shared/…/Spectral/Spectrum1D.swift:120`) and `DESCRIBED`
  (`verbinal_analysis/inputs.py`) carry `date_obs`, `ra`, `dec`, not `mjd`, `exposure`, `latitude`,
  `longitude`, `elevation`; `TextSpectrumReader.observation` (`…/Readers/TextSpectrumReader.swift:259`)
  reads none of the five back. `Observation.canBeCorrected` needs a time, the position and the site:
  a Baseline or Normalize product of a topocentric source loses its barycentric and LSRK axes, and
  Radial velocity cannot correct it. Sources already in a frame — what plan 66's live checks used —
  are not touched.
- **To do.**
  1. The five keys in `described` (after `date_obs`), in `DESCRIBED`, and read back by the text
     reader into `mjd`, `exposure`, `siteLatitude`, `siteLongitude`, `siteElevation`.
  2. `CanfarEngine.send` already writes each key once (`described` before `meta`): keep that, its
     test (`testASourceGoesWithWhatItIs`) extended to the five.
  3. Stack epochs: when it put the epochs in a frame, the product is in that frame and must not
     carry a time or a site that would invite a second correction — drop the five from its meta then
     (`recipes/spec_stack_epochs.py`, where `frame` is set). They are shared only by epochs of one
     exposure in any case, but the rule is said, not left to chance. Version 1.3.0 if touched.
  4. Baseline and Normalize change what their product carries: versions raised (Baseline's with T1's;
     Normalize 1.3.0).
- **Tests.** Kit, `ProductSpectrumTests`: the round trip with the five keys; `canBeCorrected` true on
  the product read back, false with the site missing. App: `CanfarEngineTests`, each key once. Recipe
  (CANFAR): Baseline's and Normalize's products carry them; a stack that corrected its epochs does not.
- **Seen on the rebuild.** A topocentric source (find one in CADC's collections whose reader leaves
  the frame "As observed" and reads the site — ESPaDOnS `i.fits` before its heliocentric correction, or
  a JCMT `cal level 1`): its Baseline product offers the barycentric and LSRK axes its source does.

### T7 — Leave out, as a radio astronomer gives it

- **The fault.** On a km/s axis the form takes Leave out in GHz
  (`AnalysisInspector.swift:254`, `unit: viewer.runSpectralUnit`), while the tools take it in the unit
  shown (`AppState+AnalysisTools.analysisSetup` converts from `shownSpectralUnit`): two rules for one
  field, and a radio astronomer reads a line's window in km/s. Plan 66 P2 also left: the form
  suggesting the source's band marks. And, found reading: a run loaded back into the form
  (`AnalysisRunLoading.load`) sets its spectral parameters as kept, with no conversion to the unit the
  form is in.
- **Decided (D2, the person: "agree"): the form takes spectral parameters in the unit shown, km/s
  too; they are converted when the run is set up.** A run's record stays in the unit runs are set up
  in (plan 64 D6: the spectrum's own on a velocity axis).
- **To do.**
  1. The form: `AnalysisParameterField`'s `unit` is `viewer.shownSpectralUnit` for every spectral
     kind (`.number`, `.numbers`, `.ranges`); `AnalysisInspector.setup` converts what the model holds
     from the unit shown to `runSpectralUnit` with `CanfarEngine.spectralParameters` — the one function
     the tools already use — so the form and the tools go through one rule. Move that function out of
     `CanfarEngine` to where both read it naturally (it is not the engine's).
  2. What the model holds is in the unit shown; when the unit shown changes, the typed values are
     converted with it (as the band is) — or cleared with a word; choose converting, and test it.
  3. Suggestions: `AnalysisInspector.peaks` returns the unit shown (it converts to `runSpectralUnit`
     today).
  4. `AnalysisRunLoading.load`: a run's spectral parameters converted from
     `run.band?.unit ?? run.parametersUnit` to the unit shown before they go in the form.
  5. Leave out's suggestion: the selected source's band marks (`Mark.Kind.band`,
     `Verbinal/SpecViewer/Models/SpectralMarks.swift`), in the unit shown, when the field is empty; a
     new `suggested` kind `.bandMarks`. When the run is on "This band", only the marks inside it.
  6. The manual's paragraph (chapter 17, "Setting one up": "in the unit beside the field: the plot's,
     or on a velocity axis the spectrum's own…") becomes "in the unit the plot shows, km/s too", in
     English and French; the tools' descriptions already say the unit shown — check each
     (`spec_baseline`, `spec_fit_line_profile`).
- **Tests.** App: km/s typed on a frequency spectrum arrives in the request in GHz, low first
  (`SpecVelocityAxisTests`, beside the test at line 88); the unit shown changed, the typed windows
  follow; a run loaded back shows its windows in the unit shown; the suggestion from two band marks,
  and only those inside the band; `MenuChoice`-style window test not needed.
- **Seen on the rebuild.** JCMT 16293-2422 CO 2–1 on its LSRK axis: Leave out typed "-12 – 20", the
  field's unit km/s, the run's record in GHz, the same Channels fitted as plan 66's live run with
  230.508–230.557 GHz gave for the same window.
- **Depends on T1** (the unit a run with no band carries).

### T8 — Small

- `AnalysisWarnings.swift` has no case for `("spec_baseline", "fewFitted")`: French falls back to the
  recipe's English. Add it, with `count` and `of` in the warning's args (the recipe passes `{}` today),
  and the new warnings of T1, T2, T4. `AnalysisWarningsTests` for each.
- `Verbinal/Resources/Localizable.xcstrings` in the working tree before this plan: the same 3,349 keys
  and content as HEAD, 458 more marked stale — Xcode's rewrite. `git checkout` it before adding this
  plan's keys, on the person's word.

## Decisions

- **D1** — Line moments off zero: **(a), said only** (the person, 2026-11-14: "agree").
- **D2** — Leave out in the unit shown, km/s too: **yes** (the person, 2026-11-14: "agree").

## Order of work

1. **T1** — the one wrong answer. Small once the plumbing is in.
2. **T8**'s `xcstrings` discard, then **T6** — no decision, no recipe maths.
3. **T4** — with T1, one Baseline 1.1.0.
4. **T3**, then **T5** — one Line moments 1.1.0 with **T2**.
5. **T7** — last: it moves the form's unit for every spectral parameter, and reads best once T1 and T5
   are in.

One recipe bundle per group on CANFAR, all recipe tests run each time, not only the new ones. One
rebuild by the person per group; one commit per group, on their word.

## Done when

- every task's tests are in, each shown failing undone, and the three gates pass with no warning;
- all recipe tests pass on CANFAR, the count said here;
- the manual (English, French) and the parity document say what the app does;
- each "Seen on the rebuild" is seen, on CADC's data, and written in Status with the run's id;
- the memory index gets its line (`project_plan68_…`), and plan 66's "Left" for P2 is closed here.

## Status

- **2026-11-14.** Reviewed and planned; D1, D2 decided. T1's plumbing and its failing test are in the
  working tree, unbuilt (see above). Nothing else built; nothing committed.
- **2026-11-14, built, all of T1–T8, uncommitted; the rebuild's checks left.** Each task's fault was
  shown failing first: T1's engine test (654.5 sent for 6545 Å); the recipes' new tests on CANFAR
  against the recipes as they were (round A, `.verbinal/dev-checks/plan68-checks-a.tgz`: 176 tests, 11
  failures, 4 errors — the noisy half 26.8 % fitted, the polynomial "+ -2", no window said). Then:
  - **Recipes on CANFAR (round D, `plan68-checks-d.tgz`): 176 tests, all pass** (159 before). Its
    saboteurs (`saboteurs_plan68.py`, in the bundle only) undo one fix each and the test fails: the old
    `DESCRIBED` (Baseline's and Normalize's products), no drop from a framed stack, the mask not grown
    (bias at the line 7.4e-4 ± 0.6e-4 ungrown, 1.4e-4 ± 0.6e-4 grown, the bound 3e-4).
  - **T1:** `CanfarEngine.inDataUnit` converts from `spectralParametersUnit`; the runner keeps
    `parametersUnit` only with no band and a spectral value given (`AnalysisDescriptor.givesSpectralValues`);
    a key without it is the one 07b99806 made (held hash). **Found besides:** Show Code's Python converted
    spectral values only with a band, and never a `.ranges` value — the run as Python gave other numbers
    than the run; fixed, tested failing undone. The unit is said in `get_analysis_run` (`parametersUnit`),
    the result's Set row, the run's ECSV meta (`parameters_unit`) and Export All Runs (a column after the
    parameters). Recipe: `emptyWindow`; every window empty refused, input `exclude`. Baseline 1.1.0.
  - **T2:** `notOnZero` (ends k = max(3, n // 20), each 3σ/√k off zero, one sign) in place of `lineCut`;
    the `normalizedFlux` caution (`FluxUnit.saysNormalized`: "normalized", not "relative"). Line moments 1.1.0.
  - **T3:** `baselineChannels` (optional count, typed; not a stepper starting at 2); σ(m0) × √(1 + N/N_base),
    held to 3000 draws within 10 %; `sigmaCovers` as two fixed sentences — the app says them in French —
    the channel count being the run's own parameter.
  - **T4:** clip on (residual − median)/σᵢ, mask grown one channel each side; `curvedWithoutWindows`,
    `notSettled` (`rounds`); `said` with " − ", the first term's sign, "(x + 5)" about a negative centre.
    The wing test's first design (±v pairs for noise) was noise-dominated — a clipped outlier unpairs its
    partner — so it is a bias over 1000 seeded draws on 101 channels.
  - **T5:** `.fromRun(analysis:value:)`; the run that made the selected product, else the latest of that
    analysis on the selected source by identity and choice. **Narrowed from the plan, for the person to
    confirm:** `baselineChannels` is suggested only on Baseline's own product — the spectrum the baseline
    was taken off; on the raw source it would widen σ for a baseline never subtracted. The rms only for a
    spectrum without usable errors. `check_analysis` answers `fromRuns` (value, run); the schema says where
    each comes from; the catalogue refuses a suggestion naming a value its analysis does not give.
  - **T6:** the five keys in `described`, `DESCRIBED`, read back; `readerVersion` 4 (a product reads
    otherwise); a stack put in a frame drops `WHEN_AND_WHERE`. Normalize 1.3.0, Stack 1.3.0.
    **An expectation changed by this task, said:** `testASpectrumsObservationGoesOnlyWhereAsked` held that
    time and place go only to an analysis that asks; T6 sends them with every source, so it is now
    `testASpectrumsTimePlaceAndFrameGoWithItEachKeyOnce`.
  - **T7:** the form in the unit shown, km/s too; `AnalysisDescriptor.spectralValues` the one rule (out of
    `CanfarEngine`); `AnalysisInspectorModel.valuesUnit`/`follow`; loading a run converts from its unit;
    `.bandMarks` suggestion (inside the band on "This band"). **Found besides:** "Change and Run Again",
    the remedies' tool calls and a failed run's call gave a tool the run's values in its unit (GHz) where
    tools read the unit shown (km/s); now in the unit shown. Two conversions undone, their tests fail.
  - **T8:** `fewFitted` with `count`/`of` (as text: 1201, not 1,201) and every new warning, English = the
    recipe's, French. Strings: Xcode's rewrite (458 stale marks) discarded on the person's word; the
    catalogue is HEAD's plus this plan's keys (146 lines).
  - **Manual** (en, fr): Setting one up (the unit shown, the suggestions); Line moments, Baseline and σ after
    the table; the table regenerated. **Parity:** the form's suggestions; `parametersUnit`.
  - **Gates, all green, no warning:** kit 586 (1 skipped, `VERBINAL_REAL_SPECTRA`, as before) + MCPCore 74;
    app 2744 (1 skipped, as before; 2735 at 07b99806); iOS builds.
  - **Committed on the person's word, 2026-11-14.** **Left:** the person's rebuild and each "Seen on the
    rebuild" (T1, T6, T7) on CADC's data, with the run ids here; the person's word on T5's narrowed rule.
- **2026-11-14, on the person's rebuild (6f69ebad), seen on CADC's data, project 16293-2422 in storage:**
  - **T7:** JCMT 16293-2422 CO 2–1 (`acsis_00030_20260506T112944`) on its LSRK axis: an assistant's band
    mark over 230.508–230.557 GHz suggested Leave out "-14.3268 – 49.393" km/s, said "From the band marks
    on the spectrum"; run `20261114-235906-32c0` (1.1.0) kept `exclude` [[230.508, 230.557]] GHz,
    `parametersUnit` GHz, fitted 6137 channels, rms 0.0716 K — plan 66's run `20261114-184828-0fe6` exactly;
    its `call` gives the window back in km/s.
  - **T1:** ESPaDOnS Betelgeuse `1573200i` (nm in the file), the plot in Å, the whole spectrum, order 1,
    Leave out 6555–6570 Å: run `20261115-000052-28df` fitted 212644 of 213421 channels — 777 fewer, the
    777 points the spectrum has in 655.5–657.0 nm across its two orders (get_spectrum); `parametersUnit`
    Angstrom; the result's Set row "Leave out 6555 – 6570 Å"; the baseline flat through Hα.
  - **T6:** that product's meta carries mjd, exposure, latitude, longitude (the ESPaDOnS reader gives no
    elevation); the JCMT product carries mjd (its reader gives no site); the new JCMT product offers the
    LSRK and barycentric axes, the old one barycentric only. **Not seen:** a product of a spectrum as
    observed put in a frame — no such source at hand; the kit test holds it.
  - **T5:** check_analysis on the new product: `fromRuns` baselineChannels 6137 from `20261114-235906-32c0`,
    no rms (it has σ), no cautions.
- **2026-11-14, two gaps found doing the checks, fixed (uncommitted):**
  - **No tool reached the analysis form** — choosing an analysis once the list folds, typing a value, the
    Band row, ticking sources, Change and Run Again; the check asked the person to click. The person: "ai
    agent should be able to do 100% that user can do with ui elements". New live tool `set_analysis_form`
    (`analysis`, `listOpen`, `values` as JSON or as typed, `band`, `sources`, `fromRun`; answers the form:
    each value set/suggested/default and from which run, cautions, `waiting`, `call`); parity rows;
    three tests through the tool.
  - **QA report, 2026-11-14 (session 5FAA8D22):** Line moments on Baseline's product — check_analysis named
    baselineChannels 6137, but its `call` and the tool ran without it (run `20261115-002942-0c55`: σ(m0)
    the channels' noise alone), where the person's Run would have sent the form's 6137. Now the analysis
    tools and check_analysis take the values the form fills when not given (null leaves one out), and the
    proposal and answer say from which run. The rule of each is the descriptor's
    (`RunValueRule`: `.onItsProduct` for the channels, `.withoutErrors` for the rms); the schema had said
    "else its latest run" of the channels too. Shown failing undone.
  - **The rest of that QA report** (`docs/plans/qa-spec-viewer-analyses-2026-11-14.txt`, items 2–6), each
    test first, shown failing undone:
    - **2** check_analysis `availability` is `refused` when `problems` is not empty (it said "ready" beside
      "components must be from 1 to 3"); `blocked` stays the compute image's.
    - **3** "A band is selected" (and Use this band) only of spectra the band holds points of — the CO
      window was offered to Betelgeuse, and refused — and not for the band the line windows leave out.
    - **4** Line moments says before the run when the band's ends sit off zero (`notOnZero`, the recipe's
      rule in the kit's `offZero`); not twice for a normalized spectrum.
    - **5** Stack and Radial velocity refuse spectra on no one axis (`notOneAxis`: a velocity cut beside a
      spectrum) or sharing no stretch of it (`noSharedStretch`: a star in nm, a cube in GHz). "Leave it
      out" only while enough spectra remain — **an expectation changed, said:** the stack-of-two test held
      `["asTheyAre", "leaveOut"]`, whose call the tool refuses; now of three.
    - **6** A band given high to low is still taken low first — an existing test holds that a tool takes it —
      and check_analysis now says so (`note`).
    - The report's other notes hold as it says (smoothing never enters a run; the two-Gaussian fit's poorFit
      is the right outcome; the template's σ is the library's 250 km/s floor, said in its method).
  - **Gates, all green, no warning, after the QA fixes too:** kit 589 + MCPCore 74; app 2748 (1 skipped, as
    before); iOS builds.
    The tool needed its AIGuideCatalog category (a guardrail said so). Live on the next rebuild.
- **2026-11-14, decided by the person ("as scientists prefer"):** Baseline's channels are suggested, and taken
  by the tools, only on Baseline's own product. The widening √(1 + N/N_base) is the error of a baseline
  that was subtracted; on a spectrum none was taken off there is no such term. T5's narrowed rule stands.
- **2026-11-14, the QA report's cases again, live on the rebuild (7c1c9d86), project 16293-2422:** Line
  moments on Baseline's product, the channels not given: check_analysis' `call` carries
  `baselineChannels` 6137, and the tool took it — it answered run `20261115-003142-6c86` (the one QA made
  with 6137 by hand: σ(m0) 9.312e-05, "the channels' noise and the baseline's"), saying where the value came
  from. A band high to low: `note`. Four components: `refused`. Normalize on Betelgeuse with the CO band
  selected: no caution. Stack of the star and the cube: refused, no shared stretch. Radial velocity of the
  echelle and the velocity cut: refused, not one axis, and no "Leave it out". **Not seen:**
  `set_analysis_form` live, and T5 in the form — the assistant's client kept its tool list from before the
  rebuild; a new session has it. Line moments' off-zero caution live: no off-zero source at hand.
- **2026-11-15, seen on the rebuild:** `set_analysis_form` `analysis: spec_line_moments`, from the folded
  Baseline row, on Baseline's product `20261114-235906-32c0`: the list folded to Line moments, the form's
  Baseline's channels 6137 with "From Baseline, run 20261114-235906-32c0: type another to use it instead.",
  Channel rms empty (the product has its σ), the band −14.33–49.39 km/s; its `call` carries
  `baselineChannels` 6137. T5 and the form's tool: seen. Plan 66's "Left" for P2 is closed (T7, above).
  **Still not seen live:** T6 on a spectrum as observed, and Line moments' off-zero caution — no such
  source at hand; their tests hold them.
