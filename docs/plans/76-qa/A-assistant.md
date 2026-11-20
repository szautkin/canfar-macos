# QA 76 · A — The assistant's surface

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [12-ai-assistant](../../manual/en/12-ai-assistant.md).
**Reports:** `reports/A-<date>-<HHMM>.txt`. **Time:** ½ h. **Allocation:** none.
**The person:** presses Sync Now for A8; A10, A-B6, A-B7 and A-B8 are theirs.

## What we want to know

That every screen and Settings section is reachable and named for an assistant; that hints point without
touching anything; that proposals, permissions and the activity bar behave; that the log explains what
happened.

## Status, 2026-11-20

- **Done, do not run again** (`../qa-74-A-2026-11-18.txt`): A1–A7, A9, A11; A-B1–A-B5; A-B9. Every finding
  is fixed: 74-A-1 (`{}` answered in the decoder's words), 74-A-2 (empty viewers), 74-A-4 (a sync's timing
  and who started it).
- **Left:** A-B10, A-B11, A8's pause, the clean-up. **(person):** A10, A-B6, A-B7, A-B8.
- **On watch, 74-A-3:** once, every tool stopped answering after `open_settings` MCP Clients; it did not
  come back on a later build. If Verbinal stops answering, stop and tell the person (rule 11).

## Cases

| # | Steps | PASS if |
|---|---|---|
| A-B10 | `point_at_ui` a Home tile with a 600-character message; then on a control inside a sheet, and close the sheet; then on a target that does not exist; then on an open menu (`open_ui` Search's Preset first, `close_ui` after). One picture, of the open menu. | The long text wraps or is cut cleanly; the hint goes with the sheet; the refusal names `list_ui_targets`; on the menu, a ring and no bubble over its items. |
| A-B11 | `open_ui` a list row's right-click menu (a Storage row), then `list_ui_targets` at once, then `close_ui`. | Each answers within seconds, and the tools keep working. A past bug hung every read here: if a call does not answer, stop (rule 11). |
| A8 | The pause: tell the person, who presses **Sync Now** in Settings ▸ Storage; within 20 s, `list_activity`, `pause_activity` its `id`, `list_activity`, `resume_activity`. | Paused, "Paused by your assistant", then it goes on from where it stopped. If the sync ends before you can pause it, write what you saw: A8 is PASS on the rest, and pausing was checked live in plan 40. Once only. |
| A10 | **(person)** Connected Assistants ▸ Close your bridge, then reconnect. The person quits Verbinal; call `get_current_view`; they open it. They set the idle end to 15 minutes; wait 16; call anything. | Waiting calls are answered with why and the bridge exits; "Verbinal is not running", then the tools come back by themselves; `sessionRequired`, saying why. The idle setting put back. |
| A-B6 | **(person)** A second client connects and starts its own session. Each proposes something; each tries to withdraw the other's; the person closes one. | Two sessions in Connected Assistants; neither withdraws the other's proposal; closing one leaves the other working. |
| A-B7 | **(person)** With removals at Ask me, propose deleting a folder you made in `verbinal-qa-74/`; the person deletes it in Storage first, then applies your proposal. | A clear failure saying it is gone, in Pending and the log; nothing else touched. |
| A-B8 | **(person)** With notes and saved things at Ask me: thirty `save_query` `qa74-b8-<n>` quickly. | The budget's refusal says the limit and what to do. Withdraw what waits; the setting put back. |

## Clean-up

`delete_saved_query` `qa74-a9` (id `2F0333BD-7212-4E05-9AEA-8DCC3EEC6A70`), left by the last session. Close
any menu, sheet or hint you opened.

## Watch

`unnamed` above 0 anywhere; a hint left on screen after `clear_ui_hints`; a call that answers after more
than 30 s with no `timing` block.
