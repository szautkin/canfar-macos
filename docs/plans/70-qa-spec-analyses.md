# QA handout 70 — Spec Viewer's CANFAR analyses, after plan 68

**Date:** 2026-11-17
**Build:** branch `1_4_3` at `9ff76ea2` or later, built and launched by the person. `describe_app` must say
`serverVersion: "1.4.2"` and a `buildCommit` of `9ff76ea2` or later: record it. If `describe_app` does not
list `set_analysis_form` in the `spectra` area, the client holds an older tool list: reconnect it.
**Audience:** a QA assistant connected over MCP, the person watching the screen. About two hours; each part
stands alone. It is the baseline the Remote Analysis split (plan 69) is checked against afterwards.
**Related:** [plan 68](./68-plan-66-review-fixes.md), the QA report it answers
([qa-spec-viewer-analyses-2026-11-14.txt](./qa-spec-viewer-analyses-2026-11-14.txt)), the manual's
chapter 17, [agent-ui-parity.md](../agent-ui-parity.md).

Record each case **PASS / FAIL / BLOCKED / SKIPPED**: for a FAIL, the tool's JSON and a `capture_view`; for
every run, its id and values; for a slow or failed reply, its `logToken`.

## Ground rules

1. Start your session (`start_session`) and follow the person's instructions.
2. Work in the storage project **16293-2422** (`open_project`, place `storage`). It holds, by title and
   file: the JCMT CO 2–1 cube `jcmth20260506_00030_01_reduced001_obs_000.fits` (GHz, K, barycentric);
   ESPaDOnS Betelgeuse `1573200i-2026-09-21T015137Z.fits` (nm, four choices: Normalized, UnNormalized, and
   both "no autowave correction"); a velocity cut `Betelgeuse_-150-150kms-…ecsv`; two Baseline products
   (runs `20261114-184828-0fe6`, `20261114-235906-32c0`). Source ids change at each launch: take them from
   `get_spec_view`.
3. Runs use the person's CANFAR allocation; it is allowed. Nothing is deleted — no run, no product, no
   file, no mark of the person's. A mark you add, you remove (`remove_annotation`, `viewer: "spec"`).
4. Put the view back as you found it at the end of each part (source, unit, band, pane).

## A — The analysis form, by a tool (`set_analysis_form`)

| Case | Check |
|---|---|
| A1 | Select the product of run `20261114-235906-32c0`, axis `km/s radio LSRK`, band [-14.33, 49.39]. `set_analysis_form(analysis: "spec_baseline")`: the pane shows Baseline's form, the list folded to it (`listOpen: false`). |
| A2 | `set_analysis_form(listOpen: true)`: the list of analyses is open on screen. `(listOpen: false)` folds it. |
| A3 | `set_analysis_form(analysis: "spec_line_moments")`: **Baseline's channels** reads 6137, `state: suggested`, `from: run 20261114-235906-32c0`; on screen, under the field, "From Baseline, run 20261114-235906-32c0: type another to use it instead."; **Channel rms** empty. `call` carries `baselineChannels: 6137`. |
| A4 | `set_analysis_form(values: {"baselineChannels": 5000})`: `state: set`, the field shows 5000, the suggestion's line is gone. `values: {"baselineChannels": null}`: back to the suggestion, 6137. |
| A5 | Select the JCMT cube (not a product): Line moments' **Baseline's channels** is empty — the baseline was not taken off this spectrum (decided 2026-11-14). |
| A6 | `set_analysis_form(analysis: "spec_baseline", values: {"exclude": "-12 – 20"})` on the cube, LSRK axis: the field shows "-12 – 20 km/s"; `call.arguments.exclude` is [[-12, 20]] in km/s. Change the axis to GHz (`set_spec_view spectralUnit: "GHz"`) and read the form again: the window now reads in GHz, about 230.531–230.555, low first. Back to LSRK: −12 – 20 again. |
| A7 | `set_analysis_form(analysis: "spec_stack_epochs", sources: [<Betelgeuse id>, <velocity cut id>])`: the two are ticked on screen, in the list's order. |
| A8 | `set_analysis_form(analysis: "spec_normalize_continuum", band: "selected")` with a band selected: **This band** is chosen on screen. On `spec_fit_line_profile`, `band: "whole"` is refused (a fit needs its band). |
| A9 | `set_analysis_form(fromRun: "20261114-235906-32c0")`: Baseline chosen, its window back in the unit shown, the source selected. A run id not in the project is refused. |
| A10 | `set_analysis_form(values: {"shape": "voigt"})` on Baseline is refused, naming Baseline's values (order, exclude). |
| A11 | No call to `set_analysis_form` started a run: `list_analysis_runs` has no new run after A1–A10. |

