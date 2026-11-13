# Plan 59: Spec Viewer — results the person can trust, and a flow they can steer

**Status: built 2026-11-11 on `1_4_3`, not committed. Tiers 0–3 done, each with its tests; tier 4 not
started (as time allows, A5). Left: the live pass on a build with these changes, and the check with the
person ("Done means"). Planned the same day: one plan, merged from the code and science review of `1_4_3`
and the review against Don Norman's design principles, with a live pass through Verbinal's tools on the
rebuilt app. The person accepted every recommendation, and added three rules (below).**

Written for an agent who starts cold. It says what to change, why, where, and how to prove it. No code.

## The person's three rules for this plan

1. **The person steers.** A warning that only informs is not enough. Wherever an analysis must take
   something for granted or finds something doubtful, the person can change it: before the run, in its
   form, and after it, from the result. Nothing is decided for them without a way to decide otherwise.
2. **Say it before the run.** What can be known from the spectra as they are open (unlike media or
   frames, no error column, a band left selected, a unit taken for granted) is said in the form before
   Run, with the choice beside it. The recipe's own warnings are for what only the run can find.
3. **The person and an assistant have the same reach.** Every choice, caution and remedy this plan adds
   is in the screen and in the tools, from one definition. Nothing is for one of them only.

## How the three rules are met: four mechanisms

Everything below is built from these. Build them first (tier 0).

**M1. Choices are descriptor parameters.** A choice the person can make about a run is a parameter of the
analysis' descriptor. The form's field, the tool's schema property, the check before the run, the run's
record and its "as Python" all come from the descriptor already, so rule 3 holds by construction. No
choice is added as a view-only control or a tool-only argument.

**M2. Cautions before the run.** New in the kit: a caution is a value with a code, the facts it names
(as `args`), and its remedies. A function gives the cautions for a request, from the descriptor and the
sources as read (their media, frames, error columns, units, assumptions, the band). The Inspector shows
them above Run. A new read tool, `check_analysis`, answers the same list for the same arguments an
analysis tool takes. Each analysis tool's refusal or answer carries them too.

**M3. Remedies.** A remedy is a typed change: set a parameter to a value, set or clear the band, change a
source's fact (M4), or "run again with this". A caution before the run and a warning after it each carry
their remedies. The Inspector draws a remedy as a button that applies it ("Use the whole spectrum",
"Widen to 400 km/s and run again"). A tool's answer gives each remedy as the exact arguments to call
with. The recipes send remedies with their warnings in the envelope (`remedies`, beside `args`), and the
kit's envelope contract checks that a remedy names a parameter the descriptor has.

**M4. What a file does not say, the person can say.** Today the Source pane shows "Taken, as the file
does not say" and nothing can be changed. The person can set, per source: air or vacuum; the spectral
unit when it was guessed; whether its axis is already in a frame; and, for a photometry table, the
magnitude system. Set once, it is kept with the project, shown as the person's ("you said: vacuum"),
sent with every run, and joined to the run's cache key. New tool `set_spectrum_facts`, and `open_spectrum`
takes the same facts. A fact read from the file itself can be overridden too, and is then shown as
overridden.

**Parity guardrail.** `docs/agent-ui-parity.md` gains a row for every control and tool of this plan, and
`AgentToolCatalogParityTests` (or a test beside it) fails when: a descriptor parameter has no form field
or no schema property; a caution code has no said form (English and French) or is not answered by
`check_analysis`; a remedy kind has no button or no tool form; a source fact has no control or is not
taken by `set_spectrum_facts`.

## What was found

Live pass: session `CF17F8FC`, 2026-11-11, image `private-test/verbinal-execution:0.0.2`, package 1.4.0,
astropy 8.0.1, project `Betelgeuse_3`, window 1162 × 878 pt.

### Science and code (S, Q)

