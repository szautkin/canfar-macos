# QA 81 · P — Remote Analysis

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [18-remote-analysis](../../manual/en/18-remote-analysis.md).
**Reports:** `reports/P-<date>-<HHMM>.txt`. **Time:** two sessions of 30 minutes. **Allocation:** in
session 2, three analysis runs and one `run_code`, with the person's yes. **The person:** the yes; P-B10
and P6's decision are in [the person's cases](./persons-cases.md).

## Status, 2026-11-24

- QA 80's P ran on `468de60f`: every case PASS (P-B2c, P-B4c, P-D1, P-D2, P-R1, P-B7c, P9c, P-C1; P10c
  done). `a/b` stays on this Mac.
- **Not yet seen by any QA round:**
  - `8310529e`, verbinal_analysis **1.6.0**: Baseline's residual rms is weighted by the error column when
    the spectrum has one (S1); Show Code's script runs as it is (S6, `seed`); Normalize continuum and Stack
    epochs merge the wavelengths an echelle's overlapping orders repeat (S4); Line moments warns when
    moment 0 is negative, an absorption line (S5); Radial velocity's barycentric ratio (S2) and Fit line
    profile's multi-component Monte Carlo (S3) changed too.
  - `05eea02e`, the Inspector: three or more cautions fold behind one line, "N cautions — review before
    running" (U1a); an analysis of several sources ticks, by default, only those on the selected
    spectrum's axis kind, and no derived product unless it is the one selected (U1b); a derived product's
    line in Sources carries its run's last four characters (U2); a result's value ± σ on one line,
    `continuumFraction` as a percentage (U3).
  - `92f66f9a`: opening, making or closing a project clears the Inspector's result, ticks and values.
- **Session 1, no runs:** P-161a, P-U1a, P-U1b, P-U2, P-92. **Session 2, the person's yes:** P-S1, P-S4
  (with P-U3), P-S5, P-S6, P10d.
- **Run 2026-11-24**, two sessions (`reports/P-2026-11-24-1801.txt`, `…-1821.txt`, `4a6a2ebe`):
  P-161a, P-U1b, P-U2, P-92, P-S1, P-S4 (with P-U3), P-S5, P-S6, P10d PASS — 1.6.0 seen
  working. P-U1a SKIPPED: line analyses always take the band selected, so the plan's
  "band whole" was refused, and one caution was the most found. **16293-2422 had no
  sources** (rev 90): emptied on 2026-11-22 when a storage project was made, empty, while
  it was open — a save of the project still open (fixed `7cd97afb`). Its refusal naming
  set_spec_view: 81-Z-1, fixed `9cc06caa`.

## What we want to know

That 1.6.0 is what runs, and that each of its changes shows where a person looks; that the Inspector's new
folding and defaults help and hide nothing; that nothing of one project is left in the Inspector of another.

## Cases

| # | Steps | PASS if |
|---|---|---|
| P-161a | `get_analysis_package`; `get_compute_env`. | `version` is "1.6.0", in `.verbinal/analysis/1.6.0`; its `state` said (`deployed`, `different` or `none` — the first analysis deploys it). Older versions in `others`. |
| P-U1a | `create_project` `qa81-p`, `place` mac, `addOpen` false; `open_spectrum` `~/Downloads/1941103i.fits`, choice Normalized; `add_to_project` it. `set_analysis_form` `analysis` `spec_line_moments`, `band` whole; `check_analysis` the same; `list_ui_targets` on the Inspector (`set_analysis_view` panel analyses). If fewer than three cautions, try `spec_fit_line_profile` likewise and write each count. | With three or more: one folded line "N cautions — review before running", N the count `check_analysis` gives, and the parameters and Run in sight without scrolling; `open_ui` on that line lists each caution with its remedy buttons. With fewer than three, they show unfolded, as before — write the counts and call it SKIPPED. |
| P-U1b | `open_project` 16293-2422 (storage; only read). `set_analysis_view` panel analyses; `set_analysis_form` `analysis` `spec_stack_epochs`; read the answer's ticked `sources`; `get_analysis_view` for each source's axis and whether it is a derived product. | Ticked by default: only sources on the selected one's axis kind (no velocity beside frequency or wavelength), and no derived product (a baseline's Subtracted) unless it is the one selected. Write the ticked and the unticked, with why each. Nothing is run; the project is unchanged (`rev` before and after). |
| P-U2 | With 16293-2422 open: `list_ui_targets` on the Sources list (`set_analysis_view` panel spectrum); `list_analysis_runs`. | A derived product's line reads "<its spectrum> (<last four characters of its run id>) · <date>", e.g. "Subtracted (0fe6) · 2026-05-06", the four characters those of the run that made it in `list_analysis_runs`. A file's own spectrum has no run id. |
| P-92 | With 16293-2422 open and P-U1b's ticks in the form: `set_analysis_form` `fromRun` one of its finished runs (its result shown); then `create_project` `qa81-other`, `place` mac, `addOpen` false; `set_analysis_form` with nothing; `get_analysis_view`. Then `delete_project` `qa81-other`. | In `qa81-other` the form is empty of 16293-2422: no source ticked, every value its default or suggested, no result shown, no failure said. 16293-2422 unchanged. |
| P-S1 | **(person's yes, run 1)** In `qa81-p`: `spec_baseline` on rox 39 · Normalized with `exclude` 656.0–657.0 nm; `get_analysis_run`. | Finished. `rms` given with no σ. The run's record names verbinal_analysis 1.6.0 (and spec_baseline 1.2.0, where it gives the recipe's version). QA 80's P-R1 had 1.02569 on 1.5.0, unweighted: write the new value; with an error column it is weighted, so a different value is expected — say whether it is. |
| P-S4 | **(person's yes, run 2)** `spec_normalize_continuum` on rox 39 — its unnormalized spectrum if the file offers one (`get_spec_view` choices), else Normalized, as QA 80's P-R1; `get_analysis_run`; the Result on screen (`set_analysis_view` analysesPart result; `list_ui_targets`). | Finished, with no error of wavelengths not increasing (ESPaDOnS' orders overlap). **P-U3:** on screen each value and its σ on one line; `continuumFraction` as a percentage ("72.6%"), the same number as `get_analysis_run`'s fraction × 100. |
| P-S5 | **(person's yes, run 3)** `list_line_lists`; `spec_line_moments` on rox 39 · Normalized over an absorption line of its photosphere — Na I D2, about 588.8–589.2 nm, or a line the list gives with its place — `band` that window; `get_analysis_run`; the Result on screen. | Finished, `m0` negative, and the warning "Moment 0 is negative: this looks like an absorption feature. Line moments is for emission lines; Peak and clip target positive flux." in the run's warnings and on screen. |
| P-S6 | **(person's yes, a `run_code`)** `get_analysis_code` `analysis` `spec_baseline`, `run` P-S1's run; `run_code` its `python`, as given. | It runs to the end with no TypeError about `seed`. If it prints the residual rms, it is P-S1's to its last digit; write what it prints. |
| P10d | Clean-up: `delete_analysis_run` each run of `qa81-p`; `delete_project` `qa81-p`; `close_spectrum` rox 39. | Each goes as `permissions` says; 16293-2422 and `a/b` untouched. |

## Watch

A caution hidden by the fold that should have stopped a run; a tick on a source that cannot be stacked with
the one selected; a result or value of one project shown in another.
