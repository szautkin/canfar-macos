# QA 80 — the rules

For the QA assistant. QA 76's rules hold: read [them](../76-qa/rules.md) first, then this page, then your
part's plan. These are the differences.

1. **The build, every session.** Before the first case of **every** session — not only the first one —
   call `describe_app` and read `buildCommit`. It must be `c5eeb241` or a later one. If it is one of these,
   it is older: stop at once, write that in your report, and tell the person to rebuild.
   `0e03ad02` `5872b64a` `e8deba26` `9810bda5` `db756c7d` `f5bc4367` `98884323` `c05f07b5` `c7904446`
   `4b8a5315` `25a1e184` `cd9c30b8` `f974c4e5` `a58c855a` `6d8d2202` `e2cafa7e` `81010463` `f01848ca`
   `eb53bc06` `7afc2520` `3c59916a` `e5c8cd3b`.
   QA 79's parts A, X, T, W, K and P ran on `e8deba26` because each read the build from an earlier report.
   Write the `buildCommit` you read, not one copied.
2. **One assistant.** Before the first case, `list_ui_targets`: if the activity bar's assistants control
   reads "2 assistants", stop, and ask the person to close the other in Settings ▸ AI Agent ▸ Connected
   Assistants. Go on when it reads one.
3. **Reports** go to `docs/plans/80-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, and findings are named
   `80-<letter>-<n>`. Write each case as soon as it ends. Start where your plan's **Status** and the newest
   report of your part leave off (QA 76 rule 5). `start_session` says "QA 80, <part>".
4. **The standing rules** are read in the first QA 80 session, whichever part it is, and listed in its
   report. Later sessions name that report and do not read them again — but rule 1 is read every time.
5. **Case numbers are QA 76's.** A check of a fix adds a letter: `K-B1c` checks K-B1's fix. A case marked
   **new** checks something QA 79 did not have. Each is run once.
6. **Where to look** is part of the case: when the plan names a tool or a sheet, read it there. If the words
   are not where the plan says, look once more on screen (`list_ui_targets`) before calling it a finding,
   and say where you looked.
7. **What you make** goes in `verbinal-qa-74/` and is named `qa80-…`, and is removed at the end (QA 76 rule
   13). What earlier rounds left keeps its name: `qa74-v1.csv` stays.
8. **The allocation** is the person's, as each part says (QA 76 rule 14): ask before `launch_session`,
   `start_compute`, `run_code`, any `spec_*` analysis, `discover_image_packages` and `launch_headless_job`.
9. **A case that needs what is not there** — an expired session, a failed compute session — is SKIPPED,
   saying what was missing. Do not make one to have one.
