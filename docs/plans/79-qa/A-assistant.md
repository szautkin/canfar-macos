# QA 79 · A — The assistant's surface

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [12-ai-assistant](../../manual/en/12-ai-assistant.md).
**Reports:** `reports/A-<date>-<HHMM>.txt`. **Time:** 10 minutes, and the person's cases. **Allocation:** none.
**The person:** presses Sync Now for A8; A10, A-B6, A-B7, A-B8 are theirs.

## Status, 2026-11-21

- **Ran** on `e8deba26` (`reports/A-2026-11-21-1826.txt`): A8 PASS. The person's cases and the clean-up of `qa74-a9` and `qa74-b9-empty` go on in [QA 80 A](../80-qa/A-assistant.md).
- Every other A case is done: QA 76 (A1–A7, A9, A11, A-B1–A-B5, A-B9, A-B10), and every fix since in QA 77 and
  QA 78.
- **Session 1:** A8 and the clean-up. **(person):** A10, A-B6, A-B7, A-B8, whenever they are there.

## Cases

| # | Steps | PASS if |
|---|---|---|
| A8 | The pause: tell the person, who presses **Sync Now** in Settings ▸ Storage; within 20 s, `list_activity`, `pause_activity` its `id`, `list_activity`, `resume_activity`. | Paused, "Paused by your assistant", then it goes on from where it stopped. If the sync ends before you can pause it, write what you saw: A8 is PASS on the rest, and pausing was checked live in plan 40. Once only. |
| A10 | **(person)** Connected Assistants ▸ Close your bridge, then reconnect. The person quits Verbinal; call `get_current_view`; they open it. They set the idle end to 15 minutes; wait 16; call anything. | Waiting calls are answered with why and the bridge exits; "Verbinal is not running", then the tools come back by themselves; `sessionRequired`, saying why. The idle setting put back. |
| A-B6 | **(person)** A second client connects and starts its own session. Each proposes something; each tries to withdraw the other's; the person closes one. | Two sessions in Connected Assistants; neither withdraws the other's proposal; closing one leaves the other working. |
| A-B7 | **(person)** With removals at Ask me, propose deleting a folder you made in `verbinal-qa-74/`; the person deletes it in Storage first, then applies your proposal. | A clear failure saying it is gone, in Pending and the log; nothing else touched. |
| A-B8 | **(person)** With notes and saved things at Ask me: thirty `save_query` `qa79-b8-<n>` quickly. | The budget's refusal says the limit and what to do. Withdraw what waits; the setting put back. |

## Clean-up

`delete_saved_query` `qa74-a9` (id `2F0333BD-7212-4E05-9AEA-8DCC3EEC6A70`), left by QA 76. Close any menu,
sheet or hint you opened.

## Watch

`unnamed` above 0 anywhere; a hint left on screen after `clear_ui_hints`; a call that answers after more
than 30 s with no `timing` block.
