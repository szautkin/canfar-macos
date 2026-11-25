# QA 82 · P — Remote Analysis

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [18-remote-analysis](../../manual/en/18-remote-analysis.md).
**Reports:** `reports/P-<date>-<HHMM>.txt`. **Time:** two sessions of 30 minutes. **Allocation:** none —
nothing is run. **The person:** the yes for P-R1, which changes their project 16293-2422.

## Status, 2026-11-24

- QA 81's P passed every case it ran (1.6.0 and the Inspector's changes seen working) but P-U1a, SKIPPED:
  its "band whole" was refused by the line analyses, and one caution was the most found.
- **16293-2422 lost its sources** on 2026-11-22: an assistant made the storage project `qa-astro-audit`,
  empty, while 16293-2422 was open, and the save of the project still open wrote it with nothing in it
  (rev 90). Fixed in `7cd97afb`. Its files are untouched in storage; its 22 runs keep their records, each
  naming the sources it ran on.
- 81-Z-1: Remote Analysis's refusals named Spec Viewer's tools; fixed in `9cc06caa`.
- **Session 1:** P-RACEc, P-U1a, P-Z1c. **Session 2:** P-R1, with the person's yes.
- **Run 2026-11-24** (`reports/P-2026-11-24-1948.txt`, `d9d0f4bb`): P-RACEc, P-U1a (6 cautions folded),
  P-Z1c, P-R1 PASS. P-R1 put back 4 sources — the 3 spectra and the one product its runs name — at
  rev 93. **Not yet back:** the session logs of QA 80 and of 2026-11-22 show every opening of
  16293-2422 fetched four products as sources; three are not back — the baseline products of runs
  `20261114-184828-0fe6`, `20261117-143833-3c51` and `20261117-144412-c726` — and one spectrum, most
  likely `1573200i` as hdu0/1, which its runs also used. The person's call.
- **Session H** (`reports/H-2026-11-24-2013.txt`): the three baseline products are back (rev 96, 7 sources).
  `1573200i` as hdu0/1 was refused — a project holds a file once — so the eighth was not it. Handout 72's
  report names the eight: the eighth is `Betelgeuse_-150-150kms-20261113-073016.ecsv`, a velocity cut in
  `~/Downloads`. Its `add_to_project` `path` is the person's to say yes to.

## What we want to know

That making a project never changes the one open; that three cautions or more fold, and hide nothing; that
16293-2422 gets back the sources it had, as its runs name them.

## Cases

| # | Steps | PASS if |
|---|---|---|
| P-RACEc | **The fix.** `open_spectrum` `~/Downloads/1941103i.fits` (choice Normalized); `create_project` `qa82-keep`, `place` storage, `addOpen` false; `add_to_project` `source` rox 39 (its id from `get_spec_view`); `list_projects` (its `rev`, its sources). Then `create_project` `qa82-fresh`, `place` storage, `addOpen` false; two or three other calls (a few seconds); `open_project` `qa82-keep`; `list_projects`. | `qa82-keep` has rox 39 before and after, its `rev` unchanged by the second `create_project`; `qa82-fresh` was open and empty. Then `delete_project` both (as `permissions` says). |
| P-U1a | **05eea02e, again.** Three copies of a spectrum with no error column: `upload_text_to_vospace` `verbinal-qa-74/qa82-a.csv`, `qa82-b.csv`, `qa82-c.csv`, each with the text below; `open_vospace_file` each, viewer `spec`; `create_project` `qa82-u1a`, `place` mac, `addOpen` false; `add_to_project` `source` each (ids from `get_spec_view`). `set_analysis_view` panel analyses; `set_analysis_form` `analysis` `spec_stack_epochs`, `sources` the three; `check_analysis` the same; `list_ui_targets`; then `open_ui` on the folded line; `list_ui_targets` again. | `check_analysis` gives three cautions or more (each source's missing error column). On screen one folded line "N cautions — review before running", N that count, and the parameters and Run in sight without scrolling. Opened, it lists each caution, with its remedy buttons. Nothing is run. Clean-up: `delete_project` `qa82-u1a`; delete the three files. |
| P-Z1c | **81-Z-1.** With `qa82-u1a` open (before its clean-up): `set_analysis_form` `analysis` `spec_line_moments`, `band` whole; then `analysis` `spec_baseline`, `sources` one of the three; `man` `spec_baseline` (its `source` argument). | Refused: "spec_line_moments always runs on the band selected (set_analysis_view band)." and "… runs on the spectrum selected: set_analysis_view source selects it."; `source` reads "its id from get_analysis_view's sources". No `set_spec_view` or `get_spec_view` in any of the three. |
| P-R1 | **The person's yes, first: it changes their project.** `open_project` 16293-2422 (storage); `list_projects` (`rev`, `sources`, `missing`); `list_analysis_runs`; `get_analysis_run` each run, noting each source it ran on (identity, name, choice). Write the list — distinct sources, those that are a run's product marked so — and **ask the person** which to put back. For each yes: `open_vospace_file` it (viewer `spec`, its choice), then `add_to_project` `source`; a run's product with `run` and `product`. `list_projects`; `get_analysis_view`. | The sources the person said yes to are back, each once, with the choice its runs used; `missing` is empty; the 22 runs are listed as before. Write the count put back (QA 80 read eight). Nothing else in 16293-2422 changes. |

The text of each `qa82-…csv`, as one string:

```text
wavelength [nm],flux
655.0,1.00
655.5,1.02
656.0,1.10
656.5,1.60
657.0,1.12
657.5,1.03
658.0,1.00
```

## Watch

A project's `rev` that moves when it was not the one changed; a caution the fold hides that should have
stopped a run.
