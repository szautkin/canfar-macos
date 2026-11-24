# QA 80 · W — Workflows and the AI Guide

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [11-workflows](../../manual/en/11-workflows.md), [13-ai-guide](../../manual/en/13-ai-guide.md).
**Reports:** `reports/W-<date>-<HHMM>.txt`. **Time:** one session of 10 minutes. **Allocation:** none.
**The person:** W3, only on your word.

## Status, 2026-11-21

- QA 79's W ran on `e8deba26`: W1, W2, W-B1, W-B2, W-B3, W4 PASS; W-B4 FAIL (79-W-1). W-B2's words,
  "invalidStep(5, count: 1)" and "notLocal", were fixed in `5872b64a`, a build W did not run.
- **Session 1:** W-B4c, W-B2c, W4. **(person's word):** W3.
- **Run 2026-11-21** (`reports/W-2026-11-21-2055.txt`, `468de60f`): W-B4c, W-B2c PASS; W4 done (its
  deletes applied at once: 80-S-1). W3 moves to QA 81.

## Cases

| # | Steps | PASS if |
|---|---|---|
| W-B4c | **79-W-1.** `add_guide_tool` named `describe_app`; then `Describe App`; then `set_tool_description` `toolName` `no_such_tool`. | Each refused at once — nothing in Pending (`list_pending_proposals`): "'describe_app' is a tool's name: a guide named so would hide that tool. Name it otherwise."; the same for the second; "No tool is named 'no_such_tool'…". |
| W-B2c | `use_workflow` a built-in template as `qa80-wf` (one copy, a few steps); `set_workflow_step` index 5 on a copy of one step (`save_workflow` `qa80-one`, one step); `set_workflow_step` on the built-in template itself. | Words, not code: "Workflow has 1 step; step 5 does not exist." and "Workflow is read-only; use_workflow first." — never `invalidStep(` or `notLocal`. The template unchanged. |
| W3 | **(person's word only)** `add_guide_tool` `qa80-note`; `set_tool_description` one tool; then `delete_guide_tool` and `clear_tool_description`. | Each waits in Pending, always. |
| W4 | Clean-up: `delete_workflow` `qa80-wf` and `qa80-one`. | Gone; the template as it was. |
