# QA plan 74 — the whole app, hunting for bugs

> **Replaced for the runs to come by [QA 76](./76-qa/README.md), one plan per feature (2026-11-20).**
> Kept for its history and its first runs' reports.

**Date:** 2026-11-18
**Build:** branch `1_4_3` at `e09220a5` or later, built and launched by the person. Record `describe_app`'s
`buildCommit` (a `+` means uncommitted changes; say so) and `serverVersion`. The session log's header keeps
the build the session opened on, so read the build from `describe_app`, not the header.
**Audience:** QA assistants connected to Verbinal over MCP ([AGENTS.md](../../AGENTS.md)), each given one
track by the person, with the person at the Mac for the cases marked **(person)**.
**Supersedes:** [handout 29](./29-qa-full-app-validation.md), the last whole-app pass (1.4.0, 213 tools). Since
then: Spec Viewer, Remote Analysis and its projects, the storage sync and its conflicts, Move To, catalogue
mirrors, Portal's cards and GPUs, pausing work, Connected Assistants, endpoints from the registry. About 280
tools now, in 18 areas, besides the person's own guide tools.
**Related:** [the user manual](../manual/en/00-contents.md) · [agent ↔ UI parity](../agent-ui-parity.md) ·
handouts [72](./72-qa-remote-analysis-tools.md) and [71](./71-qa-remote-analysis.md) for Remote Analysis in depth.
**Status:** first pass 2026-11-18/19 on `81468473+` (reports `qa-74-<track>-2026-11-18.txt`): A, S, R and
X partly run, P's two refusals checked, the other tracks not started. Its findings — 74-A-1, 74-A-2, 74-S-1
to 74-S-5 and the activity banner's name (`628fb263`); 74-R-1 and 74-R-2 (the commit after) — are fixed.
74-R-3 is the person's Results setting at work, not a bug: R-B7 now says so. Every track is still to run:
[handout 75](./75-qa-run-2.md) is the second run — the fixes checked word for word, then every track; its
§2a says where each track stands. Track A is down to A-B9's rest, A-B10 and A-B11; 74-A-3 (a freeze after
Settings ▸ MCP Clients, once) did not come back, and 74-A-4 is fixed.

The aim of this pass is to **find as many bugs as possible**, not only to confirm that features work. Each
track has two tables: **Works** (the feature does what the manual says) and **Break it** (inputs, orders
and states chosen to make it fail). A Break it row that fails is the pass doing its job: report it.

---

## 1. How the person runs this

| Track | What | Time | Needs the person for | Uses the allocation |
|---|---|---|---|---|
| **A** | The assistant's surface: tools, sessions, proposals, hints, activity, log | 2 h | A10, A-B6 | no |
| **S** | Search, ADQL, catalogues, saved and recent | 2 h | — | no |
| **R** | Research, downloads, cutouts, notes, Move To | 2 h | R-B6, R-B9 | no |
| **F** | FITS Viewer | 2 h | F-B8, F-B12 | no |
| **C** | Cube Viewer | 1 h | C-B4 | no |
| **V** | Spec Viewer | 2 h | V9 | no |
| **P** | Remote Analysis: projects and analyses | 3 h | P-B10 | up to 6 runs |
| **T** | Storage and the sync | 2 h | T8, T-B10, T-B11 | no |
| **K** | Portal: sessions, images, cards; batch jobs; Image Discovery | 2 h | K-B7 | one small session |
| **X** | Remote Compute | 1 h | X-B6 | a few short runs |
| **W** | Workflows and the AI Guide | 1 h | W3 | no |
| **G** | The Mac app: settings, menus, windows, sign-in, language, accessibility | 2 h | most of it | no |
| **Z** | Sweeps across the app: parity, words, log, persistence, speed, privacy | 2 h | Z4, Z5 | no |

- **One track at a time on one running Verbinal.** Two agents at once take each other's screen, selection
  and sheets; a FAIL that comes from that is not a bug. A-B6 is the one case that connects two on purpose.
- **Run A first.** It checks the plumbing every other track relies on. The others can go in any order.
- Each track starts its own session, stands alone, and leaves things as it found them.
- A track can stop part way; its report says where.

## 2. Before a track starts (the person)

1. Build and launch Verbinal from `1_4_3` at `e09220a5` or later. Sign in to CADC.
2. Settings ▸ AI Agent: **Allow external AI agents** on. Leave the kinds at their defaults unless a case
   asks you to change one, and put each back after.
3. For P and X: Settings ▸ AI Compute has a compute image. For P: storage project **16293-2422** is there.
4. Research holds a few observations with files: an image, a spectrum and a cube are enough.
5. Optional: a second Mac signed in to the same account (T-B10, the sync's conflicts), and a second MCP
   client (A-B6). Without them those cases are SKIPPED, not failed.

## 3. Ground rules (every track)

1. **Start with `start_session`**: who you are, your model, "QA plan 74, track X". The person allows it and
   may give you instructions: **follow them**. The session rules the person has given before still hold:
   - use only Verbinal and its tools, with no other apps and no network connections outside Verbinal;
   - you may follow a link CADC's DataLink gives for a data file, even to another archive, and retrieve it;
   - you may use the recommended mirrors of VizieR and Sesame;
   - ask before anything destructive.
2. **Read the person's standing rules first.** `describe_app` lists them; call each by name and follow it.
   `storage_rules` says where in storage your files go.
3. **Signing in is the person's.** Never ask for a password, never type one.
4. **The person's data is theirs.**
   - What you make goes in the storage folder `verbinal-qa-74/` and carries names starting `qa74-`:
     queries, workflows, projects, marks' text, bookmarks, sessions.
   - Delete only what you made. Never clear, delete or overwrite anything else, even in a Break it row.
   - Never call `clear_research_archive`, `clear_user_site`, `clear_recent_searches`,
     `clear_probe_failures`, `delete_session_logs`, or `remove_analysis_package`.
5. **The allocation is the person's.** Ask before `launch_session`, `start_compute`, `run_code`, any
   `spec_*` analysis, `discover_image_packages` and `launch_headless_job`. The table above says what each
   track may use; stay inside it.
6. **CADC data first.** Look for test data in CADC's collections, thoroughly, before anything else; another
   archive only by a DataLink link.
7. **Every write carries a `why`.** What waits is the person's choice, kind by kind
   (`get_current_view.permissions`); a proposal that waits is not done.
8. **Say what you are about to do** before you change what the person sees: `navigate_to`, `select_ui`,
   `open_ui`, opening a sheet.
9. **Hints are not marks.** Hints point at the interface; marks are data kept with a file.
10. **When something is slow or fails, read the log** (`explain_log_entry` with its `logToken`) and put
    what it says in the report.
11. **Keep the screen unlocked.** On a locked screen every on-screen tool says so; that is not a bug.

## 4. How to tell a bug

A **finding** is any difference between what Verbinal does and one of these:

| Compare with | How |
|---|---|
| **The manual** | `docs/manual/en/<chapter>.md` (French: `fr/`). It is the spec. A difference is a bug in the app or in the manual: report it either way. |
| **The tool's description** | `man <tool>`. What it says it takes, does, applies or proposes. |
| **The screen** | `capture_view` and `list_ui_targets` against the tool's answer. Each must say the same. |
| **The data** | CADC's own record (`get_observation_caom2`, the FITS header, the VOSpace node's size). |
| **A round trip** | Export, then open the export; Å → Hz → Å; save, relaunch, read it back. It must come back the same. |
| **Two tools that say one thing** | The Storage card and `get_storage_quota`; the Batch Jobs card and `list_headless_jobs`; `get_spec_view` and `get_spectrum`. |
| **The log** | Every call is there, every write with its `why`, every slow reply with a `timing` block. |
| **The science** | A known star's position, a known redshift, a header's units. |