| # | Finding | Evidence | State | Outcome |
|---|---|---|---|---|
| S1 | Fit line profile gives σ with no caution when χ²ᵣ is far above 1 | Run `20261111-175035-ae24`, Betelgeuse Hα, one Gaussian: centre 656.325 ± 2.0e-05 nm (9 m/s), χ²ᵣ 666.7, no warning | confirmed live | **fixed** (1.2): σ from automatic / errors / scaled; χ²ᵣ judged by its degrees of freedom; warnings with remedies. Tests: a blend fitted with one, errors tenfold, coverage of the widened σ, a good fit unchanged |
| S2 | Stack epochs ignores air/vacuum and velocity frames | `spec_stack_epochs.py:92-120`, `SpectrumAnalyses.swift:96` | by reading | **fixed** (1.3): one medium, frames corrected by the person's choice; cautions before the run. Tests: air and vacuum stack to one line; epochs half a year apart; one that cannot be corrected; one already in a frame |
| S3 | Fit line profile fails on a flux unit astropy cannot parse | SDSS `spec-0520-52288-0266`: "ValueError: The unit '1E-17 erg/cm^2/s/Ang' is unrecognized…"; Normalize continuum ran on it | confirmed live | **fixed** (1.1): one machine unit text from the unit's meaning; an unknown unit is a label, never a traceback. Tests: the spellings fixture both suites read; Fit line profile on SDSS's unit |
| S4 | Radial velocity's σ from the errors is miscalibrated | Plain-Python replay: claimed/actual 0.69–0.75 at high S/N or narrow lines, 0.97 in the unit test's regime, 1.25–1.9 at S/N 10 | by replay | **fixed** (1.4), three faults, each found against the truth on the compute image: draws bin by bin on the oversampled grid (0.7 at high S/N); each draw held to the data's five bins (at S/N 10 draws fell outside: 3.0 even drawn on the truth); draws on the noisy data, the noise counted twice (1.41–1.52 at S/N 20–50). Now drawn on each spectrum smoothed by ¼ of its lines' σ, each draw finding its own peak: 1.02–1.07 in the four regimes. Left: lines about 3 pixels wide at S/N 20 run 1.33, wide not narrow, pinned by a test |
| S5 | Photometry takes an unlabelled `mag` column as AB | `PhotometryTable.swift:71, 122-125` | by reading | **fixed** (1.5): unlabelled magnitudes refused with "These Magnitudes Are AB"; Vega refused. Kit tests |
| S6 | Radial velocity with correction "none" mixes corrected and as-observed spectra silently | `spec_radial_velocity.py:224-226, 336-340` | by reading | **fixed** (1.4): the mixed-corrections caution, "Correct the others" and "Say this one is corrected" |
| S7 | σ = 0 when the correlation peak is not bracketed | `logspectrum.py:144-146`, `spec_radial_velocity.py:327-328` | not reproduced live: test first | **fixed**: the test failed before (σ 0); now no σ, said |
| S8 | Smaller: clipped S/N ~7% high; "smoothing spline" names a fixed-knot spline; `WAVE-xxx` codes other than `WAVE-LOG` read as linear; binned σ is mean(σ)/√n; nm guessed for far-ultraviolet Å | by reading | by reading | **fixed** (1.6): S/N from the MAD, widened for the clipped tails (the MAD alone still ran 4 % high at 2 and 3: the test failed again on the compute image); the method's true name; `-LOG` for any type; bin σ √Σσ²/n; no nm guess for far-UV telescopes |
| Q1 | "What a wrong known answer blocks" is written twice, differently | `runner.py:139-145` against `ComputeEnvReport.swift:76-82, 130-133` | by reading (image has specutils 2.4.0) | **fixed** (1.7): each wrong answer says what it blames, one fixture both suites judge. Found while writing the manual: the app read it but never blocked the analysis, so a recipe whose own answer was wrong showed ready; now blocked (`knownAnswerWrong`) in the form, chip, Settings, Get Ready and `get_compute_env`, by one rule |
| Q2 | The person's Run goes through the assistant tools' vocabulary | `AnalysisInspector.swift:418-439`, `AnalysisInspectorModel.swift:196-200` | by reading | **fixed** (0.1): `AnalysisSetup`, the typed core under Run and the tools |
| Q3 | Three resolvers of "a source by key" | `spec_normalize_continuum` refused `source: "2"`, an index other tools take | confirmed live | **fixed** (0.2): one resolver (`SourceKey`), every tool |
| Q4 | Air to vacuum is two formulas in two engines | `Doppler.swift:89-95`, `logspectrum.py:69-73` | by reading | **fixed** (1.7): one inverse with the 2000 Å floor and its known answer. Found on the compute image: after the move, Radial velocity put an air spectrum in vacuum twice (83 km/s); its old test caught it; once now |
| Q5 | Three parallel arrays for the open items | `SpecViewerModel.swift:22-32` | by reading | **left**: tier 4 (4.2), not started |
| Q6 | Display labels are the stored key and the wire format | `SpecViewerModel+Projects.swift:31-33`; root of S3 | by reading | **fixed** (1.1): stable keys, labels still read |
| Q7 | The cache key does not cover the Swift reader | `AnalysisRunner.swift:188-205` | by reading | **fixed** (1.7): the reader version and the source facts in the cache key |
| Q8 | `set_spec_view` is not atomic | a valid `panel` with a bad `fluxUnit` failed, and the panel had changed | confirmed live | **fixed** (3.6): checked, then applied, all or nothing |
| Q9 | Project saves are not serialized | `SpecProjectStore.swift:319-350` | by reading: test first | **left**: tier 4 (4.1), not started |
| Q10 | Smaller: `inputs.spectrum` skips `_inside`; `_fetch` offers the proxy certificate to any host; unused `seed`; defaults in three places; two ECSV writers | by reading | by reading | **left**: tier 4 (4.3), not started |

### The person's experience (U)

