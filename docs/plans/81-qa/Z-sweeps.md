# QA 81 · Z — Sweeps across the app (last)

**For:** a QA assistant, with [the rules](./rules.md), after the other parts. **Reports:**
`reports/Z-<date>-<HHMM>.txt`. **Time:** three sessions of 30 minutes. **Allocation:** none.
**The person:** Z4, Z5, in [the person's cases](./persons-cases.md).

## Status, 2026-11-24

- QA 80's Z session 1 (`../80-qa/reports/Z-2026-11-21-2124.txt`, `468de60f`) ran Z1 on Landing, Search,
  Results, ADQL, Research, Portal, Storage, the empty FITS Viewer, Cube Viewer, Spec Viewer, Remote Analysis
  with no project, Workflows, AI Guide, Remote Compute and Settings up to AI Compute. It found 80-Z-1 to
  80-Z-13. Then `list_ui_targets` on Settings ▸ MCP Clients ended the app (fixed in `0c366698`).
- What became of each finding:
  - Fixed in the app: 80-Z-3 (unnamed cells, `4cdefe94`), 80-Z-9 (the empty FITS Viewer's recent files,
    `be49b0c5`); new tools for 80-Z-8 (`remove_recent_launch`, `clear_recent_launches`), 80-Z-12
    (`clear_image_cache`), 80-Z-13 (`clear_image_manifests`).
  - Not bugs, tools the sweep missed: 80-Z-7 is `delete_downloaded_observation` `deleteFile: true`; 80-Z-11
    is `pause_activity` / `resume_activity`; 80-Z-4's Go back is `navigate_to` `landing`. Their
    descriptions and the matrix say so now.
  - The person's by design, each a row of the matrix now: 80-Z-1 (dismissing the banner of what an
    assistant does), 80-Z-2 (Addons opens the App Store), 80-Z-5 (Reveal in Finder), 80-Z-6 (View on CADC),
    80-Z-10 (the GitHub link, Show in Finder). The same for Settings ▸ AI Agent ▸ Activity History ▸ Clear.
- **Session 1:** Z1b. **Session 2:** Z2, Z3. **Session 3:** Z6, Z7.
- **Run 2026-11-24** (`reports/Z-2026-11-24-1810.txt`, `…-1815.txt`, `4a6a2ebe`): Z1b PASS (Settings ▸
  MCP Clients answers; no control without a tool or a row; `unnamed` 0 everywhere), Z3, Z7 PASS,
  Z6 PASS for the assistant's half (the person's search of the exported log is left), Z2
  PARTIAL: 81-Z-1, Remote Analysis naming Spec Viewer's set_spec_view, fixed `9cc06caa`.

## What we want to know

That the app keeps its own promises everywhere at once: every control has a tool, every refusal helps, the
log tells the whole story, nothing secret leaks, and one fact is the same wherever it is shown.

## Cases

| # | Steps | PASS if |
|---|---|---|
| Z1b | **Parity, where QA 80 stopped.** Against `docs/agent-ui-parity.md`, each control `list_ui_targets` lists on: Settings ▸ MCP Clients, then About (`open_settings`); the FITS Viewer with a file open (`open_fits_file` `~/Downloads/1941103i.fits`: its toolbar, side panel, Marks, Export Figure sheet); Remote Analysis with a project open (`create_project` `qa81-z`, `place` mac; its bar, Project menu, side pane, Inspector); then, for QA 80's rows, Landing, Results, Research detail, Portal's Recent Launches and Settings ▸ Portal, Image Discovery, Storage, AI Agent once more. Text only. | `list_ui_targets` answers on MCP Clients. Every control has a tool, or a matrix row saying it is the person's. Results' `unnamed` is 0. Each of 80-Z-1 to 80-Z-13 is answered as the Status says. A control with neither is a finding. `qa81-z` deleted at the end. |
| Z2 | **Words.** Every refusal in the reports of QA 76 to 81 (`docs/plans/7?-qa/reports/`, `docs/plans/8?-qa/reports/`). | Each names the screen it is about and a tool that helps; never another screen's name; nothing from inside the code (rules, "What is a bug"); none cut short ("(truncated)" before its way on). |
| Z3 | **The log.** `get_session_log` of this session, `limit` 100 at a time. | Every call; every write with its `why`; every slow reply with a `timing` block; `explain_log_entry` explains five chosen at random. |
| Z6 | **Privacy.** Z3's log and `describe_app`, read for secrets; `export_session_log` (ask where), and the person searches the file for their password; the person looks at Settings ▸ AI Agent ▸ Recent Activity. | No password, token, cookie or secret anywhere; Recent Activity shows no arguments. |
| Z7 | **One fact, two places.** The Storage card and `get_storage_quota`; the Batch Jobs card and `list_headless_jobs` counts; the Platform Load card and `get_platform_load`; a Research badge and `list_vospace_path`; the images card's "N of M discovered" and `find_images_with_packages` `coverage`; Recent Launches' rows and `list_recent_launches`. | Each pair agrees. |

## Watch

A refusal that names another screen; a fact two places tell differently; a screen whose listing does not
answer (say the last call that did, and stop: QA 76 rule 11).
