# Plan 69 — Remote Analysis, its own tile; Spec Viewer, a viewer

Branch `1_4_3`. The person, 2026-11-15: the analyses' scope under Spec Viewer is not what was meant — "the
goal of the feature was to build a visualizer first thing and a set of recipes for analyses, let user see
those, copy from original, make tweaks, and run them again". So:

1. a new tile, **Remote Analysis**, holds all the analysis work now under Spec Viewer;
2. **Spec Viewer** is only a viewer: no analysis of any kind, a very flexible visualization tool;
3. a careful refactor — **no new features, only rearrangement** — by DRY, orthogonality, SOLID and ETC
   (*The Pragmatic Programmer*); subagents do the moves, the chief reviews each and runs the gates.

Decided the same day:

- **D1 — inputs.** Remote Analysis shows the *same plot component* as Spec Viewer: sources, the plot with
  its band, a run's result drawn over it. One plot engine, two tiles.
- **D2 — projects.** Remote Analysis **owns projects** wholly. Spec Viewer opens files; it has no project
  menu, no project bar, no "Add to the project?".

## What is there now (mapped 2026-11-15, 9ff76ea2)

90 Swift files under `Verbinal/SpecViewer/`: Analyses 32 (6.5k lines), MCP 19 (4.0k), Projects 11 (2.3k),
Views 12, Models 11, ViewModels 4, Services 1; the kit's `SpecAnalysis` (3.3k) is already apart and clean.
The ten seams, hardest first:

1. **The viewer's open list is the project's member list.** Every `didSet` of `SpecViewerModel`
   (sources, images, photometry, selectedID, display) saves the project; `openProject`/`closeAll` drive the
   viewer's open and close; `projectMissing`, `projectSourceIDs`, `assistantNote`, `pendingAdd`… live on the
   viewer model.
2. **The viewer model owns the project store, which is the analyses' run store** (`ProjectRunLog`,
   `keepFailed`, `products`, `workplace` all go through `specViewer.projects`).
3. **Band and unit for runs sit on the viewer model** (`selectedBand`, `runSpectralUnit`, `inRunUnit`), and
   analyses write `display.band`, `selectedID`, `plotTool` directly.
4. **The result overlay is made from analysis types and gated on the viewer's pane**, and drawn inside the
   plot layer.
5. **`SpecViewerRootView` hosts the analysis pane and its three sheets** (Get Ready, Analysis Code, Export).
6. **`AppState.openSources(of:in: SpecViewerModel)`**: the analyses' one view of "what is open", passed a
   whole viewer model in ten places.
7. **MCP**: one entry point registers viewer, project, analysis and compute-env tools; `get/set_spec_view`
   carry `panel`/`analysesPart`; `open_spectrum` opens run products and enforces membership.
8. **Every route into the viewer checks `specViewer.projects.open`** (routing, cube spectra, tools).
9. **Small cross-references**: the viewer uses `AnalysisTools.number` and `AnalysisDescriptor.DataKind`;
   analyses use `SpecSourceFactsSection.frame`, `SpecAxisNames`, `SetSpectrumFactsTool`.
10. **Repository paths** to `Verbinal/SpecViewer/Analyses/…` in project.yml, three tests and a README.

## Where it goes

Four parts, each knowing only what is under it:

```
Verbinal/SpectrumCharts/    the plot component and what it draws: views, SpecDisplay, SpecPlotData,
                            axis names, line overlay, marks' spans, the figure. Takes values and a small
                            interface — never a viewer model, never an analysis type.
Verbinal/SpecWorkspace/     "spectra open, one selected, shown so": today's SpecViewerModel without projects
                            and analyses — sources, selection, units, range, band, plot state, facts, keys.
                            A class; each tile has its own instance.
Verbinal/SpecViewer/        the viewer tile: root view, sources list, source pane, marks, export, its tools.
                            Uses SpecWorkspace + SpectrumCharts. Names no project and no analysis.
Verbinal/RemoteAnalysis/    the new tile: Analyses/, Projects/, MCP/, Views/, Resources/, tests/.
                            Uses SpecWorkspace + SpectrumCharts + the kit's SpecAnalysis + Remote Compute.
```

