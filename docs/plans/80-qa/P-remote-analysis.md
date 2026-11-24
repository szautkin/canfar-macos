# QA 80 · P — Remote Analysis

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [18-remote-analysis](../../manual/en/18-remote-analysis.md).
**Reports:** `reports/P-<date>-<HHMM>.txt`. **Time:** two sessions of 30 minutes. **Allocation:** two runs,
with the person's yes, in session 2. **The person:** the yes; P-B10; P6's decision.

## Status, 2026-11-21

- QA 79's P ran on `e8deba26`: P1–P5, P7, P8, P-B1, P-B3, P-B5, P-B8, P-B9 PASS. FAIL: P-B2 (79-P-1), P-B4
  (79-P-2), P6 (79-P-3, 79-P-4, 79-P-5), P-B7 (79-P-6), P9 (79-P-7), P10 (79-P-8). P-B6 SKIPPED. Fixed in
  `c5eeb241`, but 79-P-3.
- **79-P-3 is open, the person's.** Template redshift gave 3C 273 z 0.019 ± 0.0009 (template Mrk 817), not
  0.158. Two causes are likely, neither yet measured: the only template that reaches 1015–1233 Å at rest,
  Mrk 817, is HST's own spectrum and holds the Milky Way's absorption lines and the geocoronal Lyα where HST
  saw them, which match the same lines in any HST far-UV spectrum near z 0.02–0.03; and at z 0.158 the
  spectrum shares about half its bins with that template, at the recipe's `FEWEST_SHARED` of 0.5. Masking
  the Milky Way's lines in templates and spectra, or a far-UV quasar template, is a change of the recipe:
  until it is decided, P6's Template redshift case is not run.
- **Session 1, no runs:** P-B2c, P-B4c, P-D1, P-D2. **Session 2, two runs with the person's yes:** P-R1,
  P-B7c, P9c, P-C1, P10c. **(person):** P-B10.
- Left by QA 79: the project `a/b` on this Mac (folder `a_b`), which lists qa79-project's failed run
  20261122-023421-7595 — made by the bug 79-P-2 fixed. Its delete is in P10c.
- **Run 2026-11-21** (`reports/P-2026-11-21-2108.txt`, `468de60f`), two sessions: P-B2c, P-B4c, P-D1,
  P-D2, P-R1, P-B7c, P9c, P-C1 PASS; P10c done (`a/b` stays). No finding. P-B10 and P6's decision
  move to QA 81, with 1.6.0 and the Inspector's changes, which no round has seen.

## What we want to know

That a run that cannot find anything is refused before a session is asked for; that a new project holds
nothing of another; that every value said to have a σ has one; that a project copied to storage takes its
runs and products, and its Mac copy goes only when storage has all of it.

## Cases

| # | Steps | PASS if |
|---|---|---|
| P-B2c | **79-P-1.** Open rox 39 as QA 79's P did (axis nm, 369.28–1048.15). `check_analysis` `spec_baseline` with `exclude` `[[1, 2]]`; then, **with the person's yes** (it should run nothing), `spec_baseline` the same; `list_analysis_runs`; `list_activity`. | `check_analysis`: refused, "None of the windows, 1–2 nm, holds any of rox 39's points, which cover 369.28–1048.15 nm: fitted through the line, it would be no baseline. Give the windows over its lines." The call refused with the same words before any session is asked (no compute task in `list_activity`), and no failed run is added to the open project. |
| P-B4c | **79-P-2.** `create_project` a title of 300 `a`s; then `open_project` 16293-2422 (it has runs); `create_project` `qa80-empty`, `place` mac, `addOpen` false; `list_analysis_runs`. | The first refused: "A project's name is at most 200 characters", nothing made. `qa80-empty` is open and lists no run — none of 16293-2422's. 16293-2422 unchanged. |
| P-D1 | **79-P-4.** Read the descriptions of `spec_baseline`, `spec_line_moments` and `spec_stack_epochs` (tools/list), and `get_analysis_run` of one run of 16293-2422 (reading changes nothing). | `rms` is "(Residual rms, the spectrum's flux unit, no σ)"; `peakAt` "(Peak at, the spectrum's spectral unit, no σ)"; `lower`, `upper` "…, no σ"; every other value with a unit "± σ". In the run, each value said "± σ" has its σ. |
| P-D2 | **79-P-5.** In that run's answer, `call`; then `get_spec_view` (or the Remote Analysis view) for the unit shown. Then `list_analysis_runs`, a failed run's `call` if one is listed. | `call.unit` is there whenever `call.arguments` has a `band` or a value on the spectral axis, and it is the unit shown; the band's numbers are in it. |
| P-R1 | **(person's yes, run 1)** `create_project` `qa80-project`, `place` mac, `addOpen` false; `add_to_project` rox 39; `spec_baseline` on it with `exclude` a window over one of its lines (e.g. Hα, 656.0–657.0 nm). Then **run 2**: `spec_normalize_continuum` on it. | Two runs, each finished, with records and products listed in `list_analysis_runs`. |
| P-B7c | **79-P-6.** `get_spec_view` (or the Remote Analysis view): note rox 39's `id`. Remove from Project, then the bar's Put It Back (ask the person to press it; `point_at_ui` `analysis.removed.putBack`). Read the id again. | The same `id` as before, with its choice and facts. |
| P9c | **79-P-7.** `close_project`; `copy_project_to_storage` `qa80-project`; `list_vospace_path` `Verbinal-Analysis/qa80-project`, then its `runs` and `products`. | Storage holds `project.json`, a folder under `runs/` for each of the two runs, and each run's products in `products/` — as many as the Mac copy had. |
| P-C1 | `remove_project_from_mac` `qa80-project`; `open_project` it from storage; `list_analysis_runs`; `get_analysis_run` each run; open one product (`add_to_project` `run`, or `open_vospace_file`). | The Mac copy goes (as `permissions` says). From storage: two runs, `missing` empty, each run's record read, the product opens. |
| P10c | Clean-up: `delete_analysis_run` each run of `qa80-project`; `delete_project` `qa80-project`; `delete_project` `qa80-empty` and, with the person's word, `a/b` on this Mac. | Each run deleted — none left listed after "Not found" (79-P-8). The projects go as `permissions` says; 16293-2422 untouched. |
| P-B10 | **(person)** Sign out while a run is going; sign in again. | The tile locks; the run finishes or stops, said; nothing lost. |

## Watch

A run that fails after a session was asked for when a check could have said so first; a project listing a
run it did not make; a value that comes back without the σ its tool promised.
