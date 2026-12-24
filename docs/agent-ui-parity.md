# Agent ↔ UI parity matrix

Goal: every user-facing interaction in Verbinal has an agent-tool
equivalent, so an MCP agent can do 100% of what the user can do by
clicking. This matrix is the audit trail: interaction → tool, plus the
short list of interactions that are *intentionally* not exposed and why.

Guardrail: `AgentToolCatalogParityTests` cross-checks the live tool
registry against `AIGuideCatalog` in both directions on every test run.
When you add a UI interaction, add the tool, the catalog entry, and a
row here.

Legend: **live** = view-state tool, applied immediately with a `.live`
activity entry; **write** = proposal-gated (auto-apply or strip);
**standing** = proposal-gated and never auto-applied — it changes what
every later agent is told; **read** = pure data.

## Finding your way (tool map)

| Need | Tool | Kind |
|---|---|---|
| The app's areas and how many tools each has | `list_apps` | read |
| One area's tools, one line each | `describe_app` `app` | read |
| A tool by what it does | `search_tools` | read |
| One tool's description and full schema | `man` | read |
| Copy text, or an observation's details | `copy_to_clipboard` | live |
| Everything on screen — every control, list entry, text; what is scrolled away | `list_ui_targets` (`kind`, `includeScrolled`, `contains`, `window`) | read |
| The ✓ on an open menu's chosen item (a unit, a smoothing, a line list) | `list_ui_targets` / `open_ui` `inside`: `checked: true` | read |
| Point at a control, with a message (scrolled into view first) | `point_at_ui` | live |
| Several hints at once: rings, bubbles, a numbered tour, the window dimmed | `show_ui_hints` | live |
| Close a hint, or press Esc to close them all | `clear_ui_hints`; `hintsDismissed` in `list_events` | live |
| Click a list's entry to select it (a file, a downloaded observation, an image) | `select_ui` | live |
| Open or close a folded section, a hidden panel (⌘B file browser), a menu | `open_ui` / `close_ui` | live |
| See the window as the person does (any screen, sheet or Settings) | `capture_view` | read |
| Open Settings at a section / close it | `open_settings` / `close_settings` | live |

## Long work

| Need | Tool | Kind |
|---|---|---|
| Apply a pending change without waiting (only what auto-apply would) | `start_background_apply` | live |
| Follow a background apply, or an auto-apply still running at its deadline | `get_job_status` | read |

## Seeing the viewers

| Need | Tool | Kind |
|---|---|---|
| The FITS canvas as shown, with the map back to file pixels | `get_fits_image` | read |
| A table HDU's spectrum plot (an `_x1d`), or its columns | `get_fits_spectrum` | read |
| The cube's slice or volume as shown | `get_cube_image` | read |

## Search — form

| UI interaction | Tool | Kind |
|---|---|---|
| Read all constraint fields + resolver status + generated ADQL | `get_search_form` | read |
| Type into any constraint field (all 4 cards) | `set_search_form` | live |
| Data-train checkbox selections (cascade-clears downstream) | `set_search_form` arrays | live |
| Press Search (⌘↩) | `set_search_form` `execute: true` | live |
| Reset button | `reset_search_form` | live |
| Cancel beside the spinner | `cancel_search` (a waiting `run_search` reports `cancelled`) | live |
| Read data-train facet options (filtered by upstream) | `get_data_train_options` | read |
| Data-train refresh button | `refresh_data_train` | live |
| Target resolution (debounced typing) | automatic in `set_search_form` (immediate on execute) | — |
| Switch Search/Results/ADQL sub-tab | `select_search_tab` | live |

## Search — ADQL editor

