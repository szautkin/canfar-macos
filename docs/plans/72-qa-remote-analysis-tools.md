# QA handout 72 — Remote Analysis's tools and words (plan 69 phases 6–8)

**Date:** 2026-11-17
**Build:** branch `1_4_3` at the phase 8 commit or later, built and launched by the person. Record
`describe_app`'s `buildCommit`. If `describe_app` does not list `get_analysis_spectrum`, the client holds
an older tool list: reconnect it.
**Audience:** a QA assistant connected over MCP, the person watching the screen and doing what is marked
**(person)**. About ninety minutes; each part stands alone.
**Baseline:** [handout 71](./71-qa-remote-analysis.md), the tile as phase 5 made it. Its cases still hold
except where this handout says they changed (part H).
**Related:** [plan 69](./69-remote-analysis-split.md), its phase 7 design and status.

B3 and C3 changed after the report on `2e2ea372` (`qa-remote-analysis-tools-2026-11-18.txt`), and passed on
`6ff41f3d`; part I is new after that, for the build that follows it.

Record each case **PASS / FAIL / BLOCKED / SKIPPED**. For a FAIL, give the tool's JSON, a `capture_view`
and, for a slow or failed reply, its `logToken`. For every run, give its id.

## Ground rules

1. Start your session (`start_session`) and follow the person's instructions.
2. Work in storage project **16293-2422**, as in handouts 70 and 71. Nothing is deleted: no run, no
   product, no file, no project of the person's. A project, file, mark or export you make, you remove,
   and you list it in the report.
3. Runs use the person's CANFAR allocation; that is allowed.
4. **What is meant to have changed** (decided; not a FAIL):
   - The analyses' and the projects' tools are in their own area, `analysis` ("Remote Analysis"), no
     longer under Spec Viewer's.
   - `open_spectrum` opens files to look at. It takes no `run`, `product` or `addToProject`:
     `add_to_project` takes `source`, `run` and `product`.
   - `get_analysis_view` says `panel` and `analysesPart` at the top of its answer, beside the view, not
     inside `display`.
   - Every tool refuses an argument it does not take, as it has since plan 30, now saying where to look:
     `unknown argument(s) ["panel"] (list_apps says which tool takes what); it takes […]`.

## A — The tools by tile

| Case | Check |
|---|---|
| A1 | `list_apps`: an area "Remote Analysis" (`analysis`) holds the projects' tools (`list_projects`, `open_project`, `create_project`, `add_to_project`…), the analyses' (`list_analyses`, `check_analysis`, `set_analysis_form`, `list_analysis_runs`, each `spec_*`…), `get_compute_env`, and the twins. "Spec Viewer" (`spectra`) holds `open_spectrum`, `get_spec_view`, `set_spec_view`, `get_spectrum`, `close_spectrum`, `set_spectrum_facts`, `annotate_spectrum`, `list_spectrum_annotations`, `export_spectrum`, `list_line_lists`, `find_spectrum_files`, `get_spec_image`, and no analysis or project tool. |
| A2 | `describe_app` with `app: "analysis"` lists the same tools, each with its summary. |
| A0 | **(person)** The landing screen: the tiles at full size, four to a line in the table's order (three full lines with the AI Guide tile off); narrowing the window on Home gives three, then two to a line; going to another screen from a narrow Home widens the window to 900 points. `capture_view` of each. |
| A3 | `get_current_view`'s description lists every mode, `remoteAnalysis`, `remoteCompute` and `workflows` among them. With Remote Analysis on screen, its `mode` is `remoteAnalysis`. |

## B — Into a project, by `add_to_project`

