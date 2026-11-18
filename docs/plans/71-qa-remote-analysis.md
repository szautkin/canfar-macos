# QA handout 71 — Remote Analysis, its own tile (plan 69 phase 5)

**Date:** 2026-11-17
**Build:** branch `1_4_3` at the phase 5 commit or later, built and launched by the person. Record
`describe_app`'s `buildCommit`. If `describe_app` does not list `get_analysis_view`, the client holds an
older tool list: reconnect it.
**Audience:** a QA assistant connected over MCP, the person watching the screen and doing what is marked
**(person)**. About two hours; each part stands alone.
**Baseline:** handout 70's pass ([qa-spec-analyses-2026-11-17.txt](./qa-spec-analyses-2026-11-17.txt)):
the analyses worked then inside Spec Viewer. Part F holds them to the same values now.
**Related:** [plan 69](./69-remote-analysis-split.md), its decisions D3–D7 and phase 5's.

Record each case **PASS / FAIL / BLOCKED / SKIPPED**. For a FAIL, give the tool's JSON, a `capture_view`
and, for a slow or failed reply, its `logToken`. For every run, give its id.

## Ground rules

1. Start your session (`start_session`) and follow the person's instructions.
2. Work in storage project **16293-2422**, as in handout 70. Nothing is deleted: no run, no product, no
   file, no project of the person's. A project, file or mark you make, you remove.
3. Runs use the person's CANFAR allocation; that is allowed.
4. **What is meant to have changed** (decided by the person; not a FAIL):
   - Spec Viewer has no project menu, no Analyses or Project pane, and never asks "Add to the project?".
   - Projects and analyses are in Remote Analysis, locked until sign-in.
   - The control ids on Remote Analysis's screen are `analysis.*` (`analysis.run`, `analysis.fit`,
     `analysis.project.title`).

## A — The tile and the landing screen

| Case | Check |
|---|---|
| A1 | `capture_view` of the landing screen in a wide window. Three rows: Portal, Remote Compute, Storage, **Remote Analysis**, Search · Research, FITS Viewer, Cube Viewer, Spec Viewer, Workflows · Addons, (AI Guide when on), AI Assistant. Each row starts a line of its own. |
| A2 | **(person)** Narrow the window step by step until the tiles take 3, then 2 columns. Each row still starts a new line, wraps within itself, and keeps its order. Nothing is cut off, and no row starts in the middle of another. |
| A3 | **(person)** Signed out, the Remote Analysis tile shows the lock. Tapping it asks for sign-in, and after sign-in Remote Analysis opens. `navigate_to remoteAnalysis` signed out does not show its screen. |
| A4 | The Go menu lists Remote Analysis after Storage, with no shortcut. `navigate_to remoteAnalysis` signed in shows its screen, titled "Remote Analysis" ("Analyse à distance" in French). |
| A5 | `list_ui_targets` on the landing screen names `home.remoteAnalysis`. |

## B — Spec Viewer, a viewer

| Case | Check |
|---|---|
| B1 | Open the JCMT cube in Spec Viewer (`open_spectrum`). `list_ui_targets`: no `spec.projectMenu`, `spec.detailPane`, `spec.analyses.*` or `spec.newProject`. Its empty screen (close all) offers Open… and the recent files only. |
| B2 | Signed in, the Source pane shows **Add to Project** (`spec.addToProject`), and the source's row menu shows Close, Add to Project, Show in Finder. **(person)** Sign out: Add to Project is gone from both, and nothing else changes. |
| B3 | With project 16293-2422 open in Remote Analysis, Spec Viewer's Add to Project ▸ Add to "16293-2422" adds the file. Spec Viewer stays on screen, and the button reads **In "16293-2422"**; pressing it shows Remote Analysis with the file in the list. Undo it with Remove from Project there. |
| B4 | With no project open in Remote Analysis, Add to Project lists the projects ("Open Project with It") and **New Project with It…**. Choose New Project with It…: Remote Analysis shows, New Project's sheet opens, and Create asks "Add what is open…?". Add makes the project holding the file. Delete that project afterwards (it is yours). |
| B5 | Say a fact in Spec Viewer first (Source pane: medium vacuum), then Add to Project. `get_analysis_view`: that source's `medium` reads vacuum, said. With a choice picked (ESPaDOnS "UnNormalized"), the project's source shows the same choice. |
| B6 | A run's product opened in Spec Viewer (`open_spectrum run: <id>`) is looked at only: `get_analysis_view` does not list it. With `addToProject: true` it is added, and Remote Analysis's bar names you. |

## C — Remote Analysis's screen

