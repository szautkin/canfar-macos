# QA 82 · X — Remote Compute

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [10-remote-compute](../../manual/en/10-remote-compute.md).
**Reports:** `reports/X-<date>-<HHMM>.txt`. **Time:** 5 minutes, only when its case can run. **Allocation:**
none. **The person:** X-B6, in [the person's cases](./persons-cases.md).

## Status, 2026-11-24

- QA 80's X-E1 read the description; QA 81's X-E1b was SKIPPED, the compute session running. What no round
  has seen: `stop_compute` of a compute session that has ended, applied at once.
- **Run only when** `get_compute_state` reads failed, or `list_sessions` lists `verbinal-compute` as Failed
  or expired. Else write SKIPPED with the state read (rule 9).
- **Run 2026-11-24** (`reports/X-2026-11-24-1957.txt`, `d9d0f4bb`): X-E1b SKIPPED, the compute session
  running. Still waiting for an ended one.

## Cases

| # | Steps | PASS if |
|---|---|---|
| X-E1b | **Only with an ended compute session.** `get_compute_state`; `list_sessions`; `stop_compute`; `list_pending_proposals`; `get_compute_state`; `list_sessions`. | The call applies at once, whatever the setting for stopping work: summary "Delete the ended verbinal-compute session (failed or expired): it holds no work". Nothing waits; the state reads stopped; the session is no longer listed. |