| Case | Check |
|---|---|
| B1 | With 16293-2422 open in Remote Analysis, open a file in Spec Viewer (`open_spectrum`) and say a fact (`set_spectrum_facts` `medium: "air"`). `add_to_project` with `source` (its file name) adds it: `get_analysis_view` lists it with `medium` air, said. The bar says an assistant added it. Undo with `remove_from_project`. |
| B2 | With an ESPaDOnS product open in Spec Viewer showing "UnNormalized" (`set_spec_view` `choice`), `add_to_project` `source` adds it showing the same choice in Remote Analysis. Remove it after. |
| B3 | `add_to_project` with `run` (a run of 16293-2422 that kept a spectrum, `list_analysis_runs`) and, when it kept several, `product`: the product is a source of the project at once, selected, and the bar names you. Called again, it is selected, not added twice: in this storage project each read is a new copy on the Mac, yet the second call does not read the product. It reads the run's record (`runs/<id>/run.json`), to learn what the run kept, as every call naming a run does: two requests in its timing, the listing of the run's folder (a storage project's file is looked for before it is read) and the record's download, which the log names. `get_analysis_view` lists that `identity` once. Remove it after (`remove_from_project`). |
| B4 | Refused, each saying why, with nothing changed: two ways at once (`run` with `path`); `product` without `run`; `file` without `downloaded_observation_id`; `missing` with `source`; a `source` not open in Spec Viewer; any call with no project open. |
| B5 | `open_spectrum` with `run` is refused. `open_spectrum` with `path` and `addToProject: true` is refused, naming `addToProject`, and opens nothing. |

## C — The twins, on Remote Analysis's own sources

Open 16293-2422 in Remote Analysis and close every file in Spec Viewer first.

| Case | Check |
|---|---|
| C1 | `get_analysis_spectrum` gives the selected source's values, binned as `get_spectrum` does; with `source` and `range`, those. `get_spectrum` is refused: Spec Viewer has nothing open. |
| C2 | `annotate_analysis_spectrum` (`x`, `text: "QA"`, in the unit shown) marks the selected source: `capture_view` of Remote Analysis shows it, `list_analysis_spectrum_annotations` lists it, and `list_spectrum_annotations` is refused. |
| C3 | The same file opened in Spec Viewer shows that mark there too: marks are kept with the file. A storage product's `file` is Verbinal's copy, which `open_spectrum` refuses, naming the call that opens it: `open_vospace_file` with the path after `vos:` in its `identity` and `viewer: "spec"`. Close it in Spec Viewer after. |
| C4 | `select_annotation` (`viewer: "spec"`, the mark's `id`), with Remote Analysis on screen: the mark is picked out and Remote Analysis centres on it. `remove_annotation` (`viewer: "spec"`, `target` the source's file, `id`) removes it. |
| C5 | `export_analysis_spectrum` (`what: "data"`, `format: "csv"`) proposes "Export the spectrum as its plot shows it in Remote Analysis as CSV to Downloads" (what the plot shows is the default now; with `region: "whole"` it says "the whole spectrum"), of the kind files on this Mac (`get_current_view.permissions`). **(person)** Allow it: the file is Remote Analysis's selected source. Delete the file after. |
| C6 | `get_analysis_image` with the Analyses pane on show and a result shown draws the result, named in its caption; `get_spec_image` of the same file in Spec Viewer draws none (as handout 71 E2). |

## D — The panes, and arguments a tool does not take

| Case | Check |
|---|---|
| D1 | `get_analysis_view`: `panel` and `analysesPart` at the top of the answer, `display` without them. `get_spec_view` has neither anywhere. |
| D2 | `set_analysis_view` with `panel: "analyses"`, `analysesPart: "runs"` and `spectralUnit: "GHz"` changes all three, and its answer says them. With a bad `fluxUnit` added, it changes none of them (all or nothing). |
| D3 | `set_analysis_view` with a misspelt argument (`"spectralunit"`) is refused, naming it, and nothing changes. `set_spec_view` with `panel` is refused the same way, the refusal saying "list_apps says which tool takes what". |
| D6 | A key two sources share, asked of Remote Analysis (`set_analysis_view` `source` a title two epochs share): refused, naming both and "sources open in Remote Analysis", never Spec Viewer. |
| D4 | With no project open, `set_analysis_view` `panel: "project"` is refused: "No project is open". |
| D5 | Refusals name their screen and its tools: `set_analysis_view` `velocityFrom` on a source with no line mark says to mark it with `annotate_analysis_spectrum`; `get_analysis_spectrum` with nothing open in Remote Analysis says "No spectrum is open in Remote Analysis". |

## E — The analyses from the recipes' new place

Phase 6 moved the analysis package's folder in the repository; the app ships the same bytes.

| Case | Check |
|---|---|
| E1 | `get_analysis_package`: the version deployed is the one handout 71 saw, and in storage; no new deploy was needed. |
| E2 | Handout 70 B2 / 71 F1: Line moments with Baseline's channels on the Baseline product of `20261114-235906-32c0`. A rerun answers the earlier run, σ(m0) about 9.31e-05 K GHz. |
| E3 | Handout 70 D4 / 71 F2: Baseline on the cube, LSRK, `exclude [[-14.3268, 49.393]]`: 6137 channels fitted, rms 0.0716 K. |

## F — The words

| Case | Check |
|---|---|
| F1 | **(person)** Settings ▸ AI Compute ▸ Analyses: "Remote Analysis's CANFAR analyses run on this image…"; when signed out, "Sign in to run CANFAR analyses."; the Show Code help ends "— in Remote Analysis". Nothing there names Spec Viewer. |
| F2 | **(person)** Remote Compute, a run sent by an analysis: Run Again's help says "Run an analysis again from Remote Analysis, which keeps each run". |
| F3 | **(person)** On a French Mac: the same three texts in French, naming « Analyse à distance »; Remote Analysis's empty screen says « depuis la Visionneuse Spec avec Ajouter au projet »; an image's pane says « Une image, une source pour la photométrie… la Visionneuse FITS la montre dès maintenant ». |
| F4 | **(person)** The manual, in the repository or on the site once published: chapter 17 is Spec Viewer, a viewer, with "Into a project"; chapter 18 is Remote Analysis, with projects, the analyses and their generated table; the contents and Home's tile table list both, in English and French. |

## G — Carried over

Handout 71's cases not run yet, and its D8 and D9 (as its part G), run on this build.

## H — Handout 71's cases this build changes

- **B6:** `open_spectrum run:` is refused now; `add_to_project run:` is its case (B3 here).
- **C1:** `get_analysis_view`'s `panel` and `analysesPart` are at the top of its answer (D1 here).
- **E1:** `set_spec_view` with `panel` is refused as an argument it does not take, pointing at list_apps;
  it does not name `set_analysis_view`.

## I — Copies of storage files (found after the report on `6ff41f3d`)

| Case | Check |
|---|---|
| I1 | Two spectra of one file name in two storage folders (find them with `list_vospace_path`, or upload a copy of one into a folder of your own, `upload_to_vospace`, and remove it after). `open_vospace_file` each with `viewer: "spec"`: Spec Viewer has two sources, two `file`s and two `identity`s, each its own folder's, and `get_spectrum` of each gives its own values. Before, the second took the first's place on the Mac: Spec Viewer kept one source, the first's values, while the copy was noted as the second's. Close both after. |

## Report

A table of every case with its result, the run ids made, and `buildCommit`. List every project, file,
mark, export and run you made, so the person can keep or delete them.
