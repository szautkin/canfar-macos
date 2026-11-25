# QA 81 · S — Search

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [02-search](../../manual/en/02-search.md).
**Reports:** `reports/S-<date>-<HHMM>.txt`. **Time:** one session of 10 minutes. **Allocation:** none.
**The person:** their cases are in [the person's cases](./persons-cases.md).

## Status, 2026-11-24

- QA 80's S ran on `468de60f`: S-B4b, S11b, S-B9b PASS. 80-S-1: `delete_saved_query` said it waits, and
  the queries the session saved were deleted at once — rightly, as an assistant's own; the description now
  says so (`f42c5898`). Z found 80-Z-3 on Results: eight buttons with no name, the empty cells of Proposal
  ID and P.I. Name (`4cdefe94`).
- **Session 1:** S-B9c, S-Z3c.
- **Run 2026-11-24** (`reports/S-2026-11-24-1730.txt`, `4a6a2ebe`): S-B9c, S-Z3c PASS.

## Cases

| # | Steps | PASS if |
|---|---|---|
| S-B9c | **80-S-1.** `man` `delete_saved_query`; `get_current_view` `permissions`. Then `save_query` `qa81-s1` (any ADQL); `delete_saved_query` it; `get_session_log` for that call. | The description's last sentences: its own kind, "Remove notes and saved things on this Mac", and "When all it removes is what an assistant made, it is of the kind "Remove what an assistant made" instead: …", each with what the person's setting does with it now. The delete goes as the second says, and the log's rule names "Remove what an assistant made". |
| S-Z3c | **80-Z-3.** `set_search_form` target `M31`, `searchRadius` 0.01, `execute: true`; `select_search_tab` results; `list_ui_targets`. | `unnamed` is 0. A cell with no value is a button named "<column>: no value" ("Proposal ID: no value"); one with a value is named by it. If no row on the page lacks a Proposal ID or P.I. name, say so and give the count of rows read. |

## Clean-up

`qa81-s1` deleted (S-B9c). Reset the form (`reset_search_form`).