| # | Principle | Finding | Evidence | Outcome |
|---|---|---|---|---|
| U1 | Feedback | A result's warnings come after its values, buttons and chart | screen | **fixed** (2.1) |
| U2 | Feedback | Values at six figures whatever their σ ("3.77166 ± 0.120801 km / s"); only a redshift is rounded | screen; `AnalysisInspectorParts.swift` (`said(_:as:)`) | **fixed** (2.3); live, a σ said alone still read "2.41264e-05": now two figures, never e-notation |
| U3 | Mapping | A result names sources by number, and does not say its sources, band or parameters; the form above can show another band | screen | **fixed** (2.2) |
| U4 | Mapping | A fit is drawn in the side pane, not on the spectrum; the plot does not show a result's band | screen; no overlay in `SpectrumPlotView.swift` | **fixed** (2.7) |
| U5 | Slips | A band left selected silently narrows the next optional-band analysis | screen; `AnalysisInspector.swift:291-306` | **fixed** (2.8) |
| U6 | Discoverability | The Analyses pane is one scroll of about 2000 pt in about 700 pt; Run is below the fold | `list_ui_targets`: `spec.analyses.run` at y 1004 | **fixed** (3.1); layout tests at 900, 1162, 1400 pt; on screen left |
| U7 | Feedback | A run says one line for up to 2 min; a failed run is in no list | `AnalysisInspector.swift:205-217` | **fixed** (2.5, 2.6) |
| U8 | Signifiers | Mark Band and Clear Band look like labels; order colours have no key; the flux-unit menu and z are disabled without a reason | screen; `SpecPlotToolbar.swift:78-85, 177, 237` | **fixed** (3.2) |
| U9 | Recognition | The runs list shows a name and a time only; the run on show is not highlighted | screen; `AnalysisRunsSection.swift` | **fixed** (2.9) |
| U10 | Feedback | The automatic flux range ran −3…4 for a normalized spectrum | screen; `SpecPlotFrame.swift:63` | **fixed** (3.3), twice: the first rule passed its model and failed live (−0.6…1.7); now by each order's S/N from its σ, floor 10, held by a test on the real orders |
| U11 | Control | An assistant's run changes the analysis the person chose; the banner names tools | screen; `run(forAssistant:)` | **fixed** (3.7) |
| U12 | Targets | "?" is 11 × 11 pt, the marks' ‹ › 6 × 10 pt | `list_ui_targets` | **fixed** (3.4); AX test |
| U13 | Grouping | The plot's controls are in three rows not grouped by purpose | screen | **fixed** (3.5) |
| U14 | Model | Two epochs cannot be seen together on the plot | screen: its own plan later | **left**: its own plan (A5) |
| U15 | Words | "Reach", "stretches" are the app's words | screen | **fixed** (3.7, A11) |
| U16 | Control | What the reader took for granted cannot be changed by the person | screen: "Taken, as the file does not say" is read-only | **fixed** (0.4) |

**Not exercised in the review:** pointer gestures, the Get Ready, Export and Code sheets, French,
VoiceOver, signed out, a narrow window. The verification of each tier covers them.

## Decisions, as accepted

| # | Decided |
|---|---|
| A1 | Fit line profile, χ²ᵣ well above 1: σ becomes the errors' σ × √χ²ᵣ and says so; the errors' own σ stays as a separate output. **By rule 1 it is a parameter**, "σ from": automatic (the default, as just said), the errors alone, or scaled always. Below 1 it warns |
| A2 | Stack epochs: media made one; a spectrum not yet in a frame gets its barycentric shift; one that cannot is stacked as it is and named. **By rule 1 these are parameters** ("Frames": correct what can be, or stack as they are), and a source's medium or frame can be said by the person (M4) |
| A3 | A magnitude column that does not say its system is refused, as accepted. **By rule 1 the refusal carries its remedy**: the person, or an assistant with the person's word, says "these are AB" (M4), and the table opens with that shown as said by them. Vega stays refused: its zero points are per band |
| A4 | specutils and photutils stay in `requirements.json`; a wrong known answer blames only what Q1's one rule says |
| A5 | Tiers 0 to 3 are required for 1.4.3. Tier 4 as time allows. Two epochs on one plot (U14) is a later plan |
| A6 | Recipes changed here go to 1.1.0, the package to 1.5.0; older runs stay readable and are not reused |
| A7 | Every value is shown rounded to its σ at two figures; Copy Values, exports and tools keep full precision |
| A8 | The shown result's model and band are drawn on the spectrum |
| A9 | Optional-band analyses default to the whole spectrum; "This band" is a choice in the form's band row |
| A10 | An assistant's run does not change the analysis the person chose, nor their form |
| A11 | The plain wording stays; "Reach" and "stretches" get their field's word once, in their help |

## Rules for whoever builds this

- Branch `1_4_3`. Commit only when the person says "commit".
- **Each fix starts with a test that fails for the reason its finding gives.** If it cannot be made to
  fail (S7, Q1 and Q9 are the candidates), stop, say so here, and do not change the code.
- A failing test means the code is wrong: no assertion is weakened. No warning and no failing test is left.
- Python recipes never run on the Mac. Standard-library tests run locally
  (`cd Verbinal/SpecViewer/Analyses && python3 -I -B -m unittest discover -s tests -t tests`); those that
  need numpy, scipy or astropy run on the compute image through `run_code`, as bundles in
  `.verbinal/dev-checks`. Every outside call goes through Verbinal's tools.
