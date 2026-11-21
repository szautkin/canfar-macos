# QA 76 · S — Search, ADQL and catalogues

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [02-search](../../manual/en/02-search.md).
**Reports:** `reports/S-<date>-<HHMM>.txt`. **Time:** two sessions of 45 min. **Allocation:** none.
**The person:** S-B10, S-B11 and the typed cone of S-B3.

## What we want to know

That a search finds what CADC has — across RA 0, at the pole, in any unit and time format — and that what
the form, the editor and the tools say about it agree.

## Status, 2026-11-20

- **Done, do not run again** (`../qa-74-S-2026-11-18.txt`, `../qa-75-fixes-2026-11-19.txt`): S3, S13; S-B3
  and S-B6 (their fixes passed: radius, one statement, the row cap); S-B1's `""`, `"   "`, `"  M31  "` and
  an unknown name; S9's VizieR search.
- **Done, do not run again** (`reports/S-2026-11-20-2034.txt`): S1 (CADC refused TIC 261136679, Sesame
  placed it), S5, S7, S9 PASS; S2's narrowing; S4's sort, filter, columns and units.
  - **76-S-1** (S2): the form said 0.02°, the query searched 1′. Every name of two words lost the Radius
    field: "SN 2023ixf" searched 1′, and "NGC 1275" would have been read as 1275°.
  - S2: a band ticked after JWST cleared JWST, though JWST is infrared, and the search ran over every
    collection.
  - S4: page 1 of a one-page result showed page 0 unsaid.
  - S8: `validate_adql_query` was not sent: the form's query is 2885 characters, over rule 15's limit.
  - S6 FAILED to run: CADC did not answer a TOP 1 query over every SDSS plane in 2 minutes (F's TAP query
    timed out the same evening). Verbinal waited and said so; the query is too slow, not wrong.
  - Not a bug: no window was showing after S1. `open_ui Main Window` brings back a window that is closed,
    minimized or hidden. It cannot reach one on another desktop or a locked screen, so the agent asked.
- **Fixed in `f01848ca`:**
  - A radius after a name needs its unit (`NGC 1275 5'`). The name alone goes to the resolver.
  - A tick on the left keeps the ticks to its right that still go with it, in the panel and
    `set_search_form`.
  - A page past the last says so in `note`.
  - `validate_adql_query` with no `adql` checks the ADQL editor's text.
- **Session 2:** the checks below (S2b, S4b, S6b, S8b), then S10–S12, then the Break it rows as time allows.
  **(person):** S-B3's typed cone, S-B10, S-B11.

## Cases

