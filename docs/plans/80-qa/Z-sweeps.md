# QA 80 · Z — Sweeps across the app (last)

**For:** a QA assistant, with [the rules](./rules.md), after the other parts. **Reports:**
`reports/Z-<date>-<HHMM>.txt`. **Time:** two sessions of 30 minutes. **Allocation:** none.
**The person:** Z4, Z5.

## Status, 2026-11-21

- Not started in QA 79. Run it when this round's other reports are in: Z2 reads them.
- **Session 1:** Z1. **Session 2:** Z2, Z3, Z6, Z7. **(person):** Z4, Z5.
- **Run 2026-11-21** (`reports/Z-2026-11-21-2124.txt`, `468de60f`): Z1 half run, 80-Z-1 to 80-Z-13;
  then `list_ui_targets` on Settings ▸ MCP Clients ended the app (fixed `0c366698`). Fixed: 80-Z-3
  `4cdefe94`, 80-Z-9 `be49b0c5`; tools for 80-Z-8, 12, 13 and matrix rows for the rest, `1b737e65`.
  Z1's rest, Z2, Z3, Z6, Z7, Z4 and Z5 move to QA 81.

## What we want to know

That the app keeps its own promises everywhere at once: every control has a tool, every refusal helps, the
log tells the whole story, nothing secret leaks, and one fact is the same wherever it is shown.

## Cases

| # | Steps | PASS if |
|---|---|---|
| Z1 | **Parity.** On each screen, each control in `list_ui_targets` against `docs/agent-ui-parity.md`. Text only, no pictures. | Every control has a tool, or is the person's by design. A control with neither is a finding. |
| Z2 | **Words.** Every refusal in the reports of QA 76 to 80 (`docs/plans/7?-qa/reports/ and docs/plans/80-qa/reports/`). | Each names the screen it is about and a tool that helps; never another screen's name; nothing from inside the code (rules, "What is a bug"). |
| Z3 | **The log.** `get_session_log` of this session, `limit` 100 at a time. | Every call; every write with its `why`; every slow reply with a `timing` block; `explain_log_entry` explains five chosen at random. |
| Z6 | **Privacy.** Z3's log and `describe_app`, read for secrets; `export_session_log` (ask where), and the person searches the file for their password; the person looks at Settings ▸ AI Agent ▸ Recent Activity. | No password, token, cookie or secret anywhere; Recent Activity shows no arguments. |
| Z7 | **One fact, two places.** The Storage card and `get_storage_quota`; the Batch Jobs card and `list_headless_jobs` counts; the Platform Load card and `get_platform_load`; a Research badge and `list_vospace_path`. | Each pair agrees. |
| Z4 | **(person) Persistence.** Note what is open and set; quit; open. | Recent files, Settings, notes, marks, bookmarks, workflows and paused work are back, and the session goes on, as the manual says. For open tabs, the project open and what waits in Pending, record what returns: the manual is the oracle. |
| Z5 | **(person) Speed.** Time each screen's first opening after launch, a search of thousands of rows, ten FITS tabs; Activity Monitor's memory before and after. | Each under a few seconds, or with a progress line; memory falls back when tabs close. |

## Watch

A refusal that names another screen; a fact two places tell differently.