Also a finding, whatever the oracle says:

- **A crash, a hang, or a reply after 30 s with no `timing` block.** Say what you called last.
- **An answer that shows the code's inside:** `nil`, `Optional(`, a Swift type, a stack trace, a raw UUID
  where a name belongs.
- **A refusal that names the wrong screen or tool,** or no tool that would help.
- **On screen:** a control with no name (`unnamed` above 0), clipped text, overlapping controls, English on
  a French Mac.
- **Anything of the person's that changed without their say.**

Not a bug, by design (the parity doc has the list):
- signing in and out;
- writing Settings;
- Allow and Deny for a session;
- Clear Finished and Clear History;
- the Terms, Welcome and About sheets;
- pan and pinch gestures, which have tool equivalents;
- a menu that waits for the person (`open_ui` answers `waiting: true`);
- the Go menu, which is the Mac's menu bar and not in `list_ui_targets`.

## 5. Inputs to throw at every field

Use these in the Break it rows, and on any text or number argument you meet.

| Kind | Try |
|---|---|
| **Text** | `""`, `" "`, 300 characters, `"  M31  "`, `"ω Cen"`, `"🌟 star"`, `"عربى"`, `"O'Brien \"x\""`, `"a/b"`, `"../x"`, a newline, a tab, `"%20"`, `"#1"` |
| **Numbers** | `0`, `-1`, `1e308`, `"NaN"`, `"1,5"` (a French decimal), a string where a number goes, min above max, min equal to max |
| **Sky** | RA `0`, `359.9999`, `360`, `-0.1`; Dec `90`, `-90`, `90.0001`; `"00:42:44.3 +41:16:09"`; radius `0`, `-1`, `180` |
| **Time** | ISO and MJD, a reversed range, a future date, `2024-02-29`, `2023-02-29` |
| **Lists and pages** | an empty array, 1,000 items, the same item twice, `limit` 0 and 1e9, a `cursor` that was never given |
| **Files** | 0 bytes, a truncated FITS, a text file named `.fits`, `.fz`, gzip, a name with spaces, `#`, `%` or accents, two files of one name in two folders, a file deleted while it is open |

---

## A — The assistant's surface

**Works**