## B — Line moments and Baseline's channels (QA report item 1)

| Case | Check |
|---|---|
| B1 | On the product of `20261114-235906-32c0`, band [-14.33, 49.39] km/s LSRK: `check_analysis(analysis: "spec_line_moments")` answers `fromRuns` baselineChannels 6137 from that run, and its `call` carries 6137. |
| B2 | `spec_line_moments` with only the band, `rerun: true`: the answer and the proposal say "baselineChannels = 6137, from run 20261114-235906-32c0, as the form fills it". `get_analysis_run` on the new run: parameters `baselineChannels: 6137`; σ(m0) about 9.31e-05 K GHz; `sigmaCovers` "the channels' noise and the baseline's". |
| B3 | The same with `baselineChannels: null`: σ(m0) about 8.29e-05 K GHz, "the channels' noise alone". The ratio is √(1 + 1605/6137) = 1.123. |
| B4 | On the cube itself, the same band: no `fromRuns`, σ the channels' noise alone. |

## C — What is said before a run (QA report items 2–6)

| Case | Check |
|---|---|
| C1 | `check_analysis(analysis: "spec_fit_line_profile", band: [-14.33, 49.39], components: 4)` (a number, not "4"): `availability: refused`, `problems` says components must be from 1 to 3. Without `components`: `ready` (or `blocked`, the compute image, when not signed in) — never `refused`. |
| C2 | With the CO band still selected on the cube's axis, `check_analysis(analysis: "spec_normalize_continuum", source: <Betelgeuse>)`: no `bandLeftSelected` caution and no "Use this band" — the CO window holds none of the star. |
| C3 | On the cube, axis LSRK, the band [-14.33, 49.39] selected and `check_analysis(analysis: "spec_baseline", exclude: [[-14.33, 49.39]])`: no `bandLeftSelected`. With a narrower `exclude`, [[0, 20]]: the caution is said. |
| C4 | Betelgeuse, choice **UnNormalized** (`set_spec_view choice: "hdu0/1"`), axis nm, band [656.0, 656.7] (Hα): `check_analysis(analysis: "spec_line_moments")` says `notOnZero` — the band's ends at about the continuum, not zero — before any run. Choice **Normalized**: `normalizedFlux` only, not both. On the Baseline product's CO band: neither. |
| C5 | `check_analysis(analysis: "spec_stack_epochs", sources: [<Betelgeuse>, <JCMT cube>])`: `availability: refused`, the problem "These spectra share no stretch of the axis: … covers 369.936–1048.1 nm, and … covers 230.425–230.661 GHz." |
| C6 | `check_analysis(analysis: "spec_radial_velocity", sources: [<Betelgeuse>, <velocity cut>])`: refused, "… is on a velocity axis and … is not". Its `notInFrame` caution offers "Use them as they are" and **no** "Leave it out" (one would remain, and it takes two). |
| C7 | `check_analysis(analysis: "spec_line_moments", band: [49.39, -14.33])`: the band taken low first, and `note` says it was given high to low. |
| C8 | On screen, the Inspector's cautions above Run for C2–C6 match `check_analysis`'s, in the same order. |

## D — Plan 68's fixes, end to end

