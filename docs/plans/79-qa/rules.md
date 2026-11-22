# QA 79 — the rules

For the QA assistant. QA 76's rules hold: read [them](../76-qa/rules.md) first, then this page, then your
part's plan. These are the differences.

1. **The build first.** `describe_app`'s `buildCommit` must be `5872b64a` or a later one. If it is one of
   these, or one an earlier QA report names, it is older: stop at once, and tell the person to rebuild.
   `e8deba26` `9810bda5` `db756c7d` `f5bc4367` `98884323` `c05f07b5` `c7904446` `4b8a5315` `25a1e184`
   `cd9c30b8` `f974c4e5` `a58c855a` `6d8d2202` `e2cafa7e` `81010463` `f01848ca` `eb53bc06` `7afc2520`
   `3c59916a` `e5c8cd3b`.
2. **One assistant.** Before the first case, `list_ui_targets`: if the activity bar's assistants control
   reads "2 assistants", stop, and ask the person to close the other in Settings ▸ AI Agent ▸ Connected
   Assistants. Go on when it reads one.
3. **Reports** go to `docs/plans/79-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, and findings are named
   `79-<letter>-<n>`. Start where your plan's **Status** and the newest report of your part leave off (QA 76
   rule 5). `start_session` says "QA 79, <part>".
4. **The standing rules** are read in the first QA 79 session, whichever part it is, and listed in its
   report. Later sessions on the same build name that report and do not read them again.
5. **Case numbers are QA 76's.** A case done there, or in QA 77 or 78, is not in these plans; a case here is
   run once.
6. **Where to look** is part of the case: when the plan names a tool or a sheet, read it there. If the words
   are not where the plan says, look once more on screen (`list_ui_targets`) before calling it a finding,
   and say where you looked.
7. **What you make** goes in `verbinal-qa-74/` and is named `qa79-…`, and is removed at the end (QA 76 rule
   13). What QA 76 left keeps its name: `qa74-v1.csv` is used by V, and the saved query `qa74-a9` is A's to
   delete.
8. **The allocation** is the person's, as each part says (QA 76 rule 14): ask before `launch_session`,
   `start_compute`, `run_code`, any `spec_*` analysis, `discover_image_packages` and `launch_headless_job`.
