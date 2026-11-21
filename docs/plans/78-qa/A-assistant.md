# QA 78 · A — the assistant's surface

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/A-<date>-<HHMM>.txt`.
**Time:** one session, 15 minutes. **The person:** nothing, once only one assistant is connected (rule 2).

## Status, 2026-11-21

**Done** (`reports/A-2026-11-21-1426.txt`): A1–A6 PASS. A miss and a tie ("Go Up" in Settings ▸ Endpoints)
are told apart; long words cut at 280; screen reads within 0.12 s; the sync named its slowest request
(20 s of 21) and was the assistant's; whole numbers refused by name.

## What it checks

- **77-A-1** (`c7904446`): `point_at_ui` at a name nothing is called answered "no single element is called
  …; these are on screen", the words for two equal matches. A miss and a tie are now told apart.
- **76-A-1** (`e5c8cd3b`), its other half: hint words past 280 characters drew a tall bubble. They are cut
  with "…".
- **76-A-3** (`e5c8cd3b`): right after `navigate_to` Storage, one `list_ui_targets` held every tool for
  4 min 24 s. A screen read now stops at 3 s, and a slow one names its slowest element (`slowRead`).
- **74-A-4** (`30c6a54b`): a 41 s `sync_storage` was told as "CANFAR storage answered in 0.2 s", its last
  request, and the activity bar said the app ran a sync an assistant asked for.
- **Whole numbers** (`81010463`): 1.5 for a whole number was answered "the arguments are not JSON". QA 77
  C2 saw it fixed for `channel`; here for another tool, with 1e30 and 2.0.

## Cases

| # | Steps | PASS if |
|---|---|---|
| A1 | `point_at_ui` `{"target":"qa78-no-such-control"}`. | `pointed: false`, and the words: "nothing on screen is called "qa78-no-such-control": list_ui_targets lists what is, and navigate_to or open_settings goes elsewhere". Never "no single element". |
| A2 | A tie: `list_ui_targets` on at most two screens (Settings ▸ Endpoints, Storage), and find two buttons with the same name. `point_at_ui` that name; then `show_ui_hints` `{"hints":[{"target":"<that name>"}]}`. None found: SKIPPED, saying where you looked. | `point_at_ui`: `pointed: false`, "no single element is called "<name>"; these are on screen, and list_ui_targets lists them all". `show_ui_hints`: its `missing` entry has `several: true`. |
| A3 | `show_ui_hints` with one hint on a target `list_ui_targets` lists, its `text` 300 characters (a sentence repeated); `capture_view` `maxPixels` 768; `clear_ui_hints`. | Not refused. The bubble's words end in "…", cut at 280 characters, and the bubble stays inside the window. |
| A4 | Say so, then `navigate_to` storage; `list_ui_targets` three times, a few seconds apart. Then `open_ui` a Storage row's right-click menu, and `list_ui_targets` at once. | Each `list_ui_targets` answers within 5 s. The right-click menu is refused as the person's, and the next call answers. Any `slowRead`: copy it whole, as a finding naming the screen. A call over 45 s: QA 76 rule 11, stop and tell the person. |
| A5 | `sync_storage`; at once `list_activity`. When it ends: its answer's `timing`, if any, and `get_session_log` for that call. | `list_activity` says an assistant asked for the sync, not the app. With `timing`: its verdict names the slowest request that answered, "(the slowest of N requests …)", and its seconds are the most of any request the log gives for the call. No `timing` (all fast): PASS on the bar. Sync not set up, or refused: SKIPPED, with its words. |
| A6 | `set_results_view` `{"page":1.5}`; then `{"page":1e30}`; then `{"page":2.0}`. | 1.5 refused: "`page` is a whole number, not 1.5". 1e30 refused: "`page` is a whole number, not 1e+30". 2.0 taken as 2: whatever the table then says, never "not JSON" or "not a whole number". |

## Clean-up

`clear_ui_hints`; `navigate_to` landing.
