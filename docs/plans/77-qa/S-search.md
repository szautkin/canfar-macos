# QA 77 · S — Search

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/S-<date>-<HHMM>.txt`.
**Time:** one session, 20 minutes. **The person:** nothing. **Manual:** [02-search](../../manual/en/02-search.md).

## Status, 2026-11-21

**Done** (`reports/S-2026-11-21-1205.txt`): S1–S5 PASS. Every fix of `f01848ca` works as it should.

## What it checks (`f01848ca`)

- **76-S-1:** any last word of a target was read as a radius. The form said 0.02° and the query searched
  1′: "SN 2023ixf" lost the Radius field, and "NGC 1275" would have been 1275°. A radius after a name now
  needs its unit (`NGC 1275 5'`), and only the name goes to the resolver.
- **The data train:** a band ticked after JWST cleared JWST, though JWST observes the infrared, so the
  search ran over every collection. A tick on the left now keeps the ticks to its right that still go
  with it, in the panel and in `set_search_form`, and clears those that do not.
- **A page past the last** showed the last page, unsaid. It now says so in `note`.
- **`validate_adql_query`** could not check the form's query: 2,885 characters, over rule 9's limit. With
  no `adql`, it now checks the ADQL editor's text.

## Cases

| # | Steps | PASS if |
|---|---|---|
| S1 | `reset_search_form`. `set_search_form` target `SN 2023ixf`, `searchRadius` 0.02, collections `["JWST"]`; `get_search_form`. | Resolved near RA 210.91°, Dec +54.31° (in M101). `generatedADQL` has `CIRCLE('ICRS', 210.91…, 54.31…, 0.02)` and the JWST collection. |
| S2 | `set_search_form` bands `["Infrared"]` alone; `get_search_form`. Then bands `["Radio"]` alone; `get_search_form`. | After Infrared, JWST is still ticked. After Radio, JWST is unticked: JWST observes no radio. Either answer may say what it unticked. |
| S3 | `set_search_form` bands `[]`, collections `["JWST"]`, target `NGC 1275 5'`, `searchRadius` 0; `get_search_form`. | Resolved near RA 49.95°, Dec +41.51°: the name alone, "NGC 1275". The Radius field is back to its default, and `generatedADQL` has `CIRCLE('ICRS', 49.95…, 41.51…, 0.0833…)`: 5′. |
| S4 | `set_search_form` target `SN 2023ixf`, `searchRadius` 0.02, `execute: true`; `get_search_results`. Then `set_results_view` `page` one past the last (`get_search_results` gives the pages). | Rows come. The page past the last shows the last, and `note` says: "page N is past the last page, L (0-based): the table shows page L". `currentPage` is L. No rows: the same with collections `[]`, every collection, saying so. |
| S5 | `select_search_tab` `adql`; `set_adql_editor` `generateFromForm`; `validate_adql_query` with no arguments. Then `validate_adql_query` `{"adql":""}`. | `editor: true`, and the editor's query checked: valid, or its problems listed. The empty one refused: "adql is empty: give the query, or leave adql out to check the ADQL editor's text". |

## Clean-up

`reset_search_form`; `select_search_tab` back to the form.
