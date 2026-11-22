# QA 79 · X — Remote Compute

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [10-remote-compute](../../manual/en/10-remote-compute.md).
**Reports:** `reports/X-<date>-<HHMM>.txt`. **Time:** one session of 30 minutes.
**Allocation:** a few short runs on the person's compute session, with their yes. The session is theirs:
ask before X-B2 and X4. **The person:** X-B2's and X4's yes; X-B6.

## Status, 2026-11-21

- **Ran** on `e8deba26` (`reports/X-2026-11-21-1839.txt`): X1–X4, X-B1–X-B5 PASS. Stop now deletes a failed or expired compute session too, at once: checked in [QA 80 X](../80-qa/X-remote-compute.md), with X-B6.
- **Done before:** X3 (Python and Bash, as the assistant's); X1's `get_compute_state`; X-B1's syntax error.
- **Session 1:** X1, X2, X-B1, X-B3, X-B4, X-B5; X-B2 and X4 with the person's yes. **(person):** X-B6.

## What we want to know

That code runs, fails and times out as the manual says, and that its output comes back whole or says how
much was cut.

## Cases

| # | Steps | PASS if |
|---|---|---|
| X1 | `get_compute_config`; `get_compute_view`; `list_compute_runs`; `show_compute_run`. | The image and size; the runs, each with who sent it. |
| X2 | `set_compute_snippet` a line of Python. | In the Run box; nothing runs. |
| X-B1 | `run_code` Python `raise ValueError("qa79")`; then `import sys; sys.exit(3)`. | Each said, with the error and the exit code 3. |
| X-B3 | `run_code` Python `print("x" * 10_000_000)`; then `print("ω Cen 🌟 عربى")`. | Cut, saying how much; the unicode intact. |
| X-B4 | Two `run_code` at once (one turn): `import time; time.sleep(5); print(1)` and `print(2)`. | Both answer, or the second waits, said. |
| X-B5 | Write `qa79.txt` in one run; read it in the next. | As the manual says the session keeps it, or not. |
| X-B2 | **(person's yes)** `while True: pass`. | Times out, said; the session then runs the next code. |
| X4 | **(person's yes)** `start_compute`, then `stop_compute`. | Starts; the stop applies or waits as `permissions` says. |
| X-B6 | **(person)** Type `print('a')` in the Run box, quotes typed. | The quotes stay straight; it runs. |

## Clean-up

Remove `qa79.txt` with a last `run_code` (`rm qa79.txt` in Bash). Leave the person's session as you found
it: running if it was.

## Watch

An exit code or error lost on the way; output cut with no word of it; a run listed as the person's.
