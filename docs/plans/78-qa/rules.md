# QA 78 — the rules

For the QA assistant. QA 76's rules hold: read [them](../76-qa/rules.md) first, then this page, then your
part's plan. These are the differences.

1. **The build first.** `describe_app`'s `buildCommit` must be `98884323` or a later one. If it is one of
   these, or one a QA 76 or QA 77 report names, it is older: stop at once, and tell the person to rebuild.
   `c05f07b5` `c7904446` `4b8a5315` `25a1e184` `cd9c30b8` `f974c4e5` `a58c855a` `6d8d2202` `e2cafa7e`
   `81010463` `f01848ca` `eb53bc06` `7afc2520` `3c59916a` `e5c8cd3b`.
2. **One assistant.** Before the first case, `list_ui_targets`: if the activity bar's assistants control
   reads "2 assistants", stop, and ask the person to close the other in Settings ▸ AI Agent ▸ Connected
   Assistants. Go on when it reads one.
3. **Reports** go to `docs/plans/78-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, and findings are named
   `78-<letter>-<n>`. Start where the newest report of your part stops (QA 76 rule 5). `start_session`
   says "QA 78, <part>".
4. **The standing rules** are read in the first QA 78 session (part A) and listed in its report. Later
   sessions on the same build do not read them again.
5. **Every case checks a fix,** and its PASS line quotes what Verbinal must say. Copy what it said into the
   case's line, whole, beside the verdict:
   - the same words: PASS;
   - other words that mean the same: PARTIAL, with both;
   - words that mean something else, or the old message the fix replaced: FAIL, a finding.
6. **Where to look** is part of the case: when the plan names a tool or a sheet, read it there. If the words
   are not where the plan says, look once more on screen (`list_ui_targets`) before calling it a finding,
   and say where you looked.
7. **What you make** goes in `verbinal-qa-74/`, named `qa78-…`, and is removed at the end (QA 76 rule 13).
   No allocation is used: no `run_code`, no `spec_*`, no session.