- A recipe whose computation changes: its `VERSION`, its descriptor's `version` and the package's
  `__version__` move together (A6).
- Every text the person reads has its French, added to `Localizable.xcstrings` by hand; Xcode's own
  rewrite of that file is discarded after a JSON check. The manual's generated table is refreshed (en, fr).
- XcodeGen for new files. Kit changes stay free of AppKit; iOS still builds. CI is Xcode 16.4; build
  Debug and the universal Release.
- New features are their own modules (service, model, view). Own UI: nothing is taken from other portals.
- Every UI change is looked at on screen (`capture_view`, `list_ui_targets`) before it is called done.
- A source fact the person sets is never moved or migrated without their action.

## Tier 0: the four mechanisms

- **0.1 The typed core under Run and the tools (Q2).** Split `prepareAnalysis`
  (`AppState+AnalysisTools.swift:120-153`) into a typed core (sources already resolved, band, parameters;
  throws `AnalysisFailure`) and a thin tool adapter. The Inspector calls the core. Remove the code that
  recovers a sentence by splitting an error's description. What the person reads names no tool.
- **0.2 One resolver of a source by key (Q3).** One function: exact id, id start of four or more
  characters, identity, title and file name without regard to case, a spectrum's index; an ambiguous key
  is refused naming the matches. Every tool uses it.
- **0.3 Cautions and remedies in the kit (M2, M3).** The types, the function from a request and its
  sources to its cautions, the envelope's `remedies`, and the contract check. `check_analysis`. The
  Inspector's caution block above Run and the remedy buttons.
- **0.4 Source facts (M4, U16).** The model of a source's facts (read, taken, or said by the person), its
  place in the project file (older projects read), the Source pane's controls, `set_spectrum_facts`,
  `open_spectrum`'s matching arguments, the facts in a run's input table and in the cache key.
- **0.5 The parity guardrail**, as above.

**Tests.** Inspector tests: each refusal reads as a sentence with no tool's name. One table of keys run
against every tool. Kit tests: cautions for each case below; a remedy that names no parameter fails the
contract; a project saved before 0.4 opens; a fact said changes the cache key. The guardrail test.

**Live.** `check_analysis` and the form show the same cautions for the same state, in the same order.
`spec_normalize_continuum` with `source: "0"`, a title, and a file name in another case each resolve.
Set a source to vacuum in the Source pane: `get_spec_view` says it is the person's; set it back by
`set_spectrum_facts`: the pane follows.

## Tier 1: what an analysis says is true, and the person can change it

Each item gives: the fix, the **choice** (M1), what is **said before** the run (M2), and the **remedies**
(M3). The form and the tools get all three from the same definitions.

### 1.1 One unit text between the engines (S3, Q6)

**Where.** `FluxUnit.swift:111`, `SpectralUnit.swift`, `SpectrumTable.swift:22-23, 90-115`,
`PhotometryTable.swift` (`ecsv`), `CanfarEngine.swift:207-217`, `spec_fit_line_profile.py:308-320`,
`spec_stack_epochs.py:107-115`, `SpecViewerModel+Projects.swift:31-33, 113-114`.

**Fix.** Each unit type gives one machine text from what the unit means (kind and scale), not from its
label; a relative flux is no unit; a unit of kind "other" is no unit, with the file's text in the meta.
Both ECSV writers and the run request use it and quote it alike. The recipes treat a unit they cannot do
arithmetic with as a label, never a traceback. The project keeps units by stable key and still reads
labels. One micro character in both types' labels.

**Said before.** "Its flux unit, <as written>, is not one Verbinal knows: results are in the file's own
unit" when the unit is of kind "other". **Remedy:** none needed; the person can say the unit (M4) if it
was guessed.

**Tests.** Kit: a table of file spellings (SDSS's BUNIT, HST's, ESO's dotted form, `MJy/sr`, `Counts/s`,
relative) and the machine text of each, read back equal; an old project opens. Compute image: every
machine text the kit can emit parses in astropy to the right unit, from one fixture both suites read; Fit
line profile on an unparseable unit answers values.

**Live.** Fit line profile on `spec-0520-52288-0266.fits`, 6500–6700 Å: values, `flux_1` in erg s⁻¹ cm⁻².

### 1.2 Fit line profile: a σ that says how far to trust it (S1, A1)

**Where.** `spec_fit_line_profile.py:150-177`, its descriptor, `AnalysisWarnings.swift`.

**Fix.** After the fit, χ²ᵣ is judged against its degrees of freedom. Outputs gain the errors' own σ per
component.

**Choice.** Parameter "σ from": automatic, the errors alone, scaled by the fit's misfit.