| UI interaction | Tool | Kind |
|---|---|---|
| Edit raw ADQL | `set_adql_editor` | live |
| Generate from Form | `set_adql_editor` `generateFromForm` | live |
| Execute (⌘⇧↩) | `set_adql_editor` `execute` | live |
| Cancel beside the spinner | `cancel_search` | live |
| The archive's tables, columns and joins | `describe_tap_schema` | read |
| Check a query without running it | `validate_adql_query` | read |
| The publisher ID Execute adds, and the note under the query (plan 54) | `set_adql_editor` / `execute_adql_query` / `validate_adql_query` `identifier`; `search_observations` `identifier` | read |
| Join Plane (the note's fix) | `set_adql_editor` `adql` with `identifier.join` | live |
| Save Query | `save_query` (pre-existing) | write |

## Search — results table

| UI interaction | Tool | Kind |
|---|---|---|
| Read rows as the user sees them (sort+filter applied) | `get_search_results` | read |
| Each row's publisher ID; the note above results without one (plan 54) | `get_search_results` `publisherIDs` / `identifierColumn` / `publisherIDNote` | read |
| A row's preview (hover), links and metadata | `get_preview_image` / `get_data_links` / `get_observation_caom2` `row` (on the page) or `publisher_id` | read |
| Sort by column header | `set_results_view` sort fields | live |
| Per-column filter row (⌘F) | `set_results_view` `filters` | live |
| Pagination + page size (⌘[/⌘]) | `set_results_view` `page`/`rowsPerPage` | live |
| Columns picker (show/hide/reset) | `set_results_view` `visibleColumns`/`resetColumnVisibility` | live |
| Per-column unit switch | `set_results_view` `columnUnits` | live |
| Quick-search cell links | `quick_search` | live |
| Double-click row → detail sheet | `open_observation_detail` (row id), `show_search_row_detail` (row on the page), `show_observation_detail` (publisher id) | live |
| Export menu (server-side CSV/TSV/VOTable) | `export_search_results` (pre-existing) | write |
| Export ▸ To Storage | `export_search_results` `uploadToVOSpace` / `vospacePath` / `keepLocal` (plan 36 2.11) | write |
| Detail sheet's Download | `download_observation` (pre-existing) | write |

## Search — side panel

| UI interaction | Tool | Kind |
|---|---|---|
| Recent Searches list / Load | `list_recent_searches`, `load_saved_search` (pre-existing) | read/live |
| Recent Searches rename | `rename_recent_search` | write |
| Recent Searches remove / Clear All | `remove_recent_search`, `clear_recent_searches` | write (destructive) |
| Saved Queries CRUD + Run | `list/get/save/update/delete_saved_query`, `load_saved_search` (pre-existing) | mixed |

## FITS viewer

| UI interaction | Tool | Kind |
|---|---|---|
| Empty screen: recently opened files | `list_recent_fits`, then `open_fits_file` | read |
| Open file / tabs / stretch / colormap / cuts / zoom / fit / north-up / goto / probe / bookmarks / close tab | pre-existing control batch (`open_fits_file`, `set_fits_view` incl. `tabIndex`, `fits_goto_coordinate`, `probe_fits_pixel`, `*_fits_bookmark`, `list_open_tabs`, `close_tab` — FITS or cube, by index — with `close_active_tab` as its alias) | mixed |
| HDU list selection | `select_hdu` | live |
| Auto cut button | `fits_auto_cut` | live |
| Blink (⌘⇧B) start | `start_blink` | live |
| Blink pause/resume, interval slider, A/B | `set_blink` | live |
| Blink stop (Esc) | `stop_blink` | live |
| Windows-shaped blink command / activate tab | `blink_fits_tabs`, `switch_fits_tab` | live |
| Link Crosshair / Sync Zoom toggles | `set_tab_sync` | live |
| Search Here (⌘⇧L) | `search_at_crosshair` | live |
| Export Figure sheet: region (whole image / view / around a mark), marks, style, PNG/PDF | `export_fits_figure` (`region` also box and sky) | write |
| Mark menu ▸ Export Figure Around Mark… | `export_fits_figure` `region: mark` | write |
| Select Area (beside Export Figure…) / ⌘-drag: a box opens Export Figure on it | arm it for the person: `set_fits_view` `selectArea`, read in `get_fits_view` `canvasTool` (`selectingArea` deprecated); export a box itself: `export_fits_figure` `region: box` | live / write |
| "Open as…" 2D vs 3D sheet (NAXIS≥3) | `choose_viewer`; `get_current_view.pendingViewerChoice` | live/read |
| Draw a mark (Marks panel ▸ Draw, click or drag the image) | `annotate_fits` | live |
| Move, resize (grip), rename (double-click, Edit Label), restyle (panel colour/bold/size/outline) | `update_annotation` | live |
| Delete a mark (menu, ⌫), Clear All | `remove_annotation`, `clear_annotations` | live |
| Pick out a mark (click, list row), Centre on Mark | `select_annotation` | live |
| Marks list and its filter | `list_fits_annotations` (the filter is presentation) | read |
| Copy Position | `copy_to_clipboard` with the position `list_fits_annotations` gives | live |
| Search Here on a mark | `run_search` with its position | live |
| Export Marks (DS9 / JSON, to a file) | `export_annotations` (returns the text) | read |

## Cube viewer

| UI interaction | Tool | Kind |
|---|---|---|
| Every side-panel control, playback, channel, camera, spectrum probe, figure export (with marks, PNG/PDF) | pre-existing (`set_cube_view`, `set_cube_camera`, `probe_cube_spectrum`, `export_cube_figure` `marks`/`format`) | mixed |
| Auto / 99.9% / Full Range window buttons | `set_cube_view` `autoWindow` (`auto`, `percentile`, `full`) | live |
| Recent cubes, spectrum inspector, channel profile, transfer curve | `list_recent_cubes`, `show_cube_spectrum`, `get_cube_channel_profile`, `set_cube_transfer` | read/live |
| Cube document tabs, as the bar shows them (`state`: opening, failed with why); ⌃⇥, ⌃⇧⇥, ⌘W, **All open files** | `switch_cube_tab`, `close_tab`, `list_open_tabs` | live/read |
| Draw a mark on the slice (Marks panel ▸ Draw) | `annotate_cube` | live |
| Move, resize, rename, restyle, move to another channel | `update_annotation` `viewer: cube` | live |
| Delete a mark, Clear All | `remove_annotation`, `clear_annotations` `viewer: cube` | live |
| Pick out a mark, Centre on Mark (goes to its channel) | `select_annotation` `viewer: cube` | live |
| Marks list | `list_cube_annotations` | read |
| Export Marks | `export_annotations` `viewer: cube` | read |

## Spec Viewer

| UI interaction | Tool | Kind |
|---|---|---|
| Open Spectrum…, a dropped file, a recent file | `open_spectrum` (`path` or `downloaded_observation_id`; `choice`) | live |
| Research ▸ Open In ▸ any of a record's files ▸ Spec Viewer | `open_spectrum` `downloaded_observation_id` + `file` | live |
| Search ▸ a spectrum's detail ▸ Open in Spec Viewer (finds the spectrum among the plane's files, keeps it in Research, opens it) | `find_spectrum_files` (read), then `download_observation` `file`, then `open_spectrum` `file` | read / write (proposal) / live |
| FITS Viewer ▸ a table's Open in Spec Viewer | `open_spectrum` `fromViewer: "fits"` | live |
| Cube Viewer ▸ spectrum probe ▸ Send to Spec Viewer | `open_spectrum` `fromViewer: "cube"` | live |
| Cube Viewer ▸ a circle's or box's menu ▸ Send Its Spectrum to Spec Viewer (its spaxels' mean) | `open_spectrum` `fromViewer: "cube"` + `mark` | live |
| The sources open, what was read, the display | `get_spec_view` | read |
| The Source pane's facts — Wavelengths (in air, in vacuum, or as the file says), Axis unit (when Verbinal guessed it), Frame (as observed, heliocentric, barycentric) — each with whose it is: from the file, taken, said by you, or said over the file (plan 59 M4) | `set_spectrum_facts` (`source`, `medium`, `spectralUnit`, `frame`, `magnitudes`; `"file"` gives the file's back); `get_spec_view` `sources[].facts` (each `name`, `value`, `origin`); `open_spectrum` takes the same four | live / read |
| Naming a source in any tool: its id or its start, a spectrum's index, its identity, its title or file name in any case — a key two sources share is refused naming both (plan 59 0.2) | every `source` and `sources` argument, by `SourceKey`'s one rule | — |
| See the plot as shown (units, ±1σ, marks, line lists, band) | `get_spec_image` (`maxPixels`) | read |
| Select a source; Spectrum (a file's other spectra) | `set_spec_view` `source`, `choice` | live |
| Spectral unit and Flux unit menus | `set_spec_view` `spectralUnit`, `fluxUnit` | live |
| Zoom, pan, the overview's window (drag, resize, draw a new one), Fit | `set_spec_view` `range`, `fit` | live |
| The toolbar's Zoom Out / Zoom In, View ▸ Zoom In ⌘+ / Zoom Out ⌘− / Zoom to Fit ⌥⌘0 | `set_spec_view` `zoom` (in, out), `fit` | live |
| ⌥-scroll the flux, Auto Flux | `set_spec_view` `fluxRange`, `autoFlux` | live |
| The drag tool: Move · Select Band · Mark Line | `set_spec_view` `tool` (move, band, line) | live |
| Smooth ▾ (None, Hanning, Boxcar 3/5/9, Gaussian FWHM 2/3/5/10 channels; plan 66 P3) | `set_spec_view` `smooth` (none, hanning, boxcar3…, gaussian2…); `get_spec_view` `display.smoothing`, `smoothed`; `get_spectrum` is as read | live |
| Lines ▾ (the lists, Wavelengths air or vacuum, Hide Lines) and the z field | `list_line_lists`; `set_spec_view` `lineLists`, `redshift`, `lineMedium` | read / live |
| Right-click a listed line ▸ Mark Hα Here | `annotate_spectrum` at its place (list_line_lists gives it), with its name | live |
| ⌘-drag a band (or Select Band), Clear Band | `set_spec_view` `band`, `clearBand` | live |
| ? How to Work the Plot | `open_ui` / `close_ui` "How to Work the Plot"; the gestures are in the manual | live |
| Export… ▸ Figure (whole, view, band, around a mark; PNG 2×, 4×, PDF) | `export_spectrum` `what: "figure"`, `region`, `mark`, `range`, `format`, `scale` | write (proposal) |
| Export… ▸ Data (ECSV, CSV; units shown or the file's) | `export_spectrum` `what: "data"`, `format`, `units` | write (proposal) |
| ±1σ | `set_spec_view` `showUncertainty` | live |
| Read the spectrum's values | `get_spectrum` (binned; `range`, `maxPoints`, `units`) | read |
| Close (a source's menu) | `close_spectrum` | live |
| ⌘-drag a band, then Mark Band; right-click ▸ Mark a Line Here | `annotate_spectrum` (`kind` line, band, callout, text; `x`, `to`, `unit`) | live |
| Mark Line tool, a click on the plot | `annotate_spectrum` `kind: "line"` | live |
| The Marks list: a mark's place and words, in order along the axis | `list_spectrum_annotations` | read |
| Filter marks… (words, kind, whose); In other sources | `list_spectrum_annotations` `query`, `kind`, `author`, `allSources`; `set_spec_view` `markFilter`, `clearMarkFilter` to show the person | read / live |
| The list's ‹ › (previous, next mark along the spectrum) | `set_spec_view` `stepMark` (next, previous) | live |
| Rename a mark, pick it out, its bin; right-click ▸ Remove | `update_annotation`, `select_annotation`, `remove_annotation`, `clear_annotations` with `viewer: "spec"` | live |
| ⌘Z / ⇧⌘Z on the person's marks | — the person's own: an assistant's changes are not on their undo stack; `remove_annotation` / `annotate_spectrum` change marks | — |

## Remote Analysis

Locked until the person signs in (plan 69). Its plot, lines, marks and Export are Spec Viewer's, on its own sources, through the twins in its rows below.

| UI interaction | Tool | Kind |
|---|---|---|
| The project bar: the project open, its title, where it is kept, saved | `list_projects` (`open`: `title`, `name` (its folder), `notes`, `created`, `location`, `rev`, `status`, `sources`, `missing`, `runs`; each project's `title`; `storage`, `storageNote`) | read |
| Remote Analysis's empty screen ▸ New Project…; Project menu ▸ New Project… (title; kept in CANFAR storage or on this Mac); its question Add what is open? — Add / Start Empty | `create_project` `name`, `place`, `addOpen` | write (proposal; kind by place) |
| Its empty screen ▸ Open Project ▾; Project menu ▸ Open Project ▸ a project (by title) | `open_project` `name`, `place` | live |
| Project menu ▸ Copy to CANFAR Storage… | `copy_project_to_storage` `name` | write (proposal, adds to storage) |
| Project menu ▸ Remove the Copy on This Mac…; the bar's Remove It… | `remove_project_from_mac` `name` (only a copy whose project is in storage) | write (proposal, a removal) |
| Project menu ▸ Close Project | `close_project` | live |
| Project menu ▸ Delete Project…; Project tab ▸ Delete Project… (what goes, what stays) | `delete_project` `name`, `place` (the summary says what goes) | write (proposal, a removal by place) |
| Add Source ▾ ▸ From This Mac… / From Research / From Storage; a file dropped on Remote Analysis | `add_to_project` `path` or `downloaded_observation_id` (+ `file`) | live; the bar says who added it |
| Spec Viewer's Add to Project (a source's pane and its row's menu, signed in) ▸ Add to “…”, Open Project with It, New Project with It… (plan 69) | `add_to_project` `source` (what was said of it and its choice go with it); `open_project`; `create_project` | live |
| A source's menu ▸ Delete… (who deletes it, the other projects that refer to it) — Move to Trash / Show in Research / Show in Storage | the person's: a file only this Mac has is never trashed by an assistant; Research's and Storage's own tools (`remove_research_file_from_mac`, `delete_vospace_node`) delete theirs | — |
| A source's menu ▸ Remove from Project (Undo) | `remove_from_project` `source` (`close_spectrum` is Spec Viewer's: it never takes a file out of a project) | live; the bar says who, with Put It Back |
| Not on This Mac ▸ Locate… / Remove from Project | `add_to_project` `missing` with the file; `remove_from_project` `source` (its name) | live |
| The bar's An assistant added / removed … — Remove from Project / Put It Back / OK | what the assistant did, said; its way back is the person's | — |
| Remote Analysis's side pane ▸ Project | `set_analysis_view` `panel: "project"` | live |
| Project tab ▸ Title, Notes (renamed when left; a title another project has refused) | `update_project` `title`, `notes` | write (proposal, notes and saved things) |
| Settings ▸ AI Compute ▸ Analyses: ready, blocked by what, or not checked; Packages (each one's version and where it came from; the known answers) | `get_compute_env` (`state`, `requirements`, `knownAnswers`, `analyses`) | read |
| Settings ▸ AI Compute ▸ Analyses ▸ Verify Now | `verify_compute_env` | write (proposal, uses the allocation) |
| Get Ready for Analyses ▸ 1 Image: the images suggested, ranked, the person's own always listed, each with what its package list lacks | `suggest_analysis_images` | read |
| Remote Analysis's side pane: Source · Analyses · Project; the Analyses pane's parts Analysis · Result · Runs (plan 59 3.1, plan 69) | `set_analysis_view` `panel` (`spectrum`, `analyses`, `project`), `analysesPart` (`analysis`, `result`, `runs`); `get_analysis_view` `panel`, `analysesPart` beside the view | live / read |
| Remote Analysis's plot, its values, its marks and its Export, as Spec Viewer's (plan 69 D3) | the twins `get_analysis_spectrum`, `annotate_analysis_spectrum`, `list_analysis_spectrum_annotations`, `export_analysis_spectrum`, `get_analysis_image`; the shared mark tools with `viewer: "spec"` and `target` the file | live / read / write (proposal) |
| The Inspector's Analyses list: each analysis, its engine, and whether it can run now and why not | `list_analyses` | read |
| The Inspector's Analyses list ▸ choosing one (its row; the list folds to it), Other Analyses… (the list open again) | `set_analysis_form` `analysis`, `listOpen` | live |
| The Inspector ▸ an analysis ▸ its form: typing a value (spectral ones in the unit shown, km/s too), the Band row (The whole spectrum / This band), ticking the sources | `set_analysis_form` `values` (a JSON value or the text typed; null its default), `band` (`whole`, `selected`), `sources`; with nothing, it answers the form — each value set, suggested (and from which run) or default, the cautions, what Run waits for, and `call`, what Run would send | live |
| A result's and a run's Change and Run Again (the run's sources, band and values back in the form) | `set_analysis_form` `fromRun`; `get_analysis_run` `call` makes it again at once | live |
| The Inspector ▸ an analysis ▸ the cautions above Run (no error column, air or vacuum not said…), each with its remedy buttons (plan 59 M2, M3) | `check_analysis` (`analysis` and the same arguments its tool takes: the same list in the same order, each remedy as `calls` — `set_spectrum_facts`, `set_spec_view`, then the analysis tool; `availability` ready, refused — `problems` — or blocked); an analysis tool's proposal and answer say them too | read |
| The Inspector ▸ an analysis ▸ its form ▸ Run (the source selected, the band selected, each parameter) | the analysis's own tool, named as it is (`spec_fit_line_profile`…), generated from its descriptor: `source`, `band`, its parameters, `rerun` — spectral ones, as the form's, in the unit shown, km/s too (plan 68 D2) | write (proposal; a CANFAR one uses the allocation) |
| The form's suggestions: Starting centres from the band's peaks; Leave out from the spectrum's band marks; Line moments' Channel rms and Baseline's channels from the source's Baseline run, "From Baseline, run …" (plan 68 T5, T7) | `check_analysis` `fromRuns` (each value with its `run`); `list_spectrum_annotations` `kind: "bands"` for the marks; the parameters' schema says where each comes from | read |
| The Inspector's runs table, and a run's result (its Set row says the unit of its spectral values) | `list_analysis_runs`, `get_analysis_run` (`series`; `parametersUnit`, the unit a run with no band has its spectral values in — plan 68 T1) | read |
| Show Code: the recipe, a package file, a run's record and the run as Python | `get_analysis_code` (`run`, `file`); `open_ui` "Analysis Code" shows it | read |
| Show Code ▸ Open in Remote Compute | `set_compute_snippet` with `get_analysis_code`'s `python` | live |
| A result's Copy Values | `get_analysis_run` (`values`, each with σ and unit) | read |
| A result's Export… (figure or values, into the project or onto the Mac) | `export_analysis_run` (`what`, `format`, `to`) | write (by where: `addToStorage` or `filesOnMac`) |
| The runs list's Export All Runs… | `export_analysis_table` (`analysis`, `format`, `to`) | write (by where) |
| Settings ▸ AI Compute ▸ Analyses ▸ Verbinal's analysis code: its version, place, state, older versions | `get_analysis_package` | read |
| Its Remove…, Remove Older Versions… | `remove_analysis_package` (`version`) | destructive (`removeFromStorage`, waits unless allowed) |
| A run's Delete Run… | `delete_analysis_run` | destructive (`removeFromStorage` or `removeFilesOnMac`, waits unless allowed) |
| A result's Show in Storage, a product's Show and Save a Copy… | `show_storage_folder` with `list_analysis_runs`' record folder; `download_vospace_file` | live / write |
| A product's Open as a Source (a stack, a normalized spectrum: plan 66 piece 0, plan 69 D5); the Source pane's Made by | `add_to_project` `run`, `product`; `get_analysis_view` `sources[].madeBy` | live / read |

## Portal / sessions

| UI interaction | Tool | Kind |
|---|---|---|
| List/launch/renew/delete, images, platform load | pre-existing batch | mixed |
| Launch Session (opens the launch form sheet), its tabs, "Use this image" | `show_launch_form` (`tab`, `image`, `close`) | live |
| The launch form's GPUs: Standard's **Use a GPU**; Advanced's and Headless' GPU stepper, through the counts offered (plans 41, 42) | `show_launch_form` `gpus` (by tab); `launch_session` / `launch_headless_job` `gpus`; `get_platform_load` `gpu` | live / write |
| Images card: type chips, project row (the same view) | `list_session_images` `type`, `project` | read |
| Session Events sheet | `get_session_events` | read |
| Session log view | `get_session_logs` | read |
| Connect button (opens browser) | `open_session` | live |
| Headless jobs (logs/events/launch) | pre-existing batch | mixed |
| Batch Jobs ▸ History (finished jobs CANFAR has removed, and why) | `list_job_history` (`failedOnly`) | read |
| Recent Launches ▸ a launch's Remove (from the list on this Mac; no session touched) | `remove_recent_launch` `id` (from `list_recent_launches`) | write (destructive) |
| Recent Launches ▸ Clear | `clear_recent_launches` | write (destructive, everything at once) |
| Recent Launches ▸ Filter… | — presentation: `list_recent_launches` gives every launch | — |
| Settings ▸ Portal ▸ Image Cache ▸ Clear Cache (fetched again when next needed) | `clear_image_cache` | write (destructive, everything at once) |

## Image discovery

| UI interaction | Tool | Kind |
|---|---|---|
| Package search / probe an image | `find_images_with_packages`, `discover_image_packages` (pre-existing) | read/write |
| Failure rows | `list_probe_failures` | read |
| View probe logs/events | `get_probe_logs` | read |
| Manifest detail | `get_image_manifest` (counts), `describe_image` (packages and versions, `filter`) | read |
| Package filter pane: what the packages are called | `search_packages` (`ecosystem`) | read |
| Dismiss error / Clear all errors | `clear_probe_failures` | write (destructive) |
| Settings ▸ Image Discovery ▸ Image Discovery Cache ▸ Clear (every image looked into; running probes carry on) | `clear_image_manifests` | write (destructive, everything at once) |
| Images card ▸ Find in Registry… ▸ Search | `search_image_registry` | read |
| Find in Registry ▸ Add | `add_registry_image` (`types`) | write |
| Find in Registry ▸ Your images; the card's Added tab | `list_my_images`; `list_session_images` includes them | read |
| Find in Registry ▸ Your images ▸ Remove | `remove_registry_image` | write (destructive) |

## Remote Compute

| UI interaction | Tool | Kind |
|---|---|---|
| Status: not set up, stopped, starting, running, stopping, failed; size; uptime | `get_compute_state` | read |
| Run history: who sent it, language, status | `list_compute_runs` | read |
| Start / Stop | `start_compute`, `stop_compute` | write (stop: destructive) |
| Run code, and its output | `run_code`, `run_code_output` | write/read |
| Home tile / the screen itself | `navigate_to` `remoteCompute` | live |
| What the screen shows: tab, selected run, the Run code box | `get_compute_view` | read |
| Click a run in the list | `show_compute_run` (`executionId`, newest when omitted) | live |
| Type code in the Run code box (the person presses Run) | `set_compute_snippet` | live |
| Open Folder in Storage | `show_storage_folder` `.verbinal/exec` | live |
| Settings (the image is the person's to set) | `open_settings` `aiCompute` | live |
| verbinal-execution on GitHub (a link) | — the person's: it opens the browser | — |

## Storage (VOSpace)

| UI interaction | Tool | Kind |
|---|---|---|
| Browse/read/upload/download/mkdir/delete/ACL/quota | pre-existing batch | mixed |
| A file's Open, Open In ▸ FITS / Cube / Spec Viewer, Open in Spec Viewer (a table) | `open_vospace_file` `viewer` (none: the viewer its content is for) | write |
| Copy Path context action | trivial string op — covered by `list_vospace_path` output | — |
| Open a folder of your home on screen | `show_storage_folder` | live |
| Settings ▸ Storage: the kinds of Verbinal's data in storage, each folder, items, last sync (plan 34 V) | `list_storage_kinds` | read |
| Settings ▸ Storage: Sync Now | `sync_storage` | live |
| Settings ▸ Storage ▸ Conflicts: each conflict, its fields and both sides (plan 45) | `list_sync_conflicts` | read |
| Settings ▸ Storage ▸ Conflicts: Keep This Mac's, Keep the Other's, OK, Remove It | `resolve_sync_conflict` | write |
| Settings ▸ Storage: Your Work in VOSpace (one switch per collection, plan 36 3.2) | — the person's own; `list_storage_kinds` reports `declared` | — |
| Settings ▸ Storage: Show in Storage | `show_storage_folder` with the kind's folder | live |
| Settings ▸ Storage: Pause, Resume (the sync, where it is) | `pause_activity`, `resume_activity` with the sync's `id` from `list_activity` — the bar's Pause and Resume too | live |

## Shell / navigation / settings

| UI interaction | Tool | Kind |
|---|---|---|
| Navigate between modes (now incl. AI Guide) | `navigate_to` (`aiGuide` added) | live |
| Each screen's toolbar ▸ Go back (to Home) | `navigate_to` `landing` | live |
| Home ▸ the banner "AI agent used …" ▸ Dismiss agent activity | — the person's: it says what an assistant is doing, and an assistant does not hide it | — |
| Home ▸ Addons ("Browse the App Store") | — the person's: it opens the Mac App Store, another app | — |
| Current view incl. Search sub-tab + result counts | `get_current_view` (enriched) | read |
| Activity bar: what is running, who started it, its stage, what failed and why | `list_activity` | read |
| Activity bar: how far a task has got ("120 of 288"), Pause and Resume on one that can wait (plan 40) | `list_activity` (`done`, `total`, `pausable`, `pausedBy`), `pause_activity`, `resume_activity` | live |
| Activity bar: Retry on a failed task (plan 44 E) | `list_activity` (`retryable`), `retry_activity` (a sync); a failed transfer: its tool again | live |
| Local file-browser panel: browse | `list_local_folder` | read |
| Local file-browser panel: open file | `open_local_file` (optional `viewer` skips Open as…) | live |
| Settings ▸ Endpoints (effective URLs) | `get_endpoints` | read |
| Settings ▸ Endpoints ▸ Catalogues (VizieR and Sesame mirrors: order, switches, add) | `get_endpoints` (`catalogueMirrors`), `set_catalogue_mirrors` | read; write, "Verbinal's settings", asks by default |
| Settings ▸ Endpoints ▸ Catalogues ▸ each mirror's state ("Answering, last at…", "Not answering since…") | `get_endpoints` (`catalogueMirrors[].state`, `since`) | read |
| Settings ▸ Endpoints ▸ Catalogues ▸ switch, ▲ ▼ | `set_catalogue_mirrors` (`enable`, `disable`, `order`) | write, "Verbinal's settings" |
| Settings ▸ Endpoints ▸ Catalogues ▸ Add Mirror… (sheet "Add a Catalogue Mirror") | `set_catalogue_mirrors` (`add`); `open_ui` opens the sheet | write, "Verbinal's settings" |
| Settings ▸ Endpoints ▸ Catalogues ▸ Remove (a mirror the person added; dialog "Remove a Catalogue Mirror?") | `set_catalogue_mirrors` (`remove`) | write, "Verbinal's settings" |
| Settings ▸ Endpoints ▸ Catalogues ▸ Restore Defaults | `set_catalogue_mirrors` (`restoreDefaults`) | write, "Verbinal's settings" |
| Settings ▸ Endpoints ▸ Catalogues ▸ Check Now | `check_catalogue_mirrors` (the same cone, the same path); `get_service_health` probes each mirror's address | read |
| Settings ▸ AI Compute | `get_compute_config` | read |
| Research module (downloads, notes, open in viewer, export) | pre-existing batch | mixed |
| Save to Research (Search detail, row menu) — no file | `save_observation_to_research` | write |
| Remove File… (Research detail) — keep the observation | `remove_downloaded_file` (always waits for approval) | write |
| Download a record kept without its file (Research detail, row menu) | `download_observation` (same record, same id) | write |
| Files tab: download one file into Research (plan 34 F) | `download_observation` with `file` (kept among the record's `files`) | write |
| Files tab / Research detail: a kept file's trash | `remove_downloaded_file` with `file` | write |
| A record's files, where each is | `get_downloaded_observation` → `files` | read |
| Research list and detail: where each file is — this Mac, your storage, both (the laptop and cloud badge) | `list_downloaded_observations` / `get_downloaded_observation` → `places` | read |
| One file to storage (Move To…, Copy; the list row's menu too) | `send_research_file_to_storage` | write |
| One file to this Mac (Move To…, Copy; Get from Storage in the detail; the list row's menu too) | `get_research_file_from_storage` | write |
| One file's copy on this Mac removed, storage's kept (Move To…, keep in storage) | `remove_research_file_from_mac` (destructive) | write |
| One file's copy in storage removed, this Mac's kept (Move To…, keep on this Mac) | `remove_research_file_from_storage` (destructive) | write |
| Move To… (Research detail): the sheet, as the person sees it (plan 46) | `get_move_to_view` | read |
| Move To…: opened on a record with a choice, for the person to press | `show_move_to` | live |
| Move To…'s button: copy, move or keep one copy of the record's files | `move_research_files` (kind by what it does) | write |
| A file's place in the Files section (laptop and cloud: state, not a control) | `list_downloaded_observations` `places`; `list_ui_targets` reads "Where … is" | read |
| A file's badge menu: Move to Storage… / Move to This Mac… | the send or get, then the matching remove | write |
| Research Data menu: Move into the Database… / Move Back to a File… | — the person's alone: no assistant moves Research's records | — |
| Settings ▸ General ▸ Downloads (the download folder) | — the person's own; each download's answer says where it went | — |
| Settings ▸ General ▸ Downloads ▸ Show in Finder | — the person's: it opens the Finder; each download's answer says where it went | — |
| Research detail and list row ▸ Delete (the record, and its files on this Mac; its note stays) | `delete_downloaded_observation` `deleteFile: true` | write (destructive) |
| Research detail ▸ Reveal in Finder | — the person's: it opens the Finder; the paths are `get_downloaded_observation` → `files` | — |
| Research detail ▸ View on CADC | — the person's: it opens the browser; the record is `get_observation_caom2`, its files `get_data_links` | — |
| Select a record, detail open | `show_research_observation` | live |
| Cutout record: Original Observation | `show_research_observation` with its publisher id | live |
| Cut Out… (Search and Research detail): the editor, its file, region, band, checks, size | `show_cutout_editor`; `get_cutout_options` | live/read |
| Download Cutout | `download_cutout` | write |
| Search form: Spatial cutout / Spectral cutout boxes | `set_search_form` `spatialCutout`/`spectralCutout` (read by `get_search_form`) | live |
| AI Guide content (overrides, guides) | pre-existing batch | mixed |
| AI Guide: guide tools and tool descriptions agents read | `add_guide_tool`, `update_guide_tool`, `set_tool_description`, `clear_tool_description` | standing |

## Workflows

| UI interaction | Tool | Kind |
|---|---|---|
| List templates + local copies | `list_workflows` | read |
| Open / read one protocol | `get_workflow` | read |
| Save / update markdown | `save_workflow`, `update_workflow` | write |
| Check off a step | `set_workflow_step` | write |
| Instantiate a template | `use_workflow` | write |
| Delete a local copy | `delete_workflow` | write (destructive) |

## Assistant session (the approval window; Settings ▸ AI Agent ▸ Session Instructions)

| UI interaction | Tool | Kind |
|---|---|---|
| "An assistant wants to start a session": who asks, and how it presents itself | `start_session` (`agent`, `model`, `purpose`) opens it | session control |
| Allow, with the session's instructions / Deny | — the person's alone; `start_session` answers the id and the instructions, or `sessionDeclined` | — |
| Session Instructions (the default every window starts from) | — the person's own | — |
| Settings ▸ AI Agent ▸ Sessions: End an idle session after (plan 34 S) | — the person's own; `describe_app` → `sessionEndsAfterIdle` | — |
| A second start_session | `start_session` → `alreadyStarted: true` | session control |

## Session log (Settings ▸ AI Agent ▸ Session Logs)

| UI interaction | Tool | Kind |
|---|---|---|
| The list of sessions, which is open, the retention rule | `list_session_logs` | read |
| A session's lines, filtered (all, changes, failures, decisions, calls) | `get_session_log` (`only`, `who`, `about`, `text`, `from`, `to`, `since`) | read |
| Open an entry: its requests, ids and codes | `explain_log_entry` (its causes and effects too) | read |
| What is happening now | `get_session_log` → `now` | read |
| Export as Text… / as JSON Lines… | `export_session_log` | write |
| Delete… / Delete All Closed… (never an open session) | `delete_session_logs` | write (destructive) |
| End Session (plan 34 S) | — the person's own | — |
| Show in Finder | — (the file path: `export_session_log` answers with it) | — |

## Connected assistants (Settings ▸ AI Agent ▸ Connected Assistants; the activity bar)

| UI interaction | Tool | Kind |
|---|---|---|
| Each connected assistant: its client, session, bridge and calls (plan 52 C1) | `describe_app` → `connection`: its own, never another's | read |
| Close / Close All (C2) | — the person's own | — |
| Each assistant's streams of events, with since when (plan 96 D4) | `describe_app` → `connection.listening`: its own, never another's | read |
| Stop, on one stream (plan 96 D4) | — the person's own; an assistant ends its own stream with `notifications/cancelled` | — |
| Settings ▸ AI Agent ▸ Activity History ▸ Clear | — the person's: it is the record of what assistants did, and an assistant does not erase it | — |
| Turning off Allow external AI agents closes every bridge (C3) | — the person's own | — |
| Settings ▸ MCP Clients ▸ Other Assistants: each client's settings and the prompt (D) | — for a person, or an assistant not yet connected; AGENTS.md has the same | — |
| Diagnostics ▸ Leftover sockets ▸ Remove (B3) | — the person's own | — |

## Wire-name aliases (Windows = canonical)

Mac keeps legacy names as aliases so older agents keep working:
`set_search_form`↔`run_search` / constraints tools, `set_adql_editor`↔
`set_adql_query`/`execute_adql_query`, `set_results_view`↔
`set_search_results_view`, `load_saved_search`↔`load_recent_search`/
`run_saved_query`, blink suite↔`blink_fits_tabs`, `vospace_mkdir`↔
`create_vospace_folder`, `download_from_vospace`↔`download_vospace_file`.

## Intentionally not exposed

- **Clear Finished** (activity bar) and **Clear History** (Batch Jobs) —
  the person's own housekeeping of what they have read; an agent reads
  them with `list_activity` and `list_job_history`.
- **Ephemeral gesture state**: FITS canvas scroll-pan/pinch and Cube
  slice-view pan/zoom are transient local view state; the semantic
  equivalents (goto coordinate, zoom level, fit, channel, camera) are
  covered. Exposing raw pan offsets would fight the user's hand.
- **New empty FITS tab + file picker**: agents open files directly via
  `open_fits_file` / `open_local_file` (each opens its own tab); an
  empty tab exists only to host the interactive picker.
- **Settings writes** (endpoints, compute image/credentials, MCP
  toggles): deliberate policy — the agent's own capabilities and
  backends stay a user decision. Read tools exist.
- **Auth (login/logout)**: credentials are the user's alone;
  `get_auth_state` reports state.
- **Clipboard copies** (Copy Row / Copy Path / Copy RA-Dec): the data
  is already in the corresponding read-tool output; writing to the
  user's clipboard uninvited is hostile.
- **Legal/Terms, Welcome, About sheets**: one-shot chrome, no agent value.
- **Notebook module**: ships as the VerbinalPi addon on macOS, not the
  main app (Windows integrates Notebook natively). No notebook MCP tools
  in the main catalog for 1.3.2.
