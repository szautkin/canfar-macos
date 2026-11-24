# QA 80 · S — Search

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [02-search](../../manual/en/02-search.md).
**Reports:** `reports/S-<date>-<HHMM>.txt`. **Time:** one session of 10 minutes. **Allocation:** none.
**The person:** S-B3, S-B10, S-B11.

## Status, 2026-11-21

- QA 79's S is done but for these: the checks of `5872b64a`'s fixes, which no session ran, and the person's.
- **Session 1:** S-B4b, S11b, S-B9b. **(person):** S-B3, S-B10, S-B11.
- **Run 2026-11-21** (`reports/S-2026-11-21-2039.txt`, build `468de60f`): S-B4b, S11b, S-B9b PASS.
  80-S-1 (a delete said it waits; the queries an assistant saved were deleted at once, rightly):
  the descriptions say so, `f42c5898`. The person's S-B3, S-B10, S-B11 move to QA 81.

## What we want to know

That a date the calendar has not got, or a range written backwards, is refused in words before a search; that
an export says what it wrote; that a second saved query of one name is said, both kept.

## Cases

| # | Steps | PASS if |
|---|---|---|
| S-B4b | `set_search_form` target `M31`, `searchRadius` 0.02, `observationDate` `2023-02-29`; then `observationDate` `2021-01-01..2020-01-01`; then `2024-02-29`. | The first refused: "observationDate: The calendar has no 2023-02-29: check the day and the month". The second: "observationDate: “2021-01-01..2020-01-01” runs backwards: give the earlier date first, 2020-01-01..2021-01-01". Neither searched. 2024-02-29, a leap day, taken. |
| S11b | A search of a few rows in the table: `set_search_form` target `M31`, `searchRadius` 0.01, `execute: true`. Then `export_search_results` `votable`; then `csv`. | The VOTable's answer: "N rows × M columns: every column of the query, as CADC wrote it", N the results' count. The CSV's: "N rows × K columns: the columns shown…", "1 row" when there is one. |
| S-B9b | `save_query` `qa80-dup` twice, the same ADQL; then `delete_saved_query` both. | The second answer: "Save query: qa80-dup; a query of that name is saved already, <the first's id>: both are kept". |
| S-B3 | **(person)** Type `10.68 41.27 180deg` in Search's target and search. | Nothing sent, not even to the name resolver; the reason shows where a search's error does. |
| S-B10 | **(person)** Type `'M31'` in the ADQL editor. | The quotes stay straight; the query runs. |
| S-B11 | **(person)** Every catalogue mirror off in Settings ▸ Endpoints; then `vizier_cone_search`. | It says no mirror is on, naming the setting. Mirrors put back. |

## Clean-up

Both `qa80-dup` queries deleted (S-B9b). The exported files stay in Downloads, listed in the report.
