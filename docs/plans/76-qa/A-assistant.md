# QA 76 · A — The assistant's surface

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [12-ai-assistant](../../manual/en/12-ai-assistant.md).
**Build:** `e5c8cd3b` or later: the fixes below are in it.
**Reports:** `reports/A-<date>-<HHMM>.txt`. **Time:** ½ h. **Allocation:** none.
**The person:** presses Sync Now for A8; A10, A-B6, A-B7 and A-B8 are theirs.

## What we want to know

That every screen and Settings section is reachable and named for an assistant; that hints point without
touching anything; that proposals, permissions and the activity bar behave; that the log explains what
happened.

## Status, 2026-11-20

- **Done, do not run again** (`../qa-74-A-2026-11-18.txt`, `reports/A-2026-11-20-0722.txt`): A1–A7, A9,
  A11; A-B1–A-B5; A-B9; A-B10 (the hint went with its sheet; on a menu, no bubble over its items).
- **Fixed** (the build below or later): 74-A-1, 74-A-2, 74-A-4 from the first run, and from the last session:
  - **76-A-1:** `point_at_ui` at a missing target said "see `missing`", which its answer does not have, and
    named no tool. It now names `list_ui_targets`. Hint words past 280 characters are cut with "…".
  - **76-A-3 (S1),** from Verbinal's log: right after `navigate_to` Storage, one `list_ui_targets` held
    every tool for 4 min 24 s, even the 45 s deadline, and the session was lost. 74-A-3 (after Settings ▸
    MCP Clients) was the same. A read of the screen now stops at 3 s, and when it is slow its answer has
    `slowRead`, naming the element slowest to answer: what held it.
  - **76-A-2,** the reply's "45 s" against its timing block's 262.6 s, came from that hold: the deadline's
    answer waited with everything else. Not a fault of its own.
- **Open:** why a held read held the deadlines too. If Verbinal stops answering again, the person runs, in
  Terminal, while it is held: `sample Verbinal 10 -file ~/Desktop/verbinal-held.txt`. It lists what every
  thread was doing.
- **Left:** A-B11, A8's pause, the clean-up, and one call to check 76-A-1. **(person):** A10, A-B6, A-B7,
  A-B8.

## Cases

| # | Steps | PASS if |
|---|---|---|
| 76-A-1 | `point_at_ui` `{"target":"qa74-no-such-control"}`. | `pointed: false`, and the message names `list_ui_targets`. |
| A-B11 | `navigate_to` storage; `list_ui_targets`, three times, a few seconds apart; then `open_ui` a Storage row's right-click menu, and `list_ui_targets` at once. | Each answers within 5 s. Any `slowRead` in an answer: copy it whole into the report, as a finding with its screen; it names what held the read. The right-click menu is refused as the person's, and the tools keep working. If a call does not answer, stop (rule 11). |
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