- **Two workspaces, one class.** `appState.specViewer` (the viewer's) and `appState.remoteAnalysis.workspace`.
  A file opened in Spec Viewer is not in a project; a project opened in Remote Analysis does not change
  what Spec Viewer shows. Seam 8 goes away for the viewer: nothing asks, nothing refuses.
- **Projects watch a workspace, they are not in it** (seam 1). The workspace says "something changed" through
  one hook; a `ProjectSession` in Remote Analysis holds the store, the missing members, the ids, the
  assistant's note, the pending add, and saves. Dependency inverted: workspace knows no project.
- **Analyses read a workspace through one narrow view** (seams 3, 6): the run's band and unit become an
  extension in Remote Analysis over the workspace's `band` and `shownSpectralUnit`.
- **The plot draws a plain overlay** (seam 4): a line, a tinted stretch, a label. Remote Analysis makes one
  from a run; the plot knows nothing of runs.
- **Remote Analysis's screen is today's Spec Viewer layout**: project bar and sources at the left, the plot,
  the pane with Analyses · Project (and the source's facts, which a run needs said). Spec Viewer's is the
  same without the project bar and those panes. The shared pieces (sources list, plot pane, source detail)
  are one view each, composed twice.
- **What must not change, so what is kept still reads:** analysis ids (`spec_*`) and versions, run records,
  the project file (`apps.spec`: its view and its runs), `Verbinal-Analysis/`, `Spec Projects/`,
  `.verbinal/analysis/`, proposal and change kinds, UserDefaults keys. (The outward map lists each.)

## What the outward map found (2026-11-17)

- **Guardrails that will hold the split, already there:**
  - `CodeQualityGuardrailTests.areaFolders` checks each tool lives in its area's folder (area `spectra` →
    `SpecViewer`, `Marks`) and that a store is made once.
  - `AgentToolCatalogParityTests` checks each tool has an `AIGuideCatalog` area. Area `spectra`, titled
    "Spec Viewer", holds 36 named tools plus the 7 analyses' tools (43).
  - `EveryScreenNamedTests`, `ViewerLayoutTests` (three tests) and `RemoteComputeScreenTests` run over
    `AppMode.allCases`: a new mode is checked for named controls and layout without being asked.
  - `scripts/manual-coverage.py` holds every menu item, shortcut and sheet to a row of
    `docs/manual/COVERAGE.md` and a heading of the manual, in English and French.
  - `AnalysisParityGuardrailTests` reads `docs/agent-ui-parity.md`; `AnalysisCatalogTests` writes and checks
    chapter 17's generated table.
- **File budgets** (`CodeQualityGuardrailTests.overBudget`, shrink only):
  - `ContentView.swift` is at 673 of 679 lines, and a mode costs it two `case`s.
  - `AppState.swift` is at 728 of 737.
  - Both must lose lines before the tile is added: the mode-to-view switch and the new tile's property go to
    their own files.
- **What a tile touches:**
  - `AppMode` (case and title);
  - `ContentView` (two switches);
  - `LandingView` (tile and `home.<mode>`);
  - `VerbinalApp` (Go menu; Spec Viewer is ⌘9);
  - `NavigateToTool` (its enum and description);
  - `AppState+UIScreens` (the screen's name);
  - `AppState+Presentations`: "New Project", "Get Ready for Analyses" and "Analysis Code" are registered
    with screen `specViewer`.
  - The Features sheet lists no viewer tile.
- **iOS** excludes `SpecViewer/**` and `**/MCP/**`; the new folders `RemoteAnalysis/`, `SpecWorkspace/`
  and `SpectrumCharts/` must be excluded too while Spec Viewer is Mac only.
- **Stored names that must not change**, or kept data stops reading:
  - folders `Spec Projects` (this Mac), `Verbinal-Analysis` (storage) and `.verbinal/analysis`;
  - the project file's items `"app": "spec"` and its `apps.spec` (view and runs);
  - run records;
  - analysis ids `spec_*`;
  - proposal kind `run_analysis`;
  - AppStorage keys `analysisExport.what`, `analysisExport.format`, `analysisRunsExport.format`;
  - marks' `viewer: "spec"`, which belongs to the viewer.
- **Control ids:** 28 `spec.analyses.*`, 4 `spec.project*`, 4 `spec.newProject*`, 8
  `aiCompute.analyses.*`.
- **Words:**
  - 23 strings name Spec Viewer, 7 of them of analyses, projects or runs (for example "Run an analysis
    again from Spec Viewer", "Sign in to run Spec Viewer's analyses on CANFAR").
  - Chapter 17 and mentions in chapters 00, 02, 03, 05 and 09 and appendix a.
  - Three rows of `COVERAGE.md`; the `mkdocs.yml` navigation.
- **Tests:** 40 files touch the viewer, projects or analyses. Most construct `AppState()`; those that read
  `state.specViewer.projects` or `state.analyses` with the viewer's workspace get a mechanical change of
  address in phases 3–5, never of expectation.

## Review of the draft (2026-11-17)

- **Phase 0 extends the guardrails there are**, rather than adding one beside them:
  - an area `analysis`, titled "Remote Analysis", with folder `RemoteAnalysis`, in `areaFolders` and
    `AIGuideCatalog`;
  - one small boundary test for imports: no viewer or plot file names a project or analysis type, with an
    allowlist that only shrinks.
- **Phase 5 starts by making room**: ContentView's mode switch to its own file, the new tile's state in an
  `AppState` extension. Only then is the mode added.
- **What the person will see change**, which is the decided rearrangement and not a new feature, so QA
  knows to expect it:
  - Spec Viewer has no project menu, no Analyses or Project pane, and never asks "Add to the project?".
  - Every "Open in Spec Viewer" from Search, Research, Storage and the Cube Viewer opens the file there,
    plainly.
  - A project's sources come in through Remote Analysis's Add Source, as they do today.
- **Kept out of plan 69**: the person's aim behind it — recipes seen, copied, changed and run again, and run
  as a headless job on any image that has the packages. Today's Show Code with "Open in Remote Compute"
  is part of that already. The rest is new features, for a plan after the split, once the tile stands
  on its own.

## Decisions (the person, 2026-11-17)

- **D3 — separate apps, separate tools, modular, following the other apps' pattern.**
  - Remote Analysis has its own tools in its own `MCP/` folder and its own catalogue area ("Remote
    Analysis", `analysis`), as FITS, Cube and Spec Viewer each have theirs (`get_fits_view`,
    `get_cube_view`, `get_spec_view`…). Spec Viewer's tools act on Spec Viewer only.
  - **What moves as it is**, names unchanged: the analyses' tools (`spec_*`, `list_analyses`,
    `check_analysis`, `set_analysis_form`, runs, code, export, package, compute environment) and the
    projects' tools (`list_projects`, `open_project`, `create_project`, `add_to_project`,
    `remove_from_project`, `update_project`, `delete_project`, …).
  - **What Remote Analysis gets as its own twins**, for the controls its screen shares with Spec Viewer
    (choosing a source and its spectrum, units, range, band, picture):
    - `get_analysis_view`, `set_analysis_view` and `get_analysis_image`;
    - `set_spec_view`'s `panel` (analyses, project) and `analysesPart` become `set_analysis_view`'s `part`.
    - Each pair is two tool definitions over **one** implementation, the workspace's (DRY).
  - **What leaves a viewer tool for the tile it belongs to:**
    - `open_spectrum`'s `addToProject` goes: a project's member is added with `add_to_project`;
    - its `run` and `product` (a run's product as a source, D5) go to `add_to_project`.
  - The final names are reviewed with the tool phase; nothing an assistant could call disappears without
    its twin.
- **D4 — control ids: renamed to the tile's prefix** (explained to the person; "yes", 2026-11-17).
  - Controls carry stable ids that `list_ui_targets` reports and `point_at_ui`, `select_ui`, `open_ui`
    take. Every screen has its own prefix (`home.`, `search.`, `portal.`, `storage.`, `compute.`,
    `fits.`, `spec.`); sheets have theirs (`analysisCode.`, `getReady.`, `analysisExport.`,
    `analysisRunsExport.`).
  - Today 28 `spec.analyses.*` and about ten `spec.project*` / `spec.newProject*` ids name controls that
    will be in Remote Analysis.
  - **Who relies on them:**
    - assistants find ids afresh each time with `list_ui_targets`, so a rename does not break one;
    - two tests name six of them (`SpecTargetSizeTests`, `SpecProjectOnScreenTests`);
    - plans 59 and 69 as history;
    - no shipped workflow or guide, and nothing stored that this code reads. The person's own guide
      tools, if they name one, would need it changed.
  - Kept, Remote Analysis's screen would list `spec.*` ids for controls that are not in Spec Viewer:
    misleading to assistants and to QA.
  - **Decided: renamed to `analysis.*`** (`analysis.run`, `analysis.project.title`,
    `analysis.newProject`, …) in the phase the controls move. The sheets' prefixes stay. The two tests
    follow the rename (a moved name, not a bent expectation).
- **D5 — a run's product**: in Remote Analysis it is "Open as a Source", added to the project as now.
- **D6 — the landing screen.**
  - **Remote Analysis's tile is in the first row, after Storage** (it needs CANFAR). Search moves to the
    first row's right end.
  - Rows:
    - 1: Portal, Remote Compute, Storage, Remote Analysis, Search.
    - 2: Research, FITS Viewer, Cube Viewer, Spec Viewer, Workflows.
    - 3: Addons, AI Guide, AI Assistant.
  - Today the tiles flow in one grid of 3 to 5 columns by the window's width, so "rows" hold only at five.
  - **Responsive** (the person: "just in 2 columns if really narrow? responsive please"):
    - each row is its own group, starting a new line;
    - the columns follow the width, from 5 down to **2** (today 3);
    - a group wraps within itself when narrower than its tiles.
  - A first-party addon's own tile sits in row 3 with Addons, and AI Guide shows only when its switch is
    on, as now.
  - A layout test at five, three and two columns holds the groups' order and that none starts mid-row.
  - **Go menu**: Remote Analysis with Portal and Storage (`navigateOrPromptLogin`). No shortcut: ⌘0–⌘9
    are all taken. Remote Compute has no Go entry today; that is noted, not changed here.
- **D7 — Remote Analysis is locked; Spec Viewer is open.**
  - `AppMode.remoteAnalysis.requiresAuthentication`: the tile shows the lock and a tap asks for sign-in,
    as Portal, Remote Compute and Storage do.
  - Consequence, by this decision: a project kept on this Mac (made while signed out) is reached only
    signed in.
- **Shared chart components ("from the common shared")**: the plot, its overview, its toolbar, the
  figure, the display state and the overlay are **one module both tiles use**, as `Verbinal/Marks/` is
  for FITS, Cube and Spec. It is named `Verbinal/SpectrumCharts/` and holds no viewer, project or
  analysis type.
  - It is not in `shared/VerbinalKit`: the kit is UI-free and builds for iOS, and the plot needs AppKit
    (cursors, the figure).
  - Its pure parts are already in the kit (`PlotAxis`, `SeriesEnvelope`) and stay there.

## Order of work

Each phase leaves every gate green (kit, app, iOS; the recipes on CANFAR when their folder moves) and is
reviewed before the next. Behaviour does not change until phase 5; phases 1–4 only move dependencies.

0. **The boundary test** (`ArchitectureBoundaryTests`).
   - No viewer file names an analysis or project type or state: Spec Viewer's files today, and
     `SpecWorkspace/` and `SpectrumCharts/` once they exist.
   - Today's offenders are an allowlist, file by file and name by name. It may only shrink: a new name
     fails, and so does one no longer used.
   - It is shown failing on a name taken off the allowlist.
   - The `analysis` area and folder in `areaFolders` and `AIGuideCatalog` come with phase 7, when the
     tools move. Made now, they would fail "tools live in their area" while the tools still sit in
     `SpecViewer/`.
1. **The small cross-references** (seams 9, 10):
   - `number` to a neutral formatter;
   - the item kind to a neutral type the descriptor aliases;
   - tests read the recipes' folder from one constant.
   - (`SpecAxisNames` and `frame`'s wording go with phases 2 and 3, where both tiles read them.)
2. **The plot as a component** (seam 4):
   - its views take a small interface and values;
   - the overlay is plain;
   - `SpecResultOverlay.make` and `AppState.resultOverlay` stay with the analyses;
   - `SpecAxisNames` (the axis's names, read by the toolbar, the plot's frame, the figure and the analyses)
     moves with the plot to `SpectrumCharts/`.
3. **Analyses off the viewer model** (seams 3, 5, 6):
   - `selectedBand`, `runSpectralUnit`, `inRunUnit` and `getReadyPresented` leave it;
   - the analyses take "the workspace" as one value, not `appState.specViewer`;
   - a source's facts' wording (the medium's, the frame's) is the workspace's, read by both tiles.
   - (`DetailPane` goes with phase 4: opening and closing a project set it. `SetSpectrumFactsTool` goes
     with phase 7: Remote Analysis's remedies will name its own twin, D3.)
4. **Projects off the viewer model** (seams 1, 2, 8):
   - the change hook;
   - `ProjectSession`;
   - the gating of opens read from the session, not the model;
   - the side pane's choice (`DetailPane`) and New Project's flag, to `RemoteAnalysisModel`.
   - **Design (2026-11-17), before the code:**
     - **`SpecProjectSession`** (Remote Analysis side, `@Observable`): the store (`projects`), the
       workspace it watches, and what the viewer model held of a project: `projectMissing`,
       `pendingAdd`, `deletionAsked`, `fileDeletionAsked`, `assistantNote`, `trashFile`,
       `projectSourceIDs`, the save task and the loading flag. The viewer model's extensions `+Projects`,
       `+Membership` (all but `isOpen`) and `+FileDeletion` become the session's. Names are kept, so a
       call site changes its receiver only, never its words.
     - **The hook:** the workspace's `didSet`s call one `changed` closure, which knows no project. The
       session sets it to save; the workspace's `init(projects:)` goes.
     - **The pane:** `RemoteAnalysisModel` holds `detailPane`, `newProjectPresented` and the session; the
       session reaches its tile weakly to show the project pane, as opening an empty project does today.
     - **`AppState.projectSession`** is the one place the app finds the session. `remoteAnalysis` is made
       lazily, over `specViewer`, until phase 5 gives it its own workspace.
     - **Routes (seam 8)** ask the session whether a project is open. The viewer's root decides its
       layout from what is open and the session.
     - **Tests** build a `RemoteAnalysisModel` over a workspace and a store where they built the viewer
       with a store: a change of address, not of expectation.
5. **The tile.**
   - Make room (ContentView, AppState).
   - `AppMode.remoteAnalysis`, locked (D7); the landing rows and the Go menu (D6); its root view built
     from the shared pieces, with its own workspace; the controls' ids renamed (D4).
   - Analyses, projects and presentations pointed at it.
   - Spec Viewer's root loses the panes, sheets and project UI; routing into the viewer stops asking.
   - QA handout for plan 69 (see QA).
   - **Decided with the person (2026-11-17), before the code:**
     - **A file reaches a project from Spec Viewer.** "Open in Spec Viewer", from any screen, opens the
       file there and never asks.
       - The selected source has **Add to Project**: a button in its pane and an item in its row's
         menu, shown only when signed in, since Remote Analysis is locked.
       - It adds to the open project. With none open, it lists the projects to open with it, and **New
         Project with It…**.
       - The project opens in Remote Analysis, holding the file.
       - Assistants already do the same with `add_to_project` (by `path`), `open_project` and
         `create_project`. The button and the tool share one implementation.
     - **Remote Analysis's Add Source:**
       - From This Mac… adds at once, as now.
       - From Research and From Storage take the person there. The file opens in Spec Viewer to be
         looked at, and Add to Project adds it.
     - **Delete…** of a source's file was only ever offered in a project, so it stays in Remote
       Analysis. Spec Viewer's rows keep Close and Show in Finder. (The person said either was fine;
       adding Delete… to Spec Viewer would be a new feature.)
     - **The view tools come with the tile, not in phase 7.** The tile's band, source and pane are its
       own, so an assistant needs `get_analysis_view`, `set_analysis_view` and `get_analysis_image` the
       day it exists. They are twins over one implementation taking a workspace. `set_spec_view` and
       `get_spec_view` lose `panel` and `analysesPart` to them.
     - **Ids:** in Remote Analysis's screen, the shared pieces get the prefix `analysis`. The
       analyses' and projects' own ids go `spec.analyses.X` → `analysis.X`, `spec.project…` →
       `analysis.project…`, `spec.newProject…` → `analysis.newProject…`, and `spec.canfar`,
       `spec.added.…`, `spec.removed.…` and `spec.removeMacCopy` → `analysis.…`.
       `spec.analyses.newProject` → `analysis.inspector.newProject`, apart from the empty state's.
     - Steps, compiled between, committed once green: make room → the mode, tile, rows and Go menu → the
       tile's own workspace → the shared pieces and the two roots → ids → presentations and routing →
       Add to Project → the view twins → tests → handout 71.
6. **The folders.**
   - `Verbinal/RemoteAnalysis/…`, `Verbinal/SpecWorkspace/`, `Verbinal/SpectrumCharts/`.
   - project.yml, with the iOS excludes; the Python resource and its tests; `xcodegen generate`.
   - The recipes run once on CANFAR from their new place.
7. **The tools** (seam 7, D3):
   - registration split by tile, each in its own `MCP/` folder;
   - the `analysis` area; Remote Analysis's view twins over the one workspace implementation;
   - `open_spectrum`'s project and product arguments to `add_to_project`;
   - `navigate_to`, `list_apps`, `get_current_view`;
   - screens and presentations named for their tile.
   - **Design (2026-11-17), before the code:**
     - **The move.** The analyses' and the projects' 11 tool files go to `RemoteAnalysis/MCP/`. A
       `makeRemoteAnalysisTools()` and `makeRemoteAnalysisAppliers` beside Spec Viewer's are gathered
       by the app's registry, as each tile's are. Their area becomes `analysis`, the analyses' own tools
       too, so `list_apps` and `describe_app app:` list them under Remote Analysis by themselves.
     - **What phase 5 left an assistant short of** on Remote Analysis's screen, where the person has it:
       a source's values, its marks (the plot's menu, the Marks list) and Export. Before the split, the
       one workspace made these reachable. They come back as twins over one implementation taking a
       `WorkspaceScreen`, as the view twins do: `get_analysis_spectrum`,
       `annotate_analysis_spectrum`, `list_analysis_spectrum_annotations`,
       `export_analysis_spectrum`.
       - The export twin is a proposal of its own kind, applied by the one applier over its screen.
         The person's permission is by change kind, files on this Mac, which covers both (built so: the
         draft had one proposal kind with the screen in its payload).
       - The shared mark tools already take a source's file as `target`.
       - Remote Analysis has no Close: Remove from Project is `remove_from_project`. So there is no
         close twin.
     - **Into a project from Spec Viewer, by the tool the button is:** `add_to_project` takes `source`
       (a source open in Spec Viewer, with what was said of it and its choice), the Add to Project
       button's own path through `AppState.addToProject`. It also takes `run` and `product`, Open as a
       Source (D5). `open_spectrum` loses `addToProject`, `run` and `product`: it opens to look,
       naming no project and no run.
     - **The snapshot names no pane:** `get_analysis_view`'s panes are the twin's own, laid beside the
       one view's answer, and the image twin hands the overlay in. The registration and the snapshot
       leave the boundary list.
     - `get_current_view`'s list of modes is made from `AppMode`, so it names Remote Analysis and
       stays whole. Screens (`AppMode.key`) and presentations (phase 5) are named for their tile
       already.
8. **The words:**
   - the manual (en, fr): chapter 17 split in two; COVERAGE.md; mkdocs;
   - the parity document;
   - the 7 strings, with their French;
   - READMEs.
   - The boundary allowlist is empty.

## Who moves the code, and how

- **Move, do not rewrite.** A function keeps its body; what changes is where it lives and what it is handed.
  A behaviour change found on the way is reported, not made.
- **One phase at a time, one working tree**, reviewed and gated before the next. Whether a phase is moved by
  the chief or by agents is the person's call per phase. On 2026-11-17 the person said: not by agents for
  now.
- **Tests stay as they are** unless a moved name forces a mechanical change; an expectation is never bent.
  New tests only where a seam gets an interface.
- **The gates, every one, no warning**, before a phase is called done.
  - `xcodegen generate` for a new or moved file.
  - Never touch `Localizable.xcstrings` beyond keys the phase needs.
  - Commit on the person's word.

## QA

Live checks are not the developer's (the person, 2026-11-17): the person's QA agents run them from a
handout.

- **[QA handout 70](./70-qa-spec-analyses.md)** is the baseline. It covers today's analyses, plan 68's
  fixes and the 2026-11-14 report's items, on the person's storage project 16293-2422. Its results are
  wanted *before* phase 5, so the split is checked against a known-good pass.
- **Handout 71**, written with phase 5:
  - handout 70's parts A–E, run in Remote Analysis;
  - Spec Viewer's own cases (open from each route, units, velocity axes, marks, smoothing, export), with no
    project or analysis anywhere in it;
  - the tile itself: locked signed out, the landing rows (D6), the Go menu, `navigate_to`, `list_apps`;
  - kept data still reading: a project made before the split opens with its runs.
- **Handout 72**, with phases 7–8: the tools by tile (D3), the manual's chapters, French.

## Status

- **2026-11-15.** D1, D2 decided. The inside mapped.
- **2026-11-17.** D3–D7 and the shared chart module decided (D4: rename to `analysis.*`; D6: responsive
  rows, down to two columns). The outward map finished by hand: the agent stopped on usage limits and left notes, which
  were checked here. Draft reviewed; D6 and D7 added; QA moved to handouts (70 written). Nothing moved in
  the code.
- **2026-11-17, phase 0 done:** `ArchitectureBoundaryTests` — 14 viewer files name analyses or projects
  today, listed name by name; shown failing both ways (a name taken off, a name no longer said). The
  area split is phase 7's.
- **2026-11-17, phase 1 done:**
  - `NumberText.said` (app helper) replaces `AnalysisTools.number`;
  - the kit's `SourceKind`, which `AnalysisDescriptor.DataKind` aliases, so stored values and the
    descriptors are unchanged;
  - the kit's tests read the recipes through `RecipesFolder`.
  - Two viewer files came off the boundary list (`SpecItems`, `SpecSourceKeys`) and a third lost a name
    (`SpecItemViews`' `AnalysisTools`), so 12 remain. (Said "three … 11" at first, and in the commit:
    corrected here.)
  - The axis names and the frame's wording moved to phases 2 and 3: their shared home is made there.
  - Gates: kit 589 + 74; app 2750, the 50 on-screen tests that skipped on a locked screen rerun and
    passing; iOS builds.
- **2026-11-17, phase 2 done:** `Verbinal/SpectrumCharts/`, the chart both tiles show.
  - **The interface, `SpectrumChartModel`:** `display`, `plotTool` (`SpecPlotTool`), `selectedSpectrum`
    and `refreshPlot()`. The axis and the view follow from these in one extension: the units shown and
    their choices, the full range, the unit setters, zoom, pan, fit, show, centre, the line overlay and a
    velocity from a mark. The viewer model lost 167 lines and conforms.
  - **Moved with history:** the plot, overview, brush, frame, toolbar, figure, `SpecDisplay` and
    `SpecPlotData`, the line overlay, the marks' filter and spans, and the axis names.
  - **The views are generic over the interface** and take their screen's id prefix (`idPrefix`). Spec
    Viewer passes "spec", so every id is as it was; Remote Analysis will pass "analysis" (D4).
  - **The overlay is plain**, `SpecPlotOverlay`. Making one from a run, and `AppState.resultOverlay`,
    are the analyses' (`Analyses/AnalysisResultOverlay.swift`).
  - **The figure's factory is the viewer's** (`SpecFigure+Make.swift`, from the viewer's source and the
    export's region); it goes to the workspace in phase 3.
  - **Guardrail:** `testTheChartNamesNoTileAndNoAnalysis`: the chart names no tile model, no
    `AppState`, no source of a tile's list, no `"spec.` id and no analysis or project, with no
    allowlist. Shown failing on a planted line.
  - Nine viewer files remain on the boundary list (said "eight" at first, and in the commit: corrected
    here). `SpectrumCharts/**` is excluded from iOS.
  - Gates: app 2751 (one skipped, as always); iOS builds; the kit unchanged since phase 1.
- **2026-11-17, phase 3:** the analyses off the viewer model.
  - **`AppState.analysisWorkspace`** is the one place the analyses find their workspace: Spec Viewer's
    now, Remote Analysis's own from phase 5. 32 lines that reached `specViewer` go through it. Left as
    they are: `specViewer.projects` (phase 4), `detailPane` and `newProjectPresented` (phase 4), and
    `navigateTo(.specViewer)` (phase 5).
  - **The run's band and unit** (`selectedBand`, `runSpectralUnit`, `inRunUnit`) are the analyses'
    reading of the axis: an extension on the analysis side (`Analyses/AnalysisWorkspace.swift`).
  - **`RemoteAnalysisModel`** (on `AppState` as `remoteAnalysis`) is the tile's own state as it leaves
    the viewer model. It holds the Get Ready flag now; it gains the pane and New Project in phase 4,
    and its workspace in phase 5.
  - **`Verbinal/SpecWorkspace/`** begins with a source's wording (`Spectrum1D.Medium.said`,
    `SourceFacts.Frame.said`), out of the Source pane's views. It is excluded from iOS.
  - **Boundary list:** the viewer model came off two names (`AnalysisBand`, `getReadyPresented`). The
    root view gained one, `remoteAnalysis`: the Get Ready flag it already named, at its new address.
    It is commented in the list and leaves in phase 5 with the root's analysis panes.
  - Gates: app 2751 (one skipped, as always); iOS builds; the kit unchanged.
- **2026-11-17, phase 4:** projects off the viewer model, as designed above.
  - **`SpecProjectSession`** holds the store and what the viewer model held of a project. The viewer
    model's `+Projects`, `+Membership` and `+FileDeletion` are the session's
    (`SpecProjectSession+…swift`), reaching the workspace by `workspace.`. `isOpen` stays the
    workspace's, as a query of what is open.
  - **The viewer model names no project now:** its five `didSet`s call `changed`, which the session
    sets. It lost 22 lines of project state and its `projects:` argument.
  - **`RemoteAnalysisModel`** holds the session, `detailPane` and `newProjectPresented`. It is made
    lazily on `AppState` over `specViewer`; `AppState.projectSession` is the one way to it.
  - **What took the viewer for a project takes the session:** the project views, the project tools, the
    root's sheets and dialogs, and the routes from other screens.
  - **Analysis functions that read the open project's runs take the store as an argument**
    (`fromRuns`, `suggestingRun`, `suggestFromRuns`, `suggestionKey`, `missing`). Each now says what it
    uses.
  - **Tests:** receivers changed, never an expectation. Tests that built the viewer with a store build
    a `RemoteAnalysisModel` over it. `SpecProjectMembershipTests` was rewritten test by test, as it
    mixes the app's viewer with its own.
  - **Boundary list:** the viewer model is off it; eight files remain. Four of them name the new
    addresses of what they already named (`projectSession`, `remoteAnalysis`, `RemoteAnalysisModel`,
    `SpecProjectSession`), each commented with the phase it leaves in (5: the root and routing; 7: the
    tools).
  - **For phase 5:** a file's Delete… also works with no project open (it closes the source). Whether
    Spec Viewer keeps it, without the "other projects" note, is a question for that phase.
  - Gates: app 2751 (one skipped, as always); iOS builds; the kit unchanged.
- **2026-11-17, phase 5 done:** Remote Analysis, its own tile.
  - **The tile:**
    - `AppMode.remoteAnalysis`, locked; `AppMode.toolbarTitle`, which makes ContentView room (661 lines,
      its ceiling lowered).
    - The landing rows as data (`LandingView.rows`, `columnCount`: 5 down to 2, each row its own
      grid); the Go menu; `navigate_to`.
  - **Its own workspace:** `RemoteAnalysisModel` makes one, named for its tools' refusals
    (`SpecViewerModel.Names`). `analysisWorkspace` and the project session are over it, so Spec
    Viewer's workspace is in no project.
  - **Two roots from shared panes:**
    - `SpecWorkspace/Views/SpecWorkspacePanes.swift`: the sources list, plot pane, source pane, problem
      banner and opening.
    - `SpecViewerRootView<SourceAction>` is a viewer. `RemoteAnalysisRootView` and its sheets
      (`RemoteAnalysisSheets`) hold the project bar, the panes and every project and analysis dialog.
    - `controlIDPrefix` in the environment gives each screen its ids. D4's renames are made.
  - **Add to Project** (`AddToProjectMenu`, given to Spec Viewer by ContentView) and
    `AppState.addToProject(SpecSourceFile)`: the file, what was said of it and its choice, the one
    implementation of the button, `add_to_project`, `open_spectrum`'s `addToProject` and Open as a
    Source (D5).
  - **Routing never asks:** "Open in Spec Viewer", the Cube Viewer's spectrum and an assistant's open
    go to Spec Viewer plainly. `close_spectrum` no longer refuses in a project.
  - **The twins** (area `analysis`, `RemoteAnalysis/MCP/`): `get_analysis_view`, `set_analysis_view`,
    `get_analysis_image` and `set_analysis_source_facts`, over `WorkspaceScreen`. Remedies name the
    facts twin. `set_spec_view` and `get_spec_view` lose the panes, and their schema takes the twin's
    from outside.
  - **Messages** name the screen they are of: the analyses' and the projects' say Remote Analysis and
    its tools.
  - **Strings:** 15 added with their French, 2 no longer said removed, and "refused, no reason given"
    from the QA fix added too. COVERAGE has a row for the screen and for the Go menu; chapter 17
    has a note in both languages (its split is phase 8's).
  - **Boundary list:** six files remain (from eight). Spec Viewer's root and the Cube Viewer's route
    name nothing of either now. The registration of the twins and `open_spectrum`'s `addToProject`
    wording are commented, until phase 7.
  - **Tests:** receivers moved to Remote Analysis's workspace and tools, never an expectation. The
    decided changes have new expectations, each test saying "Changed by plan 69":
    - opening from another screen never asks (`SpecProjectMembershipTests`,
      `SpecProjectOnScreenTests`);
    - Open as a Source adds at once (`SpecRunProductTests`);
    - `open_spectrum` opens to look at, `addToProject` also adds;
    - `close_spectrum` leaves the project;
    - opening a project shows Remote Analysis;
    - the create proposal names Remote Analysis.
    - `SpecTargetSizeTests` checks each screen apart; `SourceKeyToolsTests` holds each screen's tools to
      the one rule. On-screen project tests host `RemoteAnalysisRootView` itself, as Remote Compute's do.
  - **Seen once, not explained:** while two analysis tests named a source open only in Spec Viewer,
    their refusal surfaced as Cocoa error 260 on `…/AgentSessions/` (the test run's support folder)
    instead. Gone once the tests were addressed; nothing in the analysis tools lets a log write fail a
    call. To look into if it is seen again.
  - **Gates:** app 2753 (one skipped, as always), with the on-screen tests run on an unlocked screen;
    iOS builds; the manual covers the app; the kit unchanged.
  - **QA:** [handout 71](./71-qa-remote-analysis.md).
- **2026-11-17, phase 6 done:** the folders, every file moved with `git mv`, no line of code changed.
  - **`Verbinal/RemoteAnalysis/`:** `Analyses/` (the Swift), `Projects/`, `ViewModels/`
    (`RemoteAnalysisModel`), and `Resources/verbinal_analysis/` with `tests/` beside it as before, so
    the tests find the package by the same relative path. The package's README is the tile's, with
    its folders on top.
  - **`Verbinal/SpecWorkspace/`:** what both screens use. That is the workspace (`SpecViewerModel` and
    its extensions, the marks' actions), the sources' models, and the source pane's views, which the
    shared panes are made of (detail, facts, marks, the SED, export and the figure's factory).
  - **`Verbinal/SpecViewer/`** keeps its root view, the Cube Viewer's route and its `MCP/` (the
    analyses' and the projects' tools leave in phase 7). Its README says so.
  - **Paths:** project.yml (the package's folder resource and the excludes), the kit's
    `RecipesFolder`, one app test's fixture, and the boundary test. The boundary test's "analysis side
    in Spec Viewer's folder" is down to the tools.
  - **The recipes from their new place:**
    - the app bundles `verbinal_analysis` from it (`AnalysisPackageBundleTests`);
    - the kit's tests read the recipes, their requirements and fixtures there, and none skipped;
    - every Python file is a rename, byte for byte.
    - The run on CANFAR waits for Verbinal: the person's QA has it, and this session's connection to
      it is down. Handout 72 runs the analyses from this build.
  - The workspace class keeps its name, `SpecViewerModel`: renaming it is 96 uses in 49 files, for
    the person to decide.
  - Gates: app 2753 (one skipped, as always); kit 591 (one skipped, as always) + 74; iOS builds; the
    manual covers the app.
- **2026-11-17, phase 7 done:** the tools, as designed above.
  - **7a, the move (`7aa1563e`):**
    - the 11 tool files are in `RemoteAnalysis/MCP/`, gathered by `makeRemoteAnalysisTools` and its
      appliers;
    - the area is `analysis`;
    - `add_to_project` takes `source` and `run` (with `product`);
    - `open_spectrum` opens to look.
  - **7b, the twins:**
    - `get_analysis_spectrum`, `annotate_analysis_spectrum`, `list_analysis_spectrum_annotations` and
      `export_analysis_spectrum`, over the one implementation each takes a screen with.
    - The shared mark tools work on the screen that shows a spectrum's file, the one on show first:
      picking out a mark centres that screen and shows it.
  - **The panes are the twin's own:**
    - `WorkspaceScreen` is the workspace and the mode, nothing of Remote Analysis's. It moved beside the
      shared implementation, in Spec Viewer's `MCP/`, which Remote Analysis's twins call.
    - The one set implementation takes what a screen has beyond its workspace as a checked change
      (`ScreenChange`). Remote Analysis's twin checks its panes, applies them with the rest and puts
      them back with it.
    - `get_analysis_view` and `set_analysis_view` answer the one view with `panel` and `analysesPart`
      beside it, at the top: they were in `display` until now.
    - The picture takes its overlay from its caller.
  - **An argument a set tool's schema does not have is refused** (`NamedArgs`), as a value it does not
    have is, rather than doing the rest. So `set_spec_view` refuses `panel` as an argument it does not
    take, and no longer names its twin: naming it was the coupling this phase removed. The phase 5
    test of that wording changed, marked. *(Corrected 2026-11-18: the router refuses such an argument
    for every tool already (plan 30 S), before the tool runs, so `NamedArgs` never answered an
    assistant. It is gone; see the QA report's status below.)*
  - **Refusals name their screen and its tools:** "No spectrum is open in Remote Analysis", "mark the
    line first (annotate_analysis_spectrum)", "a velocity axis (get_analysis_view's velocityAxes)".
  - **`get_current_view`** lists the modes from `AppMode`, so Remote Analysis, Remote Compute and
    Workflows are named. `list_apps` and `describe_app app:` read the catalogue, so they list the
    `analysis` area by themselves.
  - **Boundary list:** two files, each with one word, "analyses", in a sentence: open_spectrum's and
    get_spectrum's descriptions and the image pane's string. Their wording is phase 8's.
  - **Left as it is, for the person:** the shared implementation and the names both tiles use keep
    their Spec Viewer names and folder: `SpecViewerModel`, `SpecViewerTools`' argument types and
    schemas, the make functions in `SpecViewer/MCP/`. Moving them to `SpecWorkspace/` under workspace
    names is a rename of 124 uses (`SpecViewerModel` 96,
    `SpecViewerTools` 28).
  - **Parity document:** the rows for Add to Project, Open as a Source, the panes and the twins.
  - **Tests:** `AnalysisViewTwinsTests` (values, marks, panes, export on Remote Analysis's own
    workspace); `SourceKeyToolsTests` holds the new twins to the one rule.
  - **Gates:** app 2756, none failing, no warning; iOS builds; the manual covers the app; the kit
    unchanged since phase 6. **The 57 on-screen tests skipped:** the screen locked during the run,
    and they skipped again when rerun. None of them calls a tool this phase changed, and no view
    changed. They are to run on an unlocked screen before phase 8 is called done.
- **2026-11-17, phase 8:** the words.
  - **The manual, in English and French:**
    - chapter 17 is Spec Viewer, a viewer: opening, sources, what was read, what the file does not say,
      a new **Into a project** (Add to Project), the plot, lines, marks, export;
    - chapter 18, new, is Remote Analysis: its screen, projects, its sources (Add Source, Remove,
      Delete…), the analyses, and the generated table, which the kit's test now reads there;
    - the contents and mkdocs list both;
    - Home's tile table has Remote Analysis and Spec Viewer, in D6's rows, and says how the rows wrap;
    - COVERAGE points `remoteAnalysis` and the parity document's new area at chapter 18.
  - **The parity document:** Remote Analysis has its own section, with the projects' and the analyses'
    rows. Rows the split made untrue are corrected: the start screen's project items, `close_spectrum`
    in a project, and Spec Viewer's Open….
  - **Strings, with their French:**
    - The seven that gave the analyses to Spec Viewer now say Remote Analysis, or CANFAR.
    - "Sign in to run Spec Viewer's analyses on CANFAR." became the Inspector's own, "Sign in to run
      CANFAR analyses."
    - The image pane's text no longer names a screen or the analyses.
    - The export's refusal says "No spectrum is selected".
    - Phase 5's French said "Spec Viewer" for the Visionneuse Spec in two places: corrected.
  - **`open_spectrum` refuses an argument it does not take** (`NamedArgs`, as the set tools do). An
    assistant that still sends `addToProject` is told so, rather than told it opened, with nothing
    added. *(Corrected 2026-11-18: the router's refusal, as above.)*
  - **The boundary list is empty:** no viewer file names an analysis or a project. The last two words
    were in Spec Viewer's tool descriptions; they are reworded.
  - **READMEs:** Spec Viewer's, Remote Analysis's and the workspace's say where each tool and piece is.
  - **QA:** [handout 72](./72-qa-remote-analysis-tools.md), for the tools by tile, `add_to_project`, the
    twins, the panes, the recipes from their new place, and the words.
  - **Left, for the person:**
    - the manual's Home picture shows the tiles before D6;
    - an ECSV that Remote Analysis exports says `written_by: Verbinal Spec Viewer`. It is written data,
      so it is left as it is;
    - the workspace's names (`SpecViewerModel`, `SpecViewerTools`), as phase 7 says.
  - **Gates:**
    - app 2756, none failing, no warning; kit 591 + 74; iOS builds; the manual covers the app.
    - The 77 on-screen tests skipped again: the screen is still locked. None calls a tool or shows a
      string these phases changed. They are to run on an unlocked screen, which closes plan 69.
- **2026-11-18, the landing's rows, after the person saw them:**
  - At about 885 points, a row of five broke into four and one, Search alone on its line, "not a nice
    layout".
  - Now a row keeps its five across at any Mac window's width, the tiles narrowing from 200 to 150
    points; the title may shrink to four fifths for a long word.
  - Only where five cannot fit (an iPhone, a narrow iPad) does a row wrap, into even, centred lines:
    three and two, never four and one.
  - The rows stand a little further apart than a row's lines.
  - `LandingLayoutTests` holds this. It was seen rendered at 885, 1200 and 420 points before the
    commit.
  - Gates: app 2759, one skipped (as always), **the on-screen tests run on an unlocked screen and all
    passing**; iOS builds. Plan 69 is closed.
- **2026-11-18, the landing as a flex box (the person: "you squeezed them but I want a responsive wrap
  like flex… default 4 tiles in a row, … three … then two"):**
  - The tiles keep their full size and flow in order as a wrapping flex box does: four to a line, three
    in a narrower window, then two.
  - The default twelve make three full lines; with the AI Guide tile, the thirteenth is centred on a
    line of its own.
  - The squeezing and the even wrap of the commit before are gone. `LandingLayoutTests` holds the flow,
    and it was seen rendered at 885 and 700 points.
  - Then (the person: "I cannot make the viewport smaller… always just 4 tiles"): the window's minimum of
    900 points held four. The minimum now follows the screen on show (`MainWindowSize`,
    `mainWindowMinimum`): Home's is two tiles' width, 460 points; every other screen keeps 900, and
    leaving a narrow Home widens the window to it. A real window was driven through it: 460 on Home,
    900 on Search.
- **2026-11-18, handout 71's report** (`qa-remote-analysis-2026-11-18.txt`, run on the phase 5 build):
  - **An ambiguous key on Remote Analysis said Spec Viewer.** The kit's `SourceKey.Problem.english` was
    fixed text. It is now `english(in:)` the screen, and the workspace passes its own, as it already did
    for a key that names nothing. `SourceKeyToolsTests` holds the twin's sentence.
  - **`set_spec_view` with `panel` answered with the router's schema refusal, not `NamedArgs`.** The
    router refuses an argument a tool's schema lacks, for every tool (plan 30 S), before the tool
    runs. `NamedArgs` repeated that, and never answered an assistant: it is removed.
    - The router's sentence now says where to look, right after the name and before the long list a
      log cuts: `unknown argument(s) ["panel"] (list_apps says which tool takes what); it takes […]`.
    - The three refusal tests call through the router (`RoutedCall`), as an assistant's call goes.
  - **Descriptions and texts that still gave the projects and analyses to Spec Viewer:**
    - `check_analysis`'s remedies are `set_analysis_source_facts`, then the analysis;
    - `create_project`, `list_projects`, `open_project`, `close_project`, the copy and removal tools,
      `list_analyses`, `list_analysis_runs`, `get_analysis_run`, the export and delete tools,
      `get_analysis_code` and `set_analysis_form` say Remote Analysis;
    - so do a run's refusals ("not open in Remote Analysis", "the unit Remote Analysis shows"), the
      change log's project entries, and the comments.
    - `set_spectrum_facts` says a fact goes with the file into a project, rather than that it is kept
      with one.
  - **The Addons tile is named for hints** (`home.addons`); `EveryScreenNamedTests` holds it with
    Remote Analysis's and Spec Viewer's tiles.
  - Left as the report says: Add to Project's menu waits for the person, as any menu does
    (`add_to_project` is its twin); the Go menu is the Mac's menu bar; and the clipped third row was
    the old layout.
- **2026-11-18, handout 72's report** (`qa-remote-analysis-tools-2026-11-18.txt`, on `2e2ea372`): the
  morning's two fixes held.
  - **`add_to_project` `run` added a storage product a second time.** Each read from storage is a new
    copy on the Mac (`storageCopy`), and the workspace knew a file open by its URL alone, so the second
    copy was not "open".
    - The workspace now knows a file by its URL or its identity (`item(at:)`, `item(identified:)`):
      every copy of one storage file is that file, `vos:` its path. `isOpen` and `openItem` use it, and
      so does `addToProject`'s "in the project already".
    - `openProduct` looks for the product by its identity before reading it: one there is selected,
      and the product is not read again. The run's record still is (`runProduct`, `projects.run(id:)`),
      as for every call naming a run: that is how it learns what the run kept. *(Corrected after
      the rerun: handout 72 B3 had said the second call reads nothing.)*
    - The `vos:` spelling is in one place, `FileOrigins.storageIdentity` and `storagePath`.
    - A project that already holds two entries for one file shows them as one.
    - `SpecRunProductTests` holds it, counting storage reads.
  - **C3: a storage product's `file` is Verbinal's own copy,** which `open_spectrum` refuses. The refusal
    now names the call that opens that file: `open_vospace_file` with the path in storage and `viewer`
    `"spec"`, ahead of the path a log cuts. Handout 72 B3 and C3 say how to check both.
- **2026-11-18, night, B3 and C3 again on `6ff41f3d`** (the same report file, rewritten): both hold.
  The product was not read again and was one source; the C3 mark showed in Spec Viewer once the file
  was opened by `open_vospace_file`. B3's sentence was mine and wrong (the run record is read); it is
  corrected. The call's timing counted two HTTP 200s where the log names one download: a storage
  project's file is looked for in its folder's listing before it is read (`StorageProjectPlace.readFile`),
  and a listing is not a change the log names. B3 says so.
- **2026-11-18, found reading that report: every download from storage shared one name.**
  `VOSpaceBrowserService.download` put each file in the temporary folder under its bare name, removing
  any file there by that name. A copy a viewer had open (Storage's Open, `open_vospace_file`) was replaced
  by the next download of a file with its name, from another folder; deleted by a project's or the sync's
  read, which removes its copy once read; and its `vos:` identity moved to the other file, so a mark made
  after went with that one. Two reads at once could read each other's bytes. Each download now has a
  folder of its own and keeps its name; `discard` removes a read copy with its folder.
  `VOSpaceDownloadPlaceTests` holds both.
- **2026-11-18, `FileOrigins` let go of copies no longer here.** It kept every storage copy's path with
  its `vos:` identity, on disk, and never dropped one: one entry for each read, every project opened
  adding one a member. A copy gone (the system clears temporary files) is let go at the next launch;
  marks and bookmarks keep the identity, not the path. `FileOriginsTests`.
- **2026-11-18, late, handout 72 on `e09220a5`** (`qa-remote-analysis-tools-2026-11-18-e09220a5.txt`): part I
  passes (two files of one name, two sources, each its own values and marks).
  - **B4: `product` alone and `file` alone heard "Give one of…".** `addRefusal` counted the ways first;
    `product` and `file` are not ways, so their own sentences never ran. Each argument without the one
    it goes with is now said first. `ProjectMemberToolsTests` holds every pair.
  - **A mark's `vos:` identity as `target` answered "no mark m1 here".** The target was read as a path
    relative to the working folder. The mark tools now take the identity a view gives a file that is
    open, and say "No file … is open in …" for one that is not. `AnalysisViewTwinsTests`.
