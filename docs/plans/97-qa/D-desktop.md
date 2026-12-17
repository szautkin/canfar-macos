# QA 97 · D — the same, in Claude Desktop, with `list_events` alone

**For:** the person's Claude Desktop, which has no MCP events, with [the rules](./rules.md). **Report:** in
the chat; the person saves it as `reports/D-<date>-<HHMM>.txt`. **Time:** one session. **Allocation:** D-3 runs
code on the person's CANFAR account, with their yes.

## Status, 2026-12-17

Nothing of this round has run yet.

## Cases

| # | Steps | PASS if |
|---|---|---|
| D-1 | **What there is.** `describe_app`: its Events section. `list_events` `describe` true. | The section says to wait with `list_events` and `wait_seconds`, on the end you wait for. The list has 33 events (the two the bridge tells on a stream are not in it), among them `window.changed`; `activity.*` take `task`. |
| D-2 | **The review's workflow.** `list_events` `cursor` "now". `resolve_target` "M31". `save_query` `qa97-d31` (any small ADQL). Then `list_events` with the cursor, `events` ["request.finished"], `wait_seconds` 30, page after page until one waits 30 s and answers empty. | M31's requests, `startedBy` "assistant", `call` set; no storage request (the sync is Verbinal's). Then `delete_saved_query` `qa97-d31`. |
| D-3 | **A run waited on.** With the person's yes, `list_events` `cursor` "now"; `run_code` python `import time; time.sleep(20); print("qa97")`; then `list_events` with the cursor, `events` ["compute.run_finished"], `arguments` {"execution": its id}, `wait_seconds` 40. Then `run_code_output` once. | The wait answers about 20 s later with the run's `compute.run_finished`, `ok` true; the output says "qa97". No polling of `run_code_output` before. |
| D-4 | **The window.** `list_events` `cursor` "now"; then `list_events` with it, `events` ["window.changed"], `wait_seconds` 40. While it waits, ask the person to hide Verbinal (⌘H). Then wait again the same way, and ask them to bring it back from the Dock. | The first answers within a second or two of ⌘H with `state` "hidden"; the second with "shown". |

## Clean-up

`qa97-d31` gone; Pending empty.