**Said after, with remedies.** Well above 1: "The model does not describe this line within its errors
(χ²ᵣ <n>): σ is widened by <factor>." Remedies: "Fit 2 components and run again" (when components < 3),
"Fit a Voigt profile and run again" (when Gaussian), "Narrow the band", "Use the errors' σ as it is".
Well below 1: "The errors look too large for this line." Remedy: "Use σ from the scatter".

**Tests (compute image).** A two-line blend fitted with one: the warning, its remedies, and over repeated
noise the truth within the reported σ about as often as it should be. A good fit: no warning, σ as today.
Errors tenfold: the other warning. Each value of "σ from" gives what it says.

**Live.** Betelgeuse Hα, 655.85–656.75 nm, one Gaussian (today χ²ᵣ 666.7, centre ± 2.0e-05 nm): the
warning with its buttons; pressing "Fit 2 components and run again" runs it; an assistant's answer lists
the same remedies with their arguments.

### 1.3 Stack epochs: one medium, one frame, by the person's say (S2, A2)

**Where.** `spec_stack_epochs.py:92-120`, `spec_radial_velocity.py:144-165, 332-379`,
`SpectrumAnalyses.swift:96`, `AnalysisPython.swift`.

**Fix.** The medium step and the correction lookup move where both recipes use them; Radial velocity's
numbers do not change. Stack epochs asks for observations.

**Choice.** Parameter "Frames": correct what can be corrected (default), or stack as they are.

**Said before.** "These spectra are in air and in vacuum: they are put in vacuum." "<name> does not say
air or vacuum" with the remedy "Say which" (M4). "<name> is not in a frame and cannot be corrected: its
time, position or observatory is not known" with the remedies "Stack them as they are" and "Leave it out".
"These epochs are corrected to different frames."

**Tests (compute image).** One line in air and in vacuum stacks to one line of its own width. Two epochs
50 km/s apart in correction stack to one line; one that cannot be corrected is named. Radial velocity's
test file passes unchanged. Kit: the cautions for each case.

**Live.** The two Betelgeuse epochs stack with no caution. Export one as ECSV and reopen it: the caution
shows before Run with "Say which"; say "air"; the caution goes; the stack matches the first.

### 1.4 Radial velocity: σ, frames and the edge (S4, S6, S7)

**Where.** `spec_radial_velocity.py:211-268, 304-329`, `logspectrum.py:76-109, 137-146`,
`tests/test_radial_velocity.py:82-94`.

**Fix.** S4: the noise is drawn on each spectrum's own pixels and each draw goes through the same
preparation as the data. S7: test first; if σ can come out 0, give no σ.

**Choice.** Parameter "σ from": automatic (the larger, as now), the errors, the scatter between segments.

**Said before.** S6: "Some of these are already corrected and others are as observed" with the remedies
"Correct the others" (sets the correction to automatic) and "Say this one is corrected" (M4).

**Said after, with remedies.** `peakAtEdge`: "Widen to <2 × reach> km/s and run again". `weakPeak`:
"Use a longer band", "Check these are the same star".

**Tests (compute image).** Calibration over four regimes (S/N 500, 50, 10; lines broad and about 3 pixels
wide) to ±20%, seeded, with the band allowed at S/N 10 stated. The mixed-frames caution. Each "σ from".

**Live.** Reach 1 km/s on 600–620 nm: the edge warning has its button, and pressing it runs with the
wider reach.

### 1.5 Photometry magnitudes (S5, A3)

**Where.** `PhotometryTable.swift:71-74, 105-125`, the manual's chapter 17.

**Fix.** A magnitude column is read by its name or its ECSV unit. Unlabelled, the table is not opened,
and the document's message carries the remedy "These magnitudes are AB": the person presses it, or an
assistant passes the fact to `open_spectrum`, and the table opens with "AB — you said" in its facts.

**Tests (kit).** `mag` alone refused with its remedy; with the fact, opened and said; `abmag` and unit
`mag(AB)` open; `vegamag` refused without that remedy.

### 1.6 Smaller science (S8)

- Normalize continuum: S/N from a robust scatter of the continuum points; the method's true name with
  its French. Test on pure noise at several clip limits.
- `WCSImageSpectrumReader`: `-LOG` for any spectral type; an algorithm code it does not know is refused
  with a reason. Reader conformance tests.
- `Spectrum1D.binned`: a bin's σ is √Σσ² / n. Test with unequal σ.
- `SpectralUnitGuess`: no nm guess for a far-ultraviolet telescope; and by M4 any guess can be corrected.

### 1.7 One rule in one place (Q1, Q4, Q7)

- **Q1.** Each known-answer result says what it blames; Swift reads that. A package's case blames that
  package; a recipe's case blames the recipe, which then says its known answer was wrong. Failing tests
  first, on both sides, then one fixture both suites judge alike.
- **Q4.** The recipe uses the kit's inverse with its 2000 Å floor; a known-answer case holds the numbers
  the kit's test holds.
- **Q7.** The engine's code identity includes a reader version; with 0.4 the source facts are in the key.

## Tier 2: a result the person can read, question and act on

- **2.1 Warnings first, with their remedies (U1).** Under the result's header, above the values, as one
  block; each warning with its buttons. A result with none looks as now.
