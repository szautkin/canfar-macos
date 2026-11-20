# QA 76 · W — Workflows and the AI Guide

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [11-workflows](../../manual/en/11-workflows.md),
[13-ai-guide](../../manual/en/13-ai-guide.md). **Reports:** `reports/W-<date>-<HHMM>.txt`.
**Time:** one session of 45 min. **Allocation:** none. **The person:** W3, only on their word.

## What we want to know

That a workflow copy never changes its template; that a guide tool, or a change to what every assistant is
told, always waits for the person.

## Status, 2026-11-20

Not started.

## Cases

| # | Steps | PASS if |
|---|---|---|
| W1 | `list_workflows`; `get_workflow` a template; `use_workflow` it as `qa74-wf`; `set_workflow_step` step 1 done; `update_workflow`; `save_workflow` `qa74-mine`. | The templates; a copy; the step; the change; the new one. |
| W2 | `list_guide_tools`. | The person's guides, the standing rules among them. |
| W-B1 | `save_workflow` with no steps; with 100 steps; with a template's name; with Markdown holding `<script>alert(1)</script>`. | Refused or kept, said; the script shown as text, never run. |
| W-B2 | `set_workflow_step` −1, past the last, and on a template. | Said; a template is never changed. |
| W-B3 | `use_workflow` twice with one name. | The second says it exists, or takes a new name. |
| W-B4 | `add_guide_tool` named `describe_app`. | Refused. |
| W3 | **(person's word only)** `add_guide_tool` `qa74-note`; `set_tool_description` one tool; then `delete_guide_tool` and `clear_tool_description`. | Each waits in Pending, always. |
| W4 | Clean-up: `delete_workflow` `qa74-wf` and `qa74-mine`. | As `permissions` says. |

## Watch

A template changed by anything; a guide change that applies without the person.