| Case | Check |
|---|---|
| D1 (T1) | Betelgeuse Normalized, axis Å, **The whole spectrum**, `spec_baseline(order: 1, exclude: [[6555, 6570]])`: channels fitted = the spectrum's points less those in 655.5–657.0 nm (`get_spectrum` with that range in file units, `maxPoints` 5000, counts them: 777 at 213 421 points). The run's `parametersUnit` is Angstrom; the result's **Set** row reads "Leave out 6555 – 6570 Å". |
| D2 (T1) | The same with `exclude: [[6555, 6570], [3000, 3100]]` (below the spectrum's 369.9 nm): a warning `emptyWindow` names 3000–3100. With `exclude: [[3000, 3100]]` alone: refused, input `exclude`. |
| D3 (T1) | Show Code on the run of D1 (`get_analysis_code` with its `run`): the script converts the windows from Angstrom with astropy (`u.Quantity(…, "Angstrom").to_value(spectrum.x_unit, …)`). |
| D4 (T7) | Cube on LSRK, Baseline with `exclude: [[-14.3268, 49.393]]` (km/s): the run's record holds 230.508–230.557 GHz with `parametersUnit` GHz, 6137 channels fitted, rms 0.0716 K. Its `call` gives the window back in km/s. |
| D5 (T7) | A band mark on the cube (`annotate_spectrum kind: band`), then Baseline's form: **Leave out** suggests the mark's window in the unit shown, "From the band marks on the spectrum". Remove the mark. |
| D6 (T4) | Cube, Baseline order 3, no windows: warning `curvedWithoutWindows`. Any polynomial reads " − " before a negative coefficient, never "+ -" (D4's order-1 run reads "−0.0024024 + 0.0110688 (x − 230.542896), x in GHz"). |
| D7 (T6) | The product of a Baseline run on Betelgeuse (open it: `open_spectrum run: <id>, addToProject: true`, say so to the person): `get_spec_view` reads it with the source's object and frame; `read_vospace_file` of its ECSV header shows `mjd`, `exposure`, `latitude`, `longitude`. |
| D8 (T6) | **A spectrum as observed with its site**, from CADC (an ESPaDOnS or other product whose `get_spec_view` shows no `alreadyCorrected` and whose frame fact is not "observed (taken)" by default): its Baseline product offers the barycentric velocity axes its source does. If none is found in 20 minutes, BLOCKED, with what was searched. Do not say a frame the file does not have to make this case. |
| D9 (T8) | On a French Mac (the person's choice), a Baseline warning and Line moments' `notOnZero` read in French. |

## E — Unchanged, still working (a short regression)

| Case | Check |
|---|---|
| E1 | `spec_fit_line_profile` on the cube's CO band, 2 components, continuum none: a run with `poorFit` and its four remedies; none run. |
| E2 | `spec_normalize_continuum` on Betelgeuse UnNormalized, band 640–670 nm: a product; selecting the run draws the continuum. |
| E3 | `spec_template_redshift` on Betelgeuse, stars, zmax 0.05, band 500–900 nm: z consistent with 0 within its σ. |
| E4 | Export All Runs (`export_analysis_table`, Baseline, csv, to the project): a row per run, `parameters_unit` after the parameters. |
| E5 | Smoothing the plot (`set_spec_view smooth: "hanning"`) and running Line moments again answers the earlier run ("the same data and parameters"): smoothing never enters a run. |

## Report

A table of every case with its result, the run ids made, and the build's `buildCommit`. The runs made stay in
the project; list them so the person can delete them if they choose.

## Report (2026-11-17) and what it changed

The pass is [qa-spec-analyses-2026-11-17.txt](./qa-spec-analyses-2026-11-17.txt): build `9ff76ea2`, project
16293-2422. **A, B, C and E pass; D1 and D3–D7 pass.** It is plan 69's baseline.

- **D2 — a recipe's refusal answered the assistant as a crash (fixed).**
  - The recipe refused the window rightly, but the run's applier turned every `AnalysisFailure` into a
    `backendError`, so the assistant read a crashed job and the activity bar said "1 failed".
  - Now a refused input, whether checked before sending or by the recipe, is
    `ProposalApplyError.refused(argument:why:)`.
  - The router answers it as `invalidArgument`, "exclude: … Nothing waits in Pending (proposal …)",
    as A10's refusal is, and withdraws the proposal.
  - A job still applying when its call answered reads `refused` in `get_job_status`.
  - The run's task ends `refused`, with the sentence, and is no failure on the bar.
  - The same holds for every recipe `InvalidInput`.
  - Tests:
    - `AIToolRouterTests.testAnAutoApplyRefusalAnswersInvalidArgumentNamingTheArgument`;
    - `BackgroundApplyTests.testALongApplyThatIsRefusedIsReportedRefusedNotFailed`;
    - `AnalysisInspectorTests.testARecipesRefusalEndsItsTaskRefusedAndAnswersTheInput`;
    - each shown failing before the fix.
- **Export All Runs says "finished"** in its tool description, its proposal's summary, its help and the
  manual (en, fr). A failed run has no values to write.
- **C5's range reads 369.936–1048.1 nm** above; the handout had rounded it.
- **Left as they are, as the report says:** D2's warning in the spectrum's unit (T1); a km/s window's
  float noise in the call; the display is the contract.
- **Still to run (handout 71):**
  - D8: a spectrum as observed, with its site, from CADC.
  - D9: the warnings on a French Mac.
- **For the person:** the SPIRou product does not carry the source's "why" for its frame ("BERV 7.690 km/s
  not applied"). That why is the reader's reason about the source file. The product is a new file whose
  frame the reader reads afresh, so carrying it over would be new behaviour, not a fix.