- **2.2 What the result is of (U3).** Its sources by title and second line, its band or "the whole
  spectrum", the parameters that differ from their defaults, and the source facts the person said.
  Per-source rows and warnings name the source ("Betelgeuse · 2012-09-26"), from the warning's `args`.
- **2.3 Digits (U2, A7).** One formatter for a measured value in the result view; units as the app
  writes them. Tools and tables keep full precision, and a tool's sentence gains the rounded form too.
- **2.4 "Change and run again."** A result has one button that loads its sources, band and parameters
  back into the form, to amend and run. The same for a run in the list. A tool's answer already holds the
  arguments; `get_analysis_run` says them in the form an analysis tool takes.
- **2.5 A run under way says where it is (U7).** The engine reports its step (deploying, checking the
  image, sending, starting the session, running, reading) and the time passed, in the form, the activity
  bar and `list_activity`.
- **2.6 A failure is kept in sight (U7).** The last failure stays under Run with its Details and its
  remedies until the next run. Failed runs join the runs list, marked, with their request, so they can be
  changed and run again; `list_analysis_runs` lists them the same.
- **2.7 The model on the spectrum (U4, A8).** While a result is on show and its source selected: the
  model over the data and the result's band tinted, with a key entry; `get_spec_image` draws the same.
- **2.8 The band row decides (U5, A9).** "The whole spectrum" or "This band", defaulting to the whole for
  an optional band. A band left selected is said before the run (M2) for an analysis that would take it.
- **2.9 Runs that can be told apart (U9).** Each row adds its source and one telling value; the one on
  show is highlighted; rows look like rows. `list_analysis_runs` gives the same summary.

**Tests.** The formatter (σ 0.1208 gives "3.77 ± 0.12"; no σ; σ 0; extremes). Order of the result's
blocks. Labels by source. Steps reported once and in order with a fixture engine. An optional-band
analysis with a band selected sends none by default. A run kept before 2.9 reads. The overlay's points
land on the data in another display unit. A failed run is listed and can be loaded into the form.

**Live.** Radial velocity, reach 1 km/s: warnings above the values with a working button; rows say the
epoch; digits follow σ; the header says the band. Fit Hα: the model is on the spectrum; "Change and run
again" fills the form. The SDSS failure of the review, before 1.1 lands, is in the list with its reason.

## Tier 3: finding things

- **3.1 The pane in three parts (U6).** A chosen analysis folds the list to one row that opens it again.
  Run and the progress line stay at the foot of the form. Result and Runs are their own parts. Run is in
  sight at 878 pt of window height with no scroll. `set_spec_view` takes the part to show.
- **3.2 Signifiers (U8).** Mark Band and Clear Band as bordered buttons. A key for the order colours.
  Help on the disabled flux-unit menu and z that says why and what to do.
- **3.3 Flux range at full view (U10).** The range comes from where the spectrum has signal, so one noisy
  order does not set it; a test holds the Betelgeuse case to about 0–1.3; Auto Flux stays.
- **3.4 Targets (U12).** No control under 20 × 20 pt of hit area.
- **3.5 The toolbar (U13).** Two rows grouped by purpose; checked at 900, 1162 and 1400 pt.
- **3.6 `set_spec_view` applies all or nothing (Q8).** Check every argument, then apply; one step per
  argument group.
- **3.7 Whose screen it is (U11, A10; U15, A11).** An assistant's run leaves the person's chosen analysis
  and form alone; its banner speaks the person's words. The two help lines.

**Tests.** Real-window layout tests at three widths. The range rule in the kit. An AX test of target
sizes. `set_spec_view` with one good and one bad argument leaves the view as it was.

**Live.** `list_ui_targets`: `spec.analyses.run` is in sight with a parameter-heavy analysis; no target
under the size. `capture_view` at each width, English and French.

## Tier 4: structure (as time allows)

- **4.1 Project saves in order (Q9).** A test with a slow place that loses a run's row; then saves run
  one after another from the latest state.
- **4.2 One list of open items (Q5).** `[SpecItem]`, the three views derived. No behaviour change.
- **4.3 Smaller (Q10).** `inputs.spectrum` uses `_inside`; `_fetch` takes http(s) only and offers the
  proxy certificate only to CADC's hosts; recipes' `run()` stop defaulting what the call always carries;
  the two file readers in `SpecViewerModel` share their reading; `seed` kept or dropped, said once.

## Order

Tier 0, in its own order (0.1 and 0.2, then 0.3, 0.4, 0.5). Then tier 1's recipes (1.1 first: it unblocks
SDSS; 1.3 before 1.4: 1.4 reads what 1.3 moves) together with 2.1, where their warnings and remedies
show. 1.7 goes into the same package version. The rest of tier 2, then tier 3. Tier 4 last.

## What a new analysis must have, from now on

