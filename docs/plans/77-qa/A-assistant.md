# QA 77 · A — the assistant's surface

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/A-<date>-<HHMM>.txt`.
**Time:** one session, 15 minutes. **The person:** nothing.

## Status, 2026-11-21

- **Session 1** (`reports/A-2026-11-21-1151.txt`): the standing rules read and listed. Stopped at A2: the
  activity bar said "2 assistants" (QA 76 rule 12).
  - **77-A-1** (A1): a name nothing is called was told "no single element is called …; these are on screen",
    the words for two equal matches. The fix of 76-A-1 chose its words by whether candidates came back, and
    candidates come back with every miss. **Fixed in `c7904446`:** a tie is told apart from a miss.
- **Session 2:** first the person closes the other assistant (Settings ▸ AI Agent ▸ Connected Assistants).
  Then A1 again, and A2–A5.

## What it checks

- **76-A-1** (`e5c8cd3b`): `point_at_ui` at a target that is not there said "see `missing`", which its
  answer does not have, and named no tool. Hint words past 280 characters drew a tall bubble.
- **76-A-3** (`e5c8cd3b`): right after `navigate_to` Storage, one `list_ui_targets` held every tool for 4
  min 24 s. A read of the screen now stops at 3 s, and a slow one names its slowest element (`slowRead`).
- **74-A-4** (`30c6a54b`): a 41 s `sync_storage` was told as "CANFAR storage answered in 0.2 s", its last
  request; and the activity bar said the app ran a sync an assistant asked for.
- **Whole numbers** (`81010463`): 1.5 sent for a whole number was answered "the arguments are not JSON",
  for every tool.

## Cases

| # | Steps | PASS if |
|---|---|---|
| A1 | `point_at_ui` `{"target":"qa77-no-such-control"}`. | `pointed: false`, saying: "nothing on screen is called "qa77-no-such-control": list_ui_targets lists what is, and navigate_to or open_settings goes elsewhere". No "see `missing`". |
| A2 | `list_ui_targets`; `show_ui_hints` with one hint on a target it lists, its `text` 300 characters long (a sentence repeated); `capture_view` `maxPixels` 768; `clear_ui_hints`. | Not refused. The bubble's words end in "…", cut at 280 characters, and the bubble does not run off the window. |
| A3 | Say so first, then `navigate_to` storage; `list_ui_targets` three times, a few seconds apart. Then `open_ui` a Storage row's right-click menu, and `list_ui_targets` at once. | Each `list_ui_targets` answers within 5 s. The right-click menu is refused as the person's, and the next call answers. Any `slowRead` in an answer: copy it whole, as a finding naming the screen. If a call takes over 45 s, rule 11 of QA 76: stop, and tell the person. |
| A4 | `sync_storage`; at once `list_activity`. When it ends: its answer's `timing`, if it has one, and `get_session_log` for that call. | `list_activity` says an assistant asked for the sync, not the app. With a `timing` block: its verdict names the slowest request that answered, "(the slowest of N requests …)", and its seconds are the most of any request the log gives for the call. With none (every request fast): PASS on the bar. Sync not set up, or refused: SKIPPED, with what it said. |
| A5 | `set_results_view` `{"page":1.5}`; then `{"page":1e30}`; then `{"page":2.0}`. | 1.5 refused: "`page` is a whole number, not 1.5". 1e30 refused: "`page` is a whole number, not 1e+30". 2.0 taken as 2: whatever the table then says, never "not JSON" or "not a whole number". |

## Clean-up

`clear_ui_hints`; `navigate_to` landing.