| Case | Check |
|---|---|
| C1 | `open_project` 16293-2422 (storage). Remote Analysis shows the project's bar, its sources, the plot, and the side pane's Source · Analyses · Project. `get_analysis_view` gives `panel` and `analysesPart`; `get_spec_view` gives neither. |
| C2 | Add Source ▸ From This Mac… adds at once. From Research and From Storage take you there; Research's Open In ▸ Spec Viewer opens the file in Spec Viewer, plainly, with nothing asked (part D), and B3's Add to Project adds it. |
| C3 | The Project pane: title, notes, copy to storage and Delete Project… behave as in handout 70's era. Check one rename on a project of your own, never 16293-2422's. A source row's menu has Remove from Project, Delete…, Show in Finder. **(person)** Delete… on a file only this Mac has asks first, saying who deletes it. |
| C4 | The Analyses pane: Get Ready from the CANFAR chip, the Inspector, Show Code (`open_ui "Analysis Code"`), and the runs list. `open_ui "New Project"`, `"Get Ready for Analyses"` and `"Analysis Code"` open on Remote Analysis's screen. |
| C5 | A run's product: **Open as a Source** (`analysis.result.openProduct`) adds it to the project at once, with nothing asked, and selects it. Pressed again, it selects the one already there. |
| C6 | Dropping a file onto Remote Analysis with a project open adds it, as From This Mac does. |

## D — Opening from other screens never asks

| Case | Check |
|---|---|
| D1 | With a project open in Remote Analysis, Research ▸ Open In ▸ Spec Viewer, Storage's open, Search's spectrum button, the FITS Viewer's Open in Spec Viewer, and the Cube Viewer's Send to Spec Viewer each open in Spec Viewer, with no question. The project's sources (`get_analysis_view`) are unchanged. |
| D2 | `close_spectrum` on a file that is in the project and open in Spec Viewer closes it in Spec Viewer only; the project keeps it. |

## E — Assistants on Remote Analysis

| Case | Check |
|---|---|
| E1 | `set_analysis_view` with `source`, `band`, `spectralUnit`, `panel: "analyses"`, `analysesPart: "runs"` steers Remote Analysis's screen. One bad value changes nothing (all or nothing). `set_spec_view` with `panel` is refused, naming `set_analysis_view`. |
| E2 | `get_analysis_image` with a result on show in the Analyses pane draws the result and names it in the caption (`result`). `get_spec_image` of the same file in Spec Viewer draws no result. |
| E3 | A remedy that asks for a fact (a Baseline or Line moments caution offering one, or a forced case the person sets up) names `set_analysis_source_facts`; calling it as given changes the project's source, not Spec Viewer's. |
| E4 | `check_analysis` naming a source that is open only in Spec Viewer is refused with "No … is open in Remote Analysis: get_analysis_view lists them"; with none selected, "… add_to_project adds one to the project open". |
| E5 | `create_project` with `addOpen` says "with what is open in Remote Analysis" in its proposal. |
| E6 | `list_ui_targets` on Remote Analysis's screen: the plot's controls are `analysis.fit`, `analysis.plot`, `analysis.overview`…; Run is `analysis.run`; the bar is `analysis.project…`. `point_at_ui analysis.run` points at Run. |

## F — The analyses still give handout 70's values

On 16293-2422 in Remote Analysis, with handout 70's setups. A rerun of the same data and parameters answers
the earlier run ("the same data and parameters"), which is itself the check.

| Case | Check |
|---|---|
| F1 | 70 B2: Line moments with Baseline's channels 6137 on the Baseline product of `20261114-235906-32c0`. σ(m0) is about 9.31e-05 K GHz. |
| F2 | 70 D4: Baseline on the cube, LSRK, `exclude [[-14.3268, 49.393]]`. 6137 channels fitted, rms 0.0716 K. |
| F3 | 70 A1–A6: `set_analysis_form` works as in handout 70, on Remote Analysis's form. |
| F4 | 70 C2–C7: the cautions and refusals before a run read as in handout 70, on screen and in `check_analysis`. |
| F5 | 70 D2: the window alone outside the spectrum is refused as `invalidArgument`, input `exclude` (fixed after handout 70), and the activity bar does not say "failed". |

## G — Carried over from handout 70

| Case | Check |
|---|---|
| G1 | 70 D8: a spectrum as observed, with its site, from CADC: its Baseline product offers the barycentric velocity axes its source does. BLOCKED if none is found in 20 minutes, saying what was searched. |
| G2 | 70 D9 **(person)**: on a French Mac, a Baseline warning, Line moments' `notOnZero`, the Remote Analysis tile and its empty screen read in French. |

## Report

A table of every case with its result, the run ids made, and `buildCommit`. List every project, file and run
you made, so the person can keep or delete them.