So the three rules hold for the recipes still planned (photometry, SEDs): every choice is a descriptor
parameter; every doubt that can be known from the sources is a caution with a remedy; every warning the
recipe sends has `args` and, where one exists, a remedy; its known answer blames only itself. The
guardrail test fails otherwise.

## Done means

- Every test named above passes, with the rest: kit, app, standard-library Python locally, the whole
  Python suite on the compute image through `run_code`, counts recorded here. No warnings; Debug, the
  universal Release and iOS build.
- Each live case is run through Verbinal's tools on a rebuilt app and on screen by hand, in English and
  French, at 900, 1162 and 1400 pt; VoiceOver reads a result in the order shown. Run ids recorded here.
- **The mapping holds:** for every caution, remedy, choice and source fact of this plan, the same state
  gives the same list in the form and from the tools, and each remedy applied from either gives the same
  run. The parity document lists them; the guardrail test passes.
- A check with the person, done without help: (1) fit Hα, say its centre and how sure it is, then change
  the fit from its warning; (2) say which epoch a velocity is of; (3) run Radial velocity on the whole
  spectrum after a band was used; (4) stack two spectra of which one does not say air or vacuum; (5) find
  an earlier fit among the runs, change it and run it again; (6) say why a run failed and what to do.
  What they stumble on is recorded here.
- The manual's chapter 17 (en, fr) and its pictures match the screen; the tables at the top of this plan
  say, row by row: fixed, dropped with its reason, or left with why.

## Counts, 2026-11-11

- **Kit:** 526 tests, 0 failures; 1 skipped by design (`testRealProductsWhenThereAreAny`, which needs
  `VERBINAL_REAL_SPECTRA`). MCPCore 74, 0 failures.