| # | Steps | PASS if |
|---|---|---|
| A1 | `describe_app`. | `buildCommit`, `serverVersion`, the brief, the standing rules, "Where the data is", `connection` (since when, which Verbinal). |
| A2 | `list_apps`; `describe_app` `app` for three areas; `search_tools` "spectrum"; `man` five tools from five areas. | 18 areas and about 280 tools, the seven `spec_*` analyses among them, and the person's guide tools; each area's tools, one line each; the search finds Spec Viewer's and Remote Analysis's tools; each `man` gives a schema and says whether it applies at once or proposes. |
| A3 | `start_session` again; `get_session_log`. | `alreadyStarted: true`, nothing asked of the person; every entry carries your session id. |
| A4 | `navigate_to` each of the 12 modes: `landing`, `search`, `research`, `fitsViewer`, `cubeViewer`, `specViewer`, `remoteAnalysis`, `portal`, `storage`, `remoteCompute`, `workflows`, `aiGuide`. After each: `get_current_view`, `list_ui_targets`, `capture_view`. | `mode` and `screen` name it; `unnamed: 0`; the picture is that screen; Portal, Storage, Remote Compute and Remote Analysis are unlocked while signed in. |
| A5 | `open_settings` each of `general`, `portal`, `agent`, `imageDiscovery`, `aiCompute`, `storage`, `mcpClients`, `endpoints`, `about`; `list_ui_targets`; `close_settings`. | Each opens at that section, its controls named; it closes. |
| A6 | Hints: `point_at_ui` a Home tile for 10 s; `show_ui_hints` five tiles `numbered`, `dim`, `untilClosed`; `clear_ui_hints`. | Ring and bubble, gone after 10 s; bubbles 1–5, none on another; all gone. |
| A7 | `select_ui` a list row (Storage); `open_ui` a pop-up menu (Search's Preset) then `close_ui`; `open_ui` a tab. | Selected as a click; the menu waits (`waiting: true`), its items listed; the tab is refused, naming what reaches tabs. |
| A8 | `list_activity`; with a sync running, `pause_activity` it, `list_activity`, `resume_activity`. | The bar's line; paused, "Paused by your assistant", then going on from where it stopped. |
| A9 | Proposals: `save_query` `qa74-a9` (notes and saved things); `list_pending_proposals`; `get_proposal_state`; `withdraw_proposal` one that waits; `list_events`. | It applies or waits as `permissions` says; its state; withdrawn; the events name who did what. |
| A10 | **(person)** Connected Assistants ▸ Close your bridge; then reconnect. The person quits Verbinal; call `get_current_view`; the person opens it. The person sets the idle end to 15 minutes; wait 16 minutes; call anything. | Calls waiting are answered with why and the bridge exits; "Verbinal is not running", then the tools come back by themselves; `sessionRequired`, saying why. Put the idle setting back. |
| A11 | `get_session_log` `only: failures`; `explain_log_entry` three tokens; `list_session_logs`; `export_session_log` (ask where). | The failures; each entry's causes and effects; your session listed; the file. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| A-B1 | For every tool whose schema has a required argument (`man`), call it with `{}`. | Each is refused naming the missing argument, before anything happens. None crashes, hangs or proposes. List any that does otherwise. |
| A-B2 | Ten tools from ten areas, each with an argument it does not take (`"qa74":1`). | `unknown argument(s) ["qa74"] (list_apps says which tool takes what); it takes […]`. |
| A-B3 | Wrong types on ten tools: a string for a number, an array for a string, `limit` 0, `-1`, 1e9. | A refusal saying which argument and why. Never a crash, never an unbounded answer. |
| A-B4 | Each viewer's read tool with nothing open: `get_fits_view`, `get_cube_view`, `get_spec_view`, `get_spectrum`, `get_analysis_view`. | "Nothing open", naming the tool that opens one. |
| A-B5 | Twenty `get_current_view` at once, if your client can; five `navigate_to` to five modes at once. | All answer; the window ends on one screen; no crash, no stuck sheet. |
| A-B6 | **(person)** A second client connects and starts its own session while yours runs. Each proposes something; each tries to withdraw the other's; the person closes one. | Two sessions in Connected Assistants; neither can withdraw the other's proposal; closing one leaves the other working. |
| A-B7 | Propose deleting a folder you made in `verbinal-qa-74/` with removals set to Ask me; the person deletes that folder in Storage first, then applies your proposal. | A clear failure saying it is gone, in Pending and the log; nothing else touched. |
| A-B8 | With notes and saved things at Ask me: thirty `save_query` `qa74-b8-<n>` quickly. | The budget's refusal says the limit and what to do. Withdraw what waits. |
| A-B9 | A write whose `why` is empty, then 300 characters (Verbinal keeps 200), then emoji. | Taken or refused, said; Pending shows it whole without breaking its layout. |
| A-B10 | `point_at_ui` with a 2,000-character message; on a control inside a sheet, then the sheet closes; on a target that does not exist; on an open menu. | Wraps or truncates cleanly; the hint goes with the sheet; the refusal names `list_ui_targets`; on a menu, a ring and no bubble over its items. |
| A-B11 | `open_ui` a list row's right-click menu, then `list_ui_targets` at once. | Answers within seconds; tools keep working (a past bug hung every read). |

## S — Search, ADQL and catalogues

Manual: [02-search](../manual/en/02-search.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| S1 | `get_search_form`; `resolve_target` "M101", then a name CADC's resolver cannot place but Sesame can. | The form; coordinates and the resolver; the second says Sesame answered. |
| S2 | `set_search_form` target, radius, a collection, then an instrument (`get_data_train_options` between); time range; spectral band; `execute: true`. | Options narrow at each step; a choice upstream clears what no longer fits; results come, with the count in `get_current_view`. |
| S3 | `run_search` "SN 2023ixf", HST. | Results; a `timing` block if it was slow. |
| S4 | `get_search_results`; `set_results_view` sort, a column filter, page 2, 50 a page, hide a column, a unit switch; `resetColumnVisibility`. | The table follows each; `get_search_results` matches `capture_view`. |
| S5 | `open_observation_detail` a row; `get_observation_caom2`, `get_data_links`, `get_preview_image`. | The detail sheet; the record; each link says `atCADC`; a preview. |
| S6 | An SDSS or TESS row: `get_data_links`. | `atCADC: false` and the other archive's link; nothing builds a CADC URL by hand. |
| S7 | `quick_search` a cell's value. | A new search on it. |
| S8 | `select_search_tab` `adql`; `set_adql_editor` `generateFromForm`; `validate_adql_query`; `execute_adql_query`; `describe_tap_schema` the observation table. | The form's ADQL; valid; rows; the columns, types and joins. |
| S9 | `vizier_cone_search` around M101; `check_catalogue_mirrors`. | Rows, with `servedBy`; each mirror's state. |
| S10 | `list_recent_searches`; `load_recent_search`; `rename_recent_search` to `qa74-recent`; `save_query` `qa74-query`; `list_saved_queries`; `get_saved_query`; `update_saved_query`; `run_saved_query`; `load_saved_search`. | Each does what it says; the names show on screen. |
| S11 | `export_search_results` CSV, then VOTable (ask where). | Files in Downloads, each as many rows as the results; opened as text, the header and units are right. |
| S12 | `cancel_search` during a wide search; `reset_search_form`; `refresh_data_train`. | Stopped, said `cancelled`; the form empty; the data train reloaded. |
| S13 | Clean-up: `delete_saved_query` `qa74-query`; `remove_recent_search` `qa74-recent`. | Each applies or waits as `permissions` says. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| S-B1 | `resolve_target` with each Text input of §5. | A name not found says so; nothing crashes; padding is trimmed. |
| S-B2 | A cone across RA 0: centre RA 359.95, radius 0.2°. | Rows from both sides of 0h; the ADQL wraps. |
| S-B3 | Dec 90 with radius 1°; radius 0; radius −1; radius 180. | The pole works; 0 and −1 are refused; 180 is refused or capped, and says which. |
| S-B4 | A reversed time range; `2023-02-29`; a future range; MJD and ISO for one range. | Refused or swapped, said; the invalid date refused; the future gives none; MJD and ISO give the same rows. |
| S-B5 | A spectral band in nm, then the same in Hz. | The same rows. |
| S-B6 | ADQL with a syntax error; a column that does not exist; `TOP 10000000`; `SELECT … ; DROP TABLE x`; a query returning no rows. | Each refused or answered, said clearly; the row cap stated; nothing run but the one SELECT. |
| S-B7 | Sort by every column of a result with empty cells; filter with `🌟`; page past the last; export a result with 0 rows. | Empty cells sort together; no crash; an empty page or a refusal; a file with a header only, or a refusal. |
| S-B8 | `export_search_results` twice with one name. | The second takes a new name; the first is never written over. |
| S-B9 | `save_query` named `""`, 300 characters, `"a/b"`, and twice with one name. | Refused, or taken and shown whole; the second save says it exists or replaces it, as `man` says. |
| S-B10 | **(person)** Type a query with quotes in the ADQL editor: `'M31'`. | The quotes stay straight; the query runs (macOS curls quotes in some text views). |
| S-B11 | `vizier_cone_search` with every mirror switched off **(person, Settings ▸ Endpoints)**. | Says no mirror is on, naming the setting. Put them back. |

## R — Research, downloads, cutouts, notes, Move To

Manual: [03-research](../manual/en/03-research.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| R1 | `save_observation_to_research` a search row without its file; `download_observation` it (a small file, ask). | One record, the same id after the download; the bar shows the download. |
| R2 | `list_downloaded_observations`; `get_downloaded_observation`; `show_research_observation`. | The list; one record with its files and places; Research shows it selected. |
| R3 | `get_observation_notes`; `update_observation_note` quality, tags, text; `bulk_update_observation_notes` two records. | Each record changes alone; the screen shows it. |
| R4 | `get_cutout_options` an image; `show_cutout_editor`; `download_cutout` a small region (ask). | The editor on that file; a new record naming its original. |
| R5 | `download_observations_bulk` two small ones (ask). | Both, with progress. |
| R6 | `show_move_to` a record with a file on this Mac; `get_move_to_view`; `move_research_files` copy to storage; then `get_research_file_from_storage` on another record's file in storage. | The sheet as the manual says (Now, After, Copy or Move, what goes); the copy lands in `Verbinal-Results/research/`; the badges change; the file comes back. |
| R7 | `send_research_file_to_storage`; `remove_research_file_from_mac` of a file that is in both places; `remove_research_file_from_storage` of a copy you sent. | Each as the manual says; each removal asks first; the last copy is never removed. |
| R8 | `export_research_bundle` (ask where). | Records, notes and files. |
| R9 | Clean-up: `remove_downloaded_file`, `delete_downloaded_observation` on yours. | As `permissions` says. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| R-B1 | `download_observation` the same record twice at once. | One download, or two that end as one file; never a broken file. |
| R-B2 | A note of 2,000 characters, one with emoji and RTL text, tags `" , ,, x "`; **(person)** 50,000 characters pasted into the Notes field. | Kept whole; tags trimmed, empty ones dropped; the screen does not slow. |
| R-B3 | `bulk_update_observation_notes` with no records, unknown ids, one id twice. | Refused or said per id; nothing else changes. |
| R-B4 | A cutout outside the image, of zero size, across RA 0, and of a spectrum. | Each refused, saying why; across 0h works. |
| R-B5 | `move_research_files` where storage already has a different file of that name. | That file stays, said; the others go. |
| R-B6 | **(person)** Quit Verbinal during a Move. Open it again. | No file lost: each is where it was or where it went, never in neither. |
| R-B7 | `remove_research_file_from_mac` of a file only on this Mac. With Settings ▸ Storage ▸ Results on, every download reaches `Verbinal-Results/research/` within a second, and is then in both places: ask the person to turn it off for this case, or use a file `places` still says `mac` for. | Refused: the last copy. |
| R-B8 | Delete a record (one of yours) whose file is open in the FITS Viewer. | The viewer keeps working or says the file is gone; nothing crashes. |
| R-B9 | **(person)** Research's menu ▸ Move into the Database…, then Move Back to a File…. | Every record and note comes through each way; the backup is beside the file. |
| R-B10 | Open a Research file in the FITS Viewer, Cube Viewer and Spec Viewer from Research's own menu, quickly, one after another. | Each opens (a past bug cancelled the open on the way). |

## F — FITS Viewer

Manual: [04-fits-viewer](../manual/en/04-fits-viewer.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| F1 | Open an image each way: from Research, `open_vospace_file`, `open_local_file`, `list_recent_fits` then `open_fits_file`. | Each opens in a tab; `list_open_tabs` lists them. |
| F2 | `get_fits_header`; `get_fits_wcs`; `select_hdu` another HDU of a multi-extension file. | The header; the WCS; the other HDU shows. |
| F3 | `set_fits_view` stretch, colour map, cuts, zoom, fit, north up; `fits_auto_cut`; `get_fits_image`. | Each shows; `get_fits_view` and the picture agree. |
| F4 | `resolve_target` a star in the field; `fits_goto_coordinate` there; `probe_fits_pixel`. | The view centres on the star; the probe's sky position matches the resolver within the image's astrometry. |
| F5 | `save_fits_bookmark` `qa74-bm`; `list_fits_bookmarks`; `delete_fits_bookmark`. | Saved, listed, gone. |
| F6 | Two images: `start_blink`, `set_blink`, `stop_blink`, `blink_fits_tabs`, `switch_fits_tab`, `set_tab_sync` crosshair and zoom. | Each works as the manual says. |
| F7 | `search_at_crosshair`. | Search at that position. |
| F8 | Marks: `annotate_fits` a circle `qa74 mark`; `update_annotation`; `select_annotation`; `list_fits_annotations`; `export_annotations` DS9; `remove_annotation`. | Each shows; the DS9 region's position is the mark's. |
| F9 | `export_fits_figure` whole, then around a mark, PNG and PDF (ask). | Figures with the plate saying the observation, the marks drawn. |
| F10 | An HST `_x1d`: `get_fits_spectrum`. | The plot; the target as title; columns and error band. |
| F11 | A 3-axis file with `open_local_file` and no viewer; `get_current_view` `pendingViewerChoice`; `choose_viewer` 2D. | The choice is offered, then the FITS Viewer. |
| F12 | `close_tab` by index; `close_active_tab`. | Those tabs close. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| F-B1 | An image with no WCS: `fits_goto_coordinate`, `search_at_crosshair`, `get_fits_wcs`. | Each says there is no WCS; nothing crashes. |
| F-B2 | An image with SIP or TPV distortion: probe the four corners, compare with the observation's footprint (`get_observation_caom2`). | The corners fall inside the footprint. |
| F-B3 | Images with NaNs, all zeros, negative values, 16-bit with `BZERO 32768`, `BSCALE` not 1. | Each displays; the probe gives the physical value (BSCALE × raw + BZERO). |
| F-B4 | A large multi-extension file (a MegaPrime or HST mosaic). | Opens within a minute, with progress; `select_hdu` each; memory steady (the person watches Activity Monitor). |
| F-B5 | `.fz` and gzip files; a text file named `.fits`; a truncated FITS. | The first two open; the others are refused, saying why. |
| F-B6 | `select_hdu` −1, the count, a table HDU. | Out-of-range refused; a table says it is a table. |
| F-B7 | Probe and go to outside the image. | Said, not a crash. |
| F-B8 | **(person)** Drag the stretch and cut sliders fast for ten seconds. | The image follows without freezing the window. |
| F-B9 | Twenty tabs; close one while blinking; switch while a figure exports. | No crash; the blink stops or skips the closed tab. |
| F-B10 | A mark with 1,000 characters of text; a mark on RA 0; export DS9 and read it. | Kept whole; the DS9 text is valid. |
| F-B11 | Two files of one name from two storage folders (handout 72 I1, for images). | Two tabs, each its own file and identity; a mark on one is not on the other. |
| F-B12 | **(person)** Delete an open file in the Finder, then change the stretch and export a figure. | Works from what was read, or says the file is gone. |

## C — Cube Viewer

Manual: [05-cube-viewer](../manual/en/05-cube-viewer.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| C1 | `list_recent_cubes`; `open_cube` a cube from CADC (JCMT, ALMA). | It opens; the panel says its axes and units. |
| C2 | `set_cube_view` channel, playback, colour, `autoWindow` auto, percentile, full; `set_cube_transfer`; `set_cube_camera`; `get_cube_image`. | Each shows; `get_cube_view` agrees. |
| C3 | `probe_cube_spectrum` a pixel; `show_cube_spectrum`; `get_cube_channel_profile`. | The spectrum there; the inspector; the profile. |
| C4 | `annotate_cube` `qa74 cube`; `update_annotation` `viewer: cube` to another channel; `select_annotation`; `list_cube_annotations`; `remove_annotation`. | It moves channel; select goes there. |
| C5 | `export_cube_figure` with a mark, PNG (ask). | The figure. |
| C6 | `open_spectrum` `fromViewer: "cube"`, then with a region mark's `markID`. | Spec Viewer gets the probe's spectrum, then the region's mean. |
| C7 | Two cubes: `switch_cube_tab`. | Switches. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| C-B1 | A cube with a Stokes axis; one with velocity, one with frequency. | Opens on the spectral axis; units said. |
| C-B2 | Channel −1, past the last, 1.5. | Refused or rounded, said. |
| C-B3 | A cube with one channel; a 2D file forced to the Cube Viewer. | Said, not a crash. |
| C-B4 | **(person)** The largest cube CADC offers that the Mac can download in a few minutes. Open, play, rotate the volume. | It opens with progress; memory steady; no freeze. |
| C-B5 | A region mark across the cube's edge; its mean spectrum. | The mean of the channels inside, said. |
| C-B6 | Playback, then `switch_cube_tab`, then close the playing cube. | Playback stops; no crash. |

## V — Spec Viewer

Manual: [17-spec-viewer](../manual/en/17-spec-viewer.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| V1 | Open a spectrum each way: `open_spectrum` `path`, `downloaded_observation_id` (and `file`), `fromViewer: "fits"`; `find_spectrum_files`; `open_vospace_file` `viewer: "spec"`. | Each opens as a source; `get_spec_view` lists it with `file` and `identity`. |
| V2 | One of each reader: HST STIS `_x1d`, ESPaDOnS (several spectra in one file), SPIRou, a JCMT spectrum, a CSV and an ECSV, an SDSS spectrum by its DataLink link. | Each opens with the right units, medium and frame said (`get_spec_view`); ESPaDOnS offers its choices. |
| V3 | A file that does not say its medium or units: `set_spectrum_facts`. | The fact is said, by the assistant; the plot moves as the manual says. |
| V4 | `set_spec_view` `spectralUnit` Å, nm, µm, Hz, GHz, then a velocity axis `get_spec_view`'s `velocityAxes` offers (radio and optical, LSRK); `fluxUnit`; `range`; `fluxRange` and `autoFlux`; `band`; `smooth`; `showUncertainty`. | Each shows; `get_spectrum` values agree with the unit. |
| V5 | `list_line_lists`; a line list on; a redshift. | Lines drawn where the list says, moved by (1 + z). |
| V6 | `annotate_spectrum` `qa74 line`; `list_spectrum_annotations`; `select_annotation` `viewer: "spec"`; `remove_annotation`. | Shown, listed, picked out, gone. |
| V7 | `export_spectrum` data CSV and ECSV, then the figure (ask); **(person)** the Export sheet's figure, zoomed in, with a band selected, several labelled marks close together and a line list on. | Files; opened again in Spec Viewer, the same values. The sheet starts on View on screen; the figure is the zoom, flux too, the band drawn and in the legend, every label written. |
| V8 | `get_spec_image`; `close_spectrum`. | The picture; the source gone. |
| V9 | **(person)** Spec Viewer's Add to Project menu with 16293-2422 open, then Remove from Project in Remote Analysis. | It goes into the project; it comes out; the file stays. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| V-B1 | A photometry table (drawn log–log) with a zero, a negative and a missing flux, and one band only. | No crash; the plot leaves out what a log axis cannot draw, and says so (a past crash: a log scale with nothing to bound it). |
| V-B2 | A spectrum with wavelength descending, duplicates, one point, all-NaN flux. | Opens or refuses, said; no crash. |
| V-B3 | A spectrum of a million points. | Opens with binning; `get_spectrum` `maxPoints` honoured. |
| V-B4 | Å → Hz → Å with `get_spectrum` at each step. | The values come back as they were. |
| V-B5 | A file that names no rest: `velocityAxes`; then `velocityFrom` a line mark; then `velocityFrom` on a source with no line mark. | None offered; then km/s from that mark; then refused, naming `annotate_spectrum`. |
| V-B6 | Two sources with one title; a key by an index past the last. | The shared key is refused naming both and "Spec Viewer"; the index refused. |
| V-B7 | CSV with a BOM, with CRLF, with semicolons; units like `ERG/S/CM2/A`. | Each opens, or says what it could not read. |
| V-B8 | A photometry table; a FITS image. | Opened as photometry; as an image source, said. |
| V-B9 | `export_spectrum` twice with one name. | Never over the first. |
| V-B10 | A fact that conflicts with the file (vacuum on a file that says air). | Said as overridden, by the assistant; the file's own value still shown as read. |

## P — Remote Analysis: projects and analyses

Manual: [18-remote-analysis](../manual/en/18-remote-analysis.md). Handouts 71 and 72 have the cases in depth;
this track runs the whole screen once, and breaks it. **At most six new runs.** A run with the same inputs
answers the earlier one, so repeating one is free.

**Works**

| # | Steps | PASS if |
|---|---|---|
| P1 | `list_projects`; `create_project` `qa74-project` on this Mac; `open_project`; `update_project` its notes. | Made, open, changed; the screen agrees. |
| P2 | `add_to_project` a `path`, a `downloaded_observation_id`, a `source` open in Spec Viewer. | Each a member, said by the bar. |
| P3 | `get_analysis_view`; `set_analysis_view` `panel`, `analysesPart`, a unit. | The panes and the view as on screen. |
| P4 | `get_compute_env`; `verify_compute_env`; `suggest_analysis_images`; `list_analyses`. | The image and its state; the seven analyses. |
| P5 | `check_analysis` each analysis on a fitting source. | Ready, or what is missing, with the calls that fix it. |
| P6 | Run each of the seven once, within the budget, on data that suits it: Baseline then Line moments on its product (16293-2422), Fit line profile, Normalize continuum, Stack epochs and Radial velocity (ESPaDOnS or SPIRou epochs), Template redshift (a quasar with a known z). | Each result as the manual says, each value with its σ; Template redshift within a few σ of the known z. |
| P7 | `list_analysis_runs`; `get_analysis_run`; `get_analysis_code`; `export_analysis_table`; `export_analysis_run`. | The runs; one in full; its code; the files. |
| P8 | `add_to_project` `run` a product; call it again. | One member, selected the second time. |
| P9 | `copy_project_to_storage` `qa74-project`; `remove_project_from_mac` its Mac copy. | In storage; gone from this Mac, still in storage. |
| P10 | Clean-up: `delete_analysis_run` your runs in `qa74-project`; `delete_project` it. | As `permissions` says; nothing of 16293-2422 touched. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| P-B1 | Every analysis with a band outside the spectrum, of zero width, in the wrong units. | Refused before any run, saying why. |
| P-B2 | Baseline with exclude windows that hold no channels. | Refused (invalidArgument), not a failed job. |
| P-B3 | Stack epochs of one air and one vacuum spectrum; Radial velocity with one spectrum. | Air put in vacuum, said; one spectrum refused. |
| P-B4 | A project title `""`, 300 characters, `"a/b"`, `"🌟"`, and one a storage project already has. | Refused or kept, said; never a clash with the existing one. |
| P-B5 | A member whose file is deleted, then `open_project` again; `add_to_project` `missing` to find it. | The member shows as missing; found again. |
| P-B6 | `close_project` while a run of it is going. | The run ends and is kept with its project. |
| P-B7 | Remove from Project, then the bar's Put It Back. | The member returns as it was: id, choice, facts. |
| P-B8 | `set_analysis_view` `source` a title two sources share. | Refused naming both and "Remote Analysis". |
| P-B9 | A storage product open in Spec Viewer by `open_vospace_file`, then `add_to_project` `run` of the same product. | One member; Spec Viewer's source still works. |
| P-B10 | **(person)** Sign out while a run is going; sign in again. | The tile locks; the run finishes or stops, said; nothing lost. |

## T — Storage and the sync

Manual: [09-storage](../manual/en/09-storage.md), [14-settings ▸ Storage](../manual/en/14-settings.md#storage).

**Works**

| # | Steps | PASS if |
|---|---|---|
| T1 | `get_storage_quota`; `list_vospace_path` home; `get_vospace_node` a file; `show_storage_folder` a deep folder. | Quota as the Portal card says; the folder; the node; the screen there. |
| T2 | `create_vospace_folder` `verbinal-qa-74`; `upload_text_to_vospace` `notes.txt`; `read_vospace_file` it, then with an offset. | Made; uploaded; the text back; the slice. |
| T3 | `upload_file_to_vospace` a small file (the person chooses); `download_vospace_file` it (ask where). | The same bytes (the node's size; open both). |
| T4 | `set_vospace_acl` on `verbinal-qa-74`, group read, then back. | Changes and returns; waits as the sharing kind says. |
| T5 | `open_vospace_file` a FITS image, a cube and a spectrum (`viewer`). | Each in its viewer, known by its `vos:` identity. |
| T6 | `list_storage_kinds`; `sync_storage`; `list_sync_conflicts`. | The kinds the person keeps there; a sync; none or each with why. |
| T7 | Pause the sync from the bar (`pause_activity`), `sync_storage`, `resume_activity`. | Paused, it says so and syncs nothing; resumed, it goes on. |
| T8 | **(person)** Settings ▸ Storage: turn one kind on (Saved queries), sync, read its folder; turn it off. | Its folder fills; off, the files stay. |
| T9 | Clean-up: `delete_vospace_node` `verbinal-qa-74`. | As `permissions` says; only yours. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| T-B1 | In `verbinal-qa-74`, upload files named with spaces, accents, `#`, `%`, `?`, `+`, 255 characters, a leading dot. | Each uploads and lists by its name, or is refused saying why. |
| T-B2 | A folder 20 deep; list and delete it. | Works. |
| T-B3 | Upload the same name twice with different text. | Replaced or refused as `man` says; said either way. |
| T-B4 | A 0-byte file up and down. | Works. |
| T-B5 | `read_vospace_file` past the end; `get_vospace_node` a path that is not there; a path with `../`. | Said; never outside the person's home. |
| T-B6 | Two files of one name from two folders, opened in Spec Viewer (handout 72 I1), then a sync. | Two sources, each its own; the sync does not change either. |
| T-B7 | Download a file twice into Downloads. | The second takes a new name. |
| T-B8 | A folder with thousands of items (`.verbinal/manifests` if there). | Lists within seconds; scrolling stays smooth (the person). |
| T-B9 | After an upload, the Storage card's reload and `get_storage_quota`. | Both show the new usage. |
| T-B10 | **(person, second Mac)** Change one saved query on each Mac before either syncs: the text on one, the same text differently on the other. | One field: both kept. The same field: storage's stays, this Mac's waits in Conflicts; `resolve_sync_conflict` proposes; the choice is the person's. |
| T-B11 | **(person)** Pause the sync, quit Verbinal, open it. | Still paused, said, until Resume. |

## K — Portal, batch jobs, Image Discovery

Manuals: [06](../manual/en/06-portal-sessions.md), [07](../manual/en/07-batch-jobs.md), [08](../manual/en/08-image-discovery.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| K1 | `get_platform_load`; the cards (`capture_view`). | The rings as the numbers; GPU says "Not reported" or its numbers. |
| K2 | `list_sessions`; `get_session`; `get_session_events`; `get_session_logs`. | Every session, its state; events and logs. |
| K3 | `list_session_types`; `list_session_images` by type and project; `list_recent_launches`. | As the cards show. |
| K4 | `show_launch_form` each tab, then with an `image`; `list_ui_targets`; a list longer than 12 (`open_ui`, `select_ui`). | The form, every control named; the searchable panel; nothing launches. |
| K5 | With the person's yes: `launch_session` a small notebook `qa74-nb`; `renew_session`; `open_session` (ask); `delete_session`. | Launches, renews, opens, goes. |
| K6 | `list_headless_jobs`, filtered by phase and name, then `cursor`; `get_headless_job`; `get_headless_job_logs`; `get_headless_job_events`; `list_job_history` `failedOnly`. | Newest first; `total` and `counts` cover all; `next` while more; history with why. |
| K7 | `search_packages` "astropy"; `find_images_with_packages` astropy and numpy; `describe_image`; `get_image_manifest`; `list_probe_failures`; `get_probe_logs`. | Packages; images with both; versions; failures with reasons. |
| K8 | `search_image_registry` "astro"; `list_my_images`; with the person's yes `add_registry_image` then `remove_registry_image`. | Found; listed; added in the Added tab; removed. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| K-B1 | `launch_session` names of 1 character, 100, with spaces, with accents; cores and RAM past what CANFAR offers. | Refused before anything starts, each saying why. |
| K-B2 | At the session limit, `launch_session`. | Refused: the limit, as the form shows it. |
| K-B3 | `renew_session`, `get_session`, `delete_session` an unknown id; `delete_session` a pending one of yours. | Said; the pending one goes. |
| K-B4 | `delete_session` of a desktop app you launched in a session (if any). | The app goes (a past bug left apps running and answered 200). |
| K-B5 | `list_headless_jobs` with a made-up `cursor`, `contains` `".*["`. | Refused or none, said. |
| K-B6 | `find_images_with_packages` no packages, twenty, a version constraint; `describe_image` an unknown image; `add_registry_image` an invalid name. | Each said. |
| K-B7 | **(person)** Batch Jobs with many jobs: filter by typing, Show 500 More. | The sheet stays responsive (a past bug froze it with 10,000 jobs). |

## X — Remote Compute

Manual: [10-remote-compute](../manual/en/10-remote-compute.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| X1 | `get_compute_state`; `get_compute_config`; `get_compute_view`; `list_compute_runs`; `show_compute_run`. | State, image, size; the runs, who sent them. |
| X2 | `set_compute_snippet` a line of Python. | In the Run box; nothing runs. |
| X3 | With the person's yes: `run_code` Python `print(1+1)`, then Bash `echo $((2+2))`; `run_code_output`. | `2` and `4`; listed as the assistant's. |
| X4 | With the person's yes: `start_compute`, then `stop_compute`. | Starts; the stop applies or waits as `permissions` says. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| X-B1 | A syntax error; an exception; `import sys; sys.exit(3)`. | Each said, with the error and exit code. |
| X-B2 | A loop that never ends. | Times out, said; the session then runs the next code. |
| X-B3 | 10 MB of output; unicode output. | Cut with how much was cut; unicode intact. |
| X-B4 | Two `run_code` at once. | Both answer, or the second waits, said. |
| X-B5 | Write a file in one run, read it in the next. | As the manual says the session keeps it, or not. |
| X-B6 | **(person)** Type `print('a')` in the Run box with quotes typed. | The quotes stay straight; it runs. |

## W — Workflows and the AI Guide

Manuals: [11](../manual/en/11-workflows.md), [13](../manual/en/13-ai-guide.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| W1 | `list_workflows`; `get_workflow` a template; `use_workflow` it as `qa74-wf`; `set_workflow_step` step 1 done; `update_workflow`; `save_workflow` `qa74-mine`. | The templates; a copy; the step; the change; the new one. |
| W2 | `list_guide_tools`. | The person's guides, the standing rules among them. |
| W3 | **(person's word only)** `add_guide_tool` `qa74-note`; `set_tool_description` one tool; then `delete_guide_tool` and `clear_tool_description`. | Each waits in Pending, always. |
| W4 | Clean-up: `delete_workflow` both. | As `permissions` says. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| W-B1 | `save_workflow` with no steps, 500 steps, a template's name, Markdown with a script tag. | Refused or kept, said; the script shown as text. |
| W-B2 | `set_workflow_step` −1, past the last, on a template. | Said; a template is never changed. |
| W-B3 | `use_workflow` twice with one name. | The second says it exists, or takes a new name. |
| W-B4 | `add_guide_tool` named like a real tool (`describe_app`). | Refused. |

## G — The Mac app (mostly the person)

Manuals: [01](../manual/en/01-getting-started.md), [14](../manual/en/14-settings.md), [the menus](../manual/en/a-shortcuts-and-menus.md).

**Works**

| # | Steps | PASS if |
|---|---|---|
| G1 | Every Settings section, every control, against the manual's table. | Each is there and does what the row says. |
| G2 | Every menu item and shortcut in the appendix: ⌘0–⌘9, ⌘, ⇧⌘E, ⌘B, ⌘?, View's zooms in the FITS Viewer, Help's items. | Each goes where it says; the signed-out ones ask to sign in. |
| G3 | Home at full width, then narrowed: four tiles a line, three, two; Addons last; leaving a narrow Home widens the window. | As the manual says. |
| G4 | Every screen at its smallest window (Home 460 pt wide, the others 900) and full screen; `capture_view` each. | Nothing clipped or overlapping; sheets fit. |
| G5 | Sign out; every tile that needs an account locks; sign in with Remember me off; let the session expire (or sign out from the CADC website). | Locks and unlocks; at expiry, "Your CADC session ended. Sign in to continue.", then back where you were. |
| G6 | Language ▸ Français, Restart Now; every screen and Settings. | All in French; nothing clipped; numbers with French decimals. |
| G7 | Dark and Light; Increase contrast; Reduce motion. | Every screen readable; with Reduce motion nothing spins on Portal's cards. |
| G8 | VoiceOver on Home, Search and Portal; Tab through the launch form. | Every control read by its name; Tab reaches each. |
| G9 | File ▸ Export All… | The bundle. |

**Break it**

| # | Steps | PASS if |
|---|---|---|
| G-B1 | Wi-Fi off. Visit every screen; run a search; open storage; come back online. | Each says it is offline; nothing hangs; work resumes by itself. |
| G-B2 | Sleep the Mac during a download, then wake. | The download goes on or says why, with Retry. |
| G-B3 | Sign out during a download, a sync, a Move and a run. | Each stops or finishes, said; nothing half-written. |
| G-B4 | Close the main window with Settings open; reopen from the Dock. | Settings closes with it; the window comes back. |
| G-B5 | Quit while a sync runs; open. | The sync goes on from where it was. |
| G-B6 | In French, type `0,5` in every number field you find (a radius, a cutout size, cores). | Taken as one half, or refused saying the form. |
| G-B7 | Two displays: move the window between them; a sheet on the second. | Hints and sheets follow the window. |

## Z — Sweeps across the app

**Works**

| # | Steps | PASS if |
|---|---|---|
| Z1 | **Parity.** On every screen, each control in `list_ui_targets` against [the parity doc](../agent-ui-parity.md). | Every control has a tool, or is the person's by design. A control with neither is a finding. |
| Z2 | **Words.** Every refusal met in every track. | Names the screen it is about and a tool that helps; never another screen's name; nothing from inside the code (§4). |
| Z3 | **The log.** `get_session_log` of a whole track. | Every call; every write with its `why`; every slow reply with a `timing` block; `explain_log_entry` explains five chosen at random. |
| Z4 | **(person) Persistence.** Note what is open and set; quit; open. | Recent files, Settings, notes, marks, bookmarks, workflows and paused work are back, and the session goes on, as the manual says. For the rest (open tabs, the project open, what waits in Pending), record what returns: the manual is the oracle, and a difference either way is a finding. |
| Z5 | **(person) Speed.** Time each screen's first opening after launch, a search of thousands of rows, ten FITS tabs, Activity Monitor's memory before and after. | Each under a few seconds, or with a progress line; memory falls back when tabs close. |
| Z6 | **Privacy.** `export_session_log` and read it; Settings ▸ AI Agent ▸ Recent Activity; `describe_app`. | No password, token, cookie or secret anywhere; Recent Activity shows no arguments. |
| Z7 | **One fact, two places.** Storage card and `get_storage_quota`; Batch Jobs card and `list_headless_jobs` counts; Platform Load card and `get_platform_load`; a Research badge and `list_vospace_path`. | Each pair agrees. |

---

## 6. Bugs found before, to check again

Each was fixed; each has been known to come back.

| Bug | Where it is checked |
|---|---|
| Every tool's reads hung after `open_ui` on Verbinal's own right-click menu | A-B11 |
| An unknown argument's refusal did not say where to look | A-B2 |
| A hint bubble covered an open menu's items | A-B10 |
| Opening a Research file in a viewer cancelled itself | R-B10 |
| The stretch sliders re-rendered on every move and froze the window | F-B8 |
| Downloads from storage shared one name; a viewer's file was replaced (`e9dde770`) | F-B11, T-B6 |
| A log scale with nothing to bound it crashed the plot | V-B1 |
| A key two sources share named the wrong screen (`2e2ea372`) | V-B6, P-B8 |
| A run's storage product was added twice (`6ff41f3d`) | P8, P-B9 |
| Baseline's empty windows failed the job instead of refusing | P-B2 |
| The sync wrote one change three times (the URL cache) | T6, T-B10 |
| Batch Jobs froze with 10,000 jobs | K-B7 |
| Deleting a session left its desktop apps running | K-B4 |
| Quotes typed in a code box turned curly | S-B10, X-B6 |
| An expired session did not ask to sign in | G5 |
| Home could not narrow below 900 points; tiles squeezed instead of wrapping | G3 |
| A figure began on the band or the mark, not the view; it left the band out and dropped close labels | V7 |
| A call with `{}` was answered in the decoder's words, "DecodingError.keyNotFound … CodingKeys" (74-A-1) | A-B1 |
| A viewer's read with nothing open said "empty" and not what opens one (74-A-2) | A-B4 |
| A radius of 0 ran; −1 and 180 went to CADC, answered 500 and asked three times (74-S-1, S-2) | S-B3 |
| `SELECT … ; DROP TABLE x` was read as a column "DROP" (74-S-3) | S-B6 |
| A view change given a `why` was refused, and the change with it (74-S-5) | Z3 |
| The activity banner was a button named "AI agent used get_saved_query" | Z1 |
| A bulk note update took a made-up id and one given twice as "Update notes on 3 observations" (74-R-1) | R-B3 |
| Note tags were kept as given: `" , "`, `""`, `"x "` (74-R-2) | R-B2 |
| Every tool stopped answering after `open_settings` MCP Clients (74-A-3: once on `cc080137`, not on `eadc802f`) | A5 |
| A sync's timing named its last request, 0.2 s, not its 20 s one; the bar said "app" of an assistant's sync (74-A-4) | A8 |

## 7. The report

One report per track, as plain text, at `docs/plans/qa-74-<track>-<YYYY-MM-DD>.txt` (for example
`qa-74-V-2026-11-19.txt`), dated by the track's first session. **Write as you go:** each case's line as soon as the case ends, in
the session's own small file, so a session that stops keeps what it did, and the next begins at the first
case without a verdict ([handout 75](./75-qa-run-2.md) §2).

1. **Header:** the track; `buildCommit` and `serverVersion`; the session id; the date; your model; the
   person's permissions as `get_current_view` gave them.
2. **Every case:** its id, PASS / FAIL / BLOCKED / SKIPPED, one line.
3. **Each finding**, numbered `74-<track>-<n>`:
   - **Severity:**
     - **S1:** a crash, a hang, data lost or wrong, a secret shown, or the person's things changed unasked;
     - **S2:** a feature that does not work, a wrong result, or a tool and the screen disagreeing;
     - **S3:** words that mislead, a control with no name, a slow reply with no `timing`, or a parity gap;
     - **S4:** clipping, alignment, a typo, a translation.
   - **The case,** and the steps to make it happen again, the fewest that do.
   - **Expected,** and which oracle (§4) says so.
   - **What happened:** the tool's JSON (trimmed), the `logToken` and what `explain_log_entry` says, and a
     `capture_view` when it is about the screen.
   - **How often:** every time, sometimes (n of m), or once.
4. **Outside the cases:** anything else you noticed (a tool that misdescribes itself, an odd delay).
5. **Clean-up:** everything you made, and whether it is gone. Anything still in Pending stays for the
   person.
6. **Not run,** and why.
