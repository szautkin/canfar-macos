# QA 80 · X — Remote Compute

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [10-remote-compute](../../manual/en/10-remote-compute.md).
**Reports:** `reports/X-<date>-<HHMM>.txt`. **Time:** one session of 15 minutes. **Allocation:** at most one
`start_compute`, with the person's yes, stopped at the end. **The person:** X-B6.

## Status, 2026-11-21

- QA 79's X is done (on `e8deba26`): X1–X4, X-B1–X-B5 PASS. X-B6 is the person's.
- **New:** Stop and `stop_compute` delete a failed or expired `verbinal-compute` session too — Stop had
  deleted only a live one, and an expired session stayed listed as Failed. When only such a one is there,
  `stop_compute` applies at once, with no permission: it holds no work.
- **Session 1:** X-E1, then X-E2 with the person's yes. **(person):** X-B6.
- **Run 2026-11-21** (`reports/X-2026-11-21-2102.txt`, `468de60f`): X-E1 PASS (the session was
  running: the description read), X-E2 PASS (a live stop waited; the person applied it). The
  stop of an ended session, and X-B6, move to QA 81.

## Cases

| # | Steps | PASS if |
|---|---|---|
| X-E1 | **New.** `get_compute_state`; `list_sessions`. Read `stop_compute`'s description (tools/list). If the compute session is Failed or expired: `stop_compute`; `list_pending_proposals`; `get_compute_state`. Else write what the state is, and go on. | The description says an ended session is deleted too and, when only one is there, applies at once. With one there: the call applies at once, summary "Delete the ended verbinal-compute session (failed or expired): it holds no work", nothing waits, and the state reads Stopped. |
| X-E2 | **(person's yes)** `start_compute` (1 core, 1 GB); when Running, `stop_compute`; `list_pending_proposals`. | The stop of a live session applies or waits as `permissions` says for stopping work — not at once by this rule. Stopped at the end. |
| X-B6 | **(person)** Type `print('a')` in the Run box, quotes typed. | The quotes stay straight; it runs. |

## Clean-up

The compute session stopped; nothing else made.