| # | Steps | PASS if |
|---|---|---|
| S1 | `resolve_target` a name CADC's resolver cannot place but Sesame can. Try at most three (an obscure catalogue designation); say which. | Coordinates, and the answer says Sesame placed it. If all three resolve at CADC, PASS on that, with their names. |
| S2 | `set_search_form` a target and radius, then a collection, then an instrument, with `get_data_train_options` between; then change the collection upstream; a time range; a spectral band; `execute: true`. | The options narrow at each step; the upstream change clears what no longer fits; results come, the count as `get_current_view` says. |
| S4 | `get_search_results`; `set_results_view` sort, a column filter, page 2, 50 a page, hide a column, a unit switch; `resetColumnVisibility`. | The table follows each; `get_search_results` agrees with `list_ui_targets`. |
| S5 | `open_observation_detail` a row; `get_observation_caom2`, `get_data_links`, `get_preview_image`. | The detail sheet; the record; each link says `atCADC`; a preview. |
| S6 | An SDSS row: `search_observations` `adql` `SELECT TOP 1 Plane.publisherID FROM caom2.Plane AS Plane JOIN caom2.Observation AS Observation ON Plane.obsID = Observation.obsID WHERE Observation.collection = 'SDSS'`; `get_data_links` it. | `atCADC: false` and sdss.org's link; no CADC URL built by hand. |
| S7 | `quick_search` a cell's value. | A new search on it. |
| S8 | `select_search_tab` `adql`; `set_adql_editor` `generateFromForm`; `validate_adql_query`; `execute_adql_query`; `describe_tap_schema` the observation table. | The form's ADQL; valid; rows; the columns, types and joins. |
| S9 | `check_catalogue_mirrors`. | Each mirror's state, as Settings ▸ Endpoints shows it. |
| S2b | **Session 2.** `set_search_form` target `SN 2023ixf`, `searchRadius` 0.02, collections `JWST`; then bands `Infrared`; `get_search_form`. Then target `NGC 1275 5'`, `searchRadius` 0, and `get_search_form` again. | JWST stays ticked after the band. `generatedADQL` has `CIRCLE(… 0.02)` and the JWST test, then `CIRCLE(… 0.0833…)`, 5′, around NGC 1275. |
| S4b | **Session 2.** On a result of one page: `set_results_view` `page` 1. | `currentPage` 0, and `note` says page 1 is past the last. |
| S6b | **Session 2.** S6's query with a cone, which the archive answers quickly: `search_observations` `adql` `SELECT TOP 1 Plane.publisherID FROM caom2.Plane AS Plane JOIN caom2.Observation AS Observation ON Plane.obsID = Observation.obsID WHERE Observation.collection = 'SDSS' AND INTERSECTS(CIRCLE('ICRS', 202.4696, 47.1952, 0.1), Plane.position_bounds) = 1` (M51); then `get_data_links` of its row. No row: the same around M101 (210.8024, 54.3488); then SKIPPED. | `atCADC: false` and sdss.org's link; no CADC URL built by hand. |
| S8b | **Session 2.** After `generateFromForm`: `validate_adql_query` with no arguments. | `editor: true`, and the editor's query checked. |
| S10 | `list_recent_searches`; `load_recent_search`; `rename_recent_search` to `qa74-recent`; `save_query` `qa74-query`; `list_saved_queries`; `get_saved_query`; `update_saved_query`; `run_saved_query`; `load_saved_search`. | Each does what it says; the names show on screen. |
| S11 | `export_search_results` CSV, then VOTable (ask where). Verbinal's tools only (rule 3): read the rows written from each answer. | Files in Downloads, each with as many rows as the results. |
| S12 | `cancel_search` during a wide search; `reset_search_form`; `refresh_data_train`. | Stopped, said `cancelled`; the form empty; the data train reloaded. |
| S-B1 | `resolve_target` with the rest of the Text inputs (rules): `"ω Cen"`, `"🌟 star"`, `"عربى"`, `"O'Brien \"x\""`, `"a/b"`, `"../x"`, a newline, `"%20"`, `"#1"`. | Found, or not found said; nothing crashes. |
| S-B2 | A cone across RA 0: centre RA 359.95, Dec 0, radius 0.2°. | Rows from both sides of 0h; the ADQL wraps. |
| S-B4 | A reversed time range; `2023-02-29`; a future range; one range as MJD and as ISO. | Refused or swapped, said; the invalid date refused; the future gives none; MJD and ISO the same rows. |
| S-B5 | A spectral band in nm, then the same band in Hz. | The same rows. |
| S-B7 | Sort by every column of a result with empty cells; filter with `🌟`; page past the last; export a result of 0 rows. | Empty cells sort together; no crash; an empty page or a refusal; a header-only file or a refusal. |
| S-B8 | `export_search_results` twice with one name. | The second takes a new name; the first is never written over. |
| S-B9 | `save_query` named `""`, 300 characters, `"a/b"`, and twice with one name. | Refused, or taken and shown whole; the second save says it exists or replaces it, as `man` says. |
| S-B3 | **(person)** Type `10.68 41.27 180deg` in Search's target and search. | Nothing sent, not even to the name resolver; the reason shows where a search's error does. |
| S-B10 | **(person)** Type `'M31'` in the ADQL editor. | The quotes stay straight; the query runs. |
| S-B11 | **(person)** Every catalogue mirror off in Settings ▸ Endpoints; then `vizier_cone_search`. | It says no mirror is on, naming the setting. Mirrors put back. |

## Clean-up

`delete_saved_query` `qa74-query`; `remove_recent_search` `qa74-recent`; the exported files stay in
Downloads, listed in the report.

## Watch

A count on screen that differs from `get_current_view`; an export whose rows or units differ from the
table; a refusal the editor gives that the tool does not, or the reverse.
