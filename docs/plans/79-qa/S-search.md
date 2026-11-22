# QA 79 · S — Search, ADQL and catalogues

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [02-search](../../manual/en/02-search.md).
**Reports:** `reports/S-<date>-<HHMM>.txt`. **Time:** two sessions of 30 minutes. **Allocation:** none.
**The person:** S-B3, S-B10, S-B11.

## Status, 2026-11-21

- **Done before:** S1–S5, S7, S9, S13; S-B6; S-B1's `""`, `"   "`, `"  M31  "` and an unknown name; S2b, S4b and
  S8's check of the editor (QA 77 S, every fix of `f01848ca`).
- **Done** (`reports/S-2026-11-21-1520.txt`, `reports/S-2026-11-21-1527.txt`): S6b, S8, S10, S12, S-B1, S-B2, S-B5,
  S-B7, S-B8 PASS.
  - **79-S-1** (S11): a VOTable export's answer said nothing of its rows; the CSV's said "1 rows".
  - **79-S-2** (S-B4): 2023-02-29 was searched as 1–2 March, the form still saying 2023-02-29.
  - **79-S-3** (S-B4): a range written backwards went to CADC backwards, unsaid.
  - **79-S-4** (S-B9): a 300-character query name is cut on screen. By design on one line; it now shows
    whole on hover.
  - **79-S-5** (S-B9): a second save of one name made a second query, said as the first.
- **Fixed in `5872b64a`:** dates refused, saying why; a CADC-written export counted; "1 row"; a second save of
  one name says so.
- **Session 3, 10 minutes:** S-B4b, S11b, S-B9b. **(person):** S-B3, S-B10, S-B11; hovering a long name;
  `qa79-recent`'s removal waits in Pending (proposal `4C9D38B6`): yours to apply or reject.

## What we want to know

That a search finds what CADC has — across RA 0, at the pole, in any unit and time format — and that what
the form, the editor and the tools say about it agree.

## Cases

| # | Steps | PASS if |
|---|---|---|
| S6b | S6's query with a cone, which the archive answers quickly: `search_observations` `adql` `SELECT TOP 1 Plane.publisherID FROM caom2.Plane AS Plane JOIN caom2.Observation AS Observation ON Plane.obsID = Observation.obsID WHERE Observation.collection = 'SDSS' AND INTERSECTS(CIRCLE('ICRS', 202.4696, 47.1952, 0.1), Plane.position_bounds) = 1` (M51); then `get_data_links` of its row. No row: the same around M101 (210.8024, 54.3488); then SKIPPED. | `atCADC: false` and sdss.org's link; no CADC URL built by hand. |
| S8 | `select_search_tab` `adql`; `set_adql_editor` `generateFromForm`; `execute_adql_query`; `describe_tap_schema` the observation table. | The form's ADQL; rows; the columns, types and joins. (`validate_adql_query` passed in QA 77 S5.) |
| S10 | `list_recent_searches`; `load_recent_search`; `rename_recent_search` to `qa79-recent`; `save_query` `qa79-query`; `list_saved_queries`; `get_saved_query`; `update_saved_query`; `run_saved_query`; `load_saved_search`. | Each does what it says; the names show on screen. |
| S11 | `export_search_results` CSV, then VOTable. Verbinal's tools only (rule 3): read the rows written from each answer. | Files in Downloads, each with as many rows as the results. |
| S12 | `cancel_search` during a wide search; `reset_search_form`; `refresh_data_train`. | Stopped, said `cancelled`; the form empty; the data train reloaded. |
| S-B1 | `resolve_target` with the rest of the Text inputs (rules): `"ω Cen"`, `"🌟 star"`, `"عربى"`, `"O'Brien \"x\""`, `"a/b"`, `"../x"`, a newline, `"%20"`, `"#1"`. | Found, or not found said; nothing crashes. |
| S-B2 | A cone across RA 0: centre RA 359.95, Dec 0, radius 0.2°. | Rows from both sides of 0h; the ADQL wraps. |
| S-B4 | A reversed time range; `2023-02-29`; a future range; one range as MJD and as ISO. | Refused or swapped, said; the invalid date refused; the future gives none; MJD and ISO the same rows. |
| S-B5 | A spectral band in nm, then the same band in Hz. | The same rows. |
| S-B7 | Sort by every column of a result with empty cells; filter with `🌟`; page past the last; export a result of 0 rows. | Empty cells sort together; no crash; an empty page or a refusal; a header-only file or a refusal. |
| S-B8 | `export_search_results` twice with one name. | The second takes a new name; the first is never written over. |
| S-B9 | `save_query` named `""`, 300 characters, `"a/b"`, and twice with one name. | Refused, or taken and shown whole; the second save says it exists or replaces it, as `man` says. |
| S-B4b | `set_search_form` target `M31`, `searchRadius` 0.02, `observationDate` `2023-02-29`; then `observationDate` `2021-01-01..2020-01-01`; then `2024-02-29`. | The first refused: "observationDate: The calendar has no 2023-02-29: check the day and the month". The second: "observationDate: “2021-01-01..2020-01-01” runs backwards: give the earlier date first, 2020-01-01..2021-01-01". Neither searched. 2024-02-29, a leap day, taken. |
| S11b | A search of a few rows in the table: `set_search_form` target `M31`, `searchRadius` 0.01, `execute: true`. Then `export_search_results` `votable`; then `csv`. | The VOTable's answer: "N rows × M columns: every column of the query, as CADC wrote it", N the results' count. The CSV's: "N rows × K columns: the columns shown…", "1 row" when there is one. |
| S-B9b | `save_query` `qa79-dup` twice, the same ADQL; then `delete_saved_query` both. | The second answer: "Save query: qa79-dup; a query of that name is saved already, <the first's id>: both are kept". |
| S-B3 | **(person)** Type `10.68 41.27 180deg` in Search's target and search. | Nothing sent, not even to the name resolver; the reason shows where a search's error does. |
| S-B10 | **(person)** Type `'M31'` in the ADQL editor. | The quotes stay straight; the query runs. |
| S-B11 | **(person)** Every catalogue mirror off in Settings ▸ Endpoints; then `vizier_cone_search`. | It says no mirror is on, naming the setting. Mirrors put back. |

## Clean-up

`delete_saved_query` `qa79-query`; `remove_recent_search` `qa79-recent`; the exported files stay in
Downloads, listed in the report.

## Watch

A count on screen that differs from `get_current_view`; an export whose rows or units differ from the
table; a refusal the editor gives that the tool does not, or the reverse.