- **App:** 2644 tests, 1 skipped. The one failure was `SpecTargetSizeTests`, the first time it ran with the
  screen unlocked: Open…, the project menu, the zoom buttons, the list's headings and the shared header's
  Go back, About, Settings and file-browser buttons were under 20 pt. Each now has `hitArea()` (moved to
  `Helpers`, as the header is every screen's). **Left:** that test and `testRunIsInSightWithoutScrolling`
  run only with the screen unlocked, and have not run since. Seen once each in two runs, attached to
  whichever test was running: the system's own "[Internal] … priority inversion" runtime note.
- **Python, standard library, on the Mac:** 141 tests, 0 failures, 96 skipped (they need numpy, scipy,
  astropy).
- **Python on the compute image** (`run_code`, `private-test/verbinal-execution:0.0.2`, run `C182819A`):
  141 tests, 0 failures, 0 skipped. Before the last fixes the same image found 9 failures and 2 errors:
  S4's calibration, S8's S/N at 2 and 3, the known answers' `blames` on a right answer, the radial-velocity
  test file's two moved names, and two bundle artefacts (macOS `._` files).
- **The tests against the code before plan 59** (HEAD's package, the same tests, the same image): 6
  failures and 20 errors — the new tests, each for want of what it tests.
- **Builds:** Debug, the universal Release (x86_64 and arm64) and iOS (simulator): no warnings.

## S4 on the compute image: what the radial-velocity σ was, and is

Claimed σ (the errors') over the spread of what is measured, over seeded trials on synthetic spectra of
20 lines, through Verbinal's `run_code` on `private-test/verbinal-execution:0.0.2`, 2026-11-11. "Truth" draws
the errors on the noiseless spectra, which a run cannot do: it shows the method is right once the data's
own noise is not counted again.

| Regime (S/N, pixel, line σ) | Drawn on the data, fixed window | Each draw its own peak | On the truth | Now: on the data smoothed by ¼ of its lines' σ |
|---|---|---|---|---|
| 500, 0.025 Å, 0.4 Å | 0.91 | 0.95 | 1.03 | 1.07 |
| 50, 0.025 Å, 0.4 Å | 1.52 | 1.51 | 0.95 | 1.02 |
| 20, 0.025 Å, 0.4 Å | — | 1.53 | 0.98 | 1.05 |
| 10, 0.025 Å, 0.4 Å | 1.45 | 1.26 | 0.95 | 1.03 |
| 200, 0.1 Å, 0.13 Å | 1.10 | 1.06 | 1.04 | 1.05 |
| 20, 0.1 Å, 0.13 Å | — | 1.32 | 1.13 | 1.33 |
| 30, 0.05 Å, 0.2 Å | — | 1.30 | 1.07 | 1.23 |

Lines a few pixels wide leave nothing to smooth: there the σ stays wide by up to a third, as before,
and never narrow; `test_with_narrow_lines_at_low_snr_it_errs_wide` holds it so. Combining one-at-a-time
draws to cancel the doubled noise (var(a+b) − var(ab − a − b)) gave 0.995 at S/N 50 and broke down below
S/N 20: not used.

## The live pass, 2026-11-12

The rebuilt app (`84e4af51+`, uncommitted), session `CF17F8FC`, image `private-test/verbinal-execution:0.0.2`,
package 1.5.0 put in storage by the first run, project `Betelgeuse_3`, window 1501 × 878 pt.

- **1.2 and 2.1–2.3, 2.7.** Betelgeuse Hα, 655.85–656.75 nm, one Gaussian: run `20261112-133132-8326`. The
  result opens on its warning, "The model does not describe this line within its errors (χ²ᵣ 667): σ is
  widened by 25.8", with Fit 2 components, Fit a Voigt profile and Use the errors' σ as it is; then what
  it is of (Betelgeuse · Normalized · 2012-02-14, the band, "Run by an assistant"); the centre 656.32522 ±
  0.00062 nm (it was ± 2.0e-05). The model is drawn on the spectrum, its band tinted, with its key. The
  assistant's answer (`get_analysis_run`) gives the same three remedies as the calls that make them; the
  first, run as given: `20261112-133245-1add`, two components, χ²ᵣ 423, warned again (σ × 20.6).
- **3.1, 3.7, 2.9.** The list folds to the analysis chosen; Run stays at the foot, in sight, saying why it
  is off until a band is chosen; an assistant's run left the person's form as it was. Runs: each row its
  source and what it found ("— Centre 656.2770 ± 0.0025 nm"), the one on show marked.
- **1.4.** Reach 1 km/s on 600–620 nm: `20261112-134154-4aea`, the edge warning with "Widen to 2 km/s and
  run again". **Found:** its remedy, run as given (`20261112-134226-6eef`), gave the same 3.77 km/s at the
  edge — under a few bins the search keeps its fewest, so twice the reach searched the same window; with
  the default reach (`20261112-134254-02be`) the velocity is 3.69 ± 0.12 km/s, no edge. **Fixed:** the edge
  remedy widens to take in the best match past the edge (here 6 km/s); a test on the compute image.
- **Found on screen, fixed, to be seen on the next build:** (1) the flux range at full view still ran
  −0.6…1.7 — the rule passed its model, two orders of pure noise, and failed the real orders, whose bands
  widen their spread as noise does; now by each order's S/N from its σ, with a floor of 10, held by a test
  on the real file's orders (`espadons-betelgeuse-orders.json`); (2) the result's actions were cut to
  "Change and R…" and "Show in Stor…" — now on two rows where one does not fit; (3) a σ said alone read
  "2.41264e-05" — now at two figures, "2.4 × 10⁻⁵", and never in e-notation; (4) Show Code's Show in
  Storage said "could not look" of a folder that was there — a check cut short is asked again, and a real
  failure is logged.
- **1.1.** SDSS `spec-0520-52288-0266`, 6500–6700 Å: `20261112-134604-6084` answers values (χ²ᵣ 1.06; no line
  there worth the name, and its σ say so) where it failed on the unit before.
- **1.3.** The two Betelgeuse epochs, 655–657.6 nm: `20261112-134445-15b4`, no caution, median S/N 583.
- **2.5.** The activity bar and `list_activity` give each run's step ("Running on your compute session").
- **3.4, found:** the runs' menus and the Marks filter were 21 × 15, the Marks list's delete 12 × 14 and its
  label field 15 high, the project's "OK" 15 × 13 — the target test's window had no run, mark or project,
  so never showed them. Now it has all three; the menus share `iconMenu()` (bordered, regular), the
  buttons `hitArea()`, the label field a rounded border (a plain field is 15 high whatever its frame).
- **Recipes on the compute image after the live fixes:** 142 tests, 0 failures (run `C6DA6839`).
- **Seen on the next build (2026-11-12):** the flux range at full view 0.04–1.29 (was −0.6…1.7); the result's
  actions on two rows, none cut; σ said alone "2.4 × 10⁻⁵ nm"; Show in Storage "Opens this folder in Storage";
  menus and the Marks label bordered. Reach 1 km/s now offers "Widen to 6 km/s and run again"
  (`20261112-141441-f5d1`); run as given, `20261112-141622-dc49`: 3.69 ± 0.12 km/s, no edge — one press.
- **The person's rule, 2026-11-12: an assistant is the author of what it makes**, "even it follows human user
  guides". Built: `MadeBy` (person, assistant); a fact an assistant says reads "An assistant said", with the
  robot, kept so with the project (`factsBy`), the person's change making it theirs; a run keeps who ran it
  (`run.json` `by`, the project's run entry), the Result says "Run by an assistant" whenever it is shown, the runs
  list puts the robot on its row, `list_analysis_runs` and `get_analysis_run` give `by`. Who asked is never part
  of a run's cache key. Kit and app tests; to be seen on the next build.
- **Tools this client could not call**: `check_analysis` and `set_spectrum_facts` came after its tool list
  was read; 0.4's round trip and the form/tool caution parity wait for a reconnect.

## What the live pass left behind

- Research keeps the SDSS spectrum `spec-0520-52288-0266` (record `1DC34995`), its file in Downloads: 1.1's
  live case.
- `Betelgeuse_3` in storage has three runs of 2026-11-11: `20261111-175007-a0fb`, `20261111-175035-ae24`
  (1.2's "before"), `20261111-175055-9d89` (1.4's and 2.1's "before").
