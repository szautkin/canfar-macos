# QA 80 · A — The assistant's surface (the person's)

**For:** the person, with the QA assistant. **Manual:** [12-ai-assistant](../../manual/en/12-ai-assistant.md).
**Reports:** `reports/A-<date>-<HHMM>.txt`. **Allocation:** none.

## Status, 2026-11-21

- QA 79's A is done (on `e8deba26`): A8 PASS. Left from earlier rounds: a second saved query `qa74-a9`
  (DFA9826D-C985-4AA0-8B7E-87A67D7A9EF1) and `qa74-b9-empty`.
- **Left:** A-C1, then A10, A-B6, A-B7, A-B8, whenever they suit you.
- **Run 2026-11-21** (`reports/A-2026-11-21-2123.txt`, `468de60f`): A-C1 PASS; both old queries gone.
  A10, A-B6, A-B7, A-B8 move to QA 81.

## Cases

| # | Steps | PASS if |
|---|---|---|
| A-C1 | Clean-up of earlier rounds: `list_saved_queries`; `delete_saved_query` the `qa74-a9` above and `qa74-b9-empty`. | Both gone, as `permissions` says; no other query touched. |
| A10 | **(person)** Connected Assistants ▸ Close your bridge, then reconnect. The person quits Verbinal; call `get_current_view`; they open it. They set the idle end to 15 minutes; wait 16; call anything. | Waiting calls are answered with why and the bridge exits; "Verbinal is not running", then the tools come back by themselves; `sessionRequired`, saying why. The idle setting put back. |
| A-B6 | **(person)** A second client connects and starts its own session. Each proposes something; each tries to withdraw the other's; the person closes one. | Two sessions in Connected Assistants; neither withdraws the other's proposal; closing one leaves the other working. |
| A-B7 | **(person)** With removals at Ask me, propose deleting a folder you made in `verbinal-qa-74/`; the person deletes it in Storage first, then applies your proposal. | A clear failure saying it is gone, in Pending and the log; nothing else touched. |
| A-B8 | **(person)** With notes and saved things at Ask me: thirty `save_query` `qa80-b8-<n>` quickly. | The budget's refusal says the limit and what to do. Withdraw what waits; the setting put back. |
