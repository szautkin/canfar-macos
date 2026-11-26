# QA 83 — the rules

For the QA assistant. QA 76's rules hold: read [them](../76-qa/rules.md) first, then this page, then your
part's plan. These are the differences; QA 82's are kept, with this round's build and names.

1. **The build, every session.** Before the first case of **every** session — not only the first one —
   call `describe_app` and read `buildCommit`. It must be `4aab686b` or a later one. If it is one of these,
   it is older: stop at once, write that in your report, and tell the person to rebuild.
   `e24869ea` `1b0c3f41` `72ed2a9b` `d9d0f4bb` `d413189a` `9cc06caa` `7cd97afb` `4a6a2ebe` `1d484bc9` `1b737e65` `95bc34af` `be49b0c5` `4cdefe94` `f42c5898` `b0756e17` `2d534cc4` `92f66f9a`
   `05eea02e` `8310529e` `0c366698` `4cc42ade` `18b23faa`
   `468de60f` `c5eeb241` `0e03ad02` `5872b64a` `e8deba26` `9810bda5` and every earlier one.
   A later commit that changes only `docs/` (`5730dd25` and after) is as good as `4aab686b`. A `+` after
   the commit (`1ca53be4+`) is Xcode rewriting the string catalog during the build: as good as without.
   Write the `buildCommit` you read, not one copied from a report.
   **An older build after the person rebuilt** is a second Verbinal still running: Restart Now (Settings ▸
   General ▸ Language) relaunches Verbinal outside Xcode, and Xcode's next Run starts the new build beside
   it, while your bridge stays with the one it found first. Ask the person to quit every Verbinal (⌘Q until
   none is left in the Dock), then Run once from Xcode; call `describe_app` again.
2. **One assistant.** Before the first case, `list_ui_targets`: if the activity bar's assistants control
   reads "2 assistants", stop, and ask the person to close the other in Settings ▸ AI Agent ▸ Connected
   Assistants. Go on when it reads one.
3. **Reports** go to `docs/plans/83-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, and findings are named
   `83-<letter>-<n>`. Write each case as soon as it ends. Start where your plan's **Status** and the newest
   report of your part leave off (QA 76 rule 5). `start_session` says "QA 83, <part>".
4. **The standing rules** are read in the first QA 83 session, whichever part it is, and listed in its
   report. Later sessions name that report and do not read them again — but rule 1 is read every time.
5. **Case numbers are QA 76's.** A check of a fix adds a letter: `P-U1b` checks a fix of P-U1. A case
   marked **new** checks something no earlier round had. Each is run once.
6. **Where to look** is part of the case: when the plan names a tool or a sheet, read it there. If the words
   are not where the plan says, look once more on screen (`list_ui_targets`) before calling it a finding,
   and say where you looked.
7. **What you make** goes in `verbinal-qa-74/` and is named `qa83-…`, and is removed at the end (QA 76 rule
   13). What earlier rounds left keeps its name: `qa74-v1.csv`, `fb11-a/` and `fb11-b/` stay.
8. **The allocation** is the person's, as each part says (QA 76 rule 14): ask before `launch_session`,
   `start_compute`, `run_code`, any `spec_*` analysis, `discover_image_packages` and `launch_headless_job`.
9. **A case that needs what is not there** — an ended session, a failed compute session — is SKIPPED,
   saying what was missing. Do not make one to have one.
10. **Proposed, then withdrawn.** A case that says so proposes a change only to see it wait: first read
    `get_current_view.permissions`; if the change's kind is allowed (it would apply at once), the case is
    SKIPPED, saying so. Otherwise read the proposal in `list_pending_proposals`, then `withdraw_proposal` it
    at once, and check Pending is empty. QA 76 rule 13's list of tools never called is kept, with this
    exception only.
11. **One part per chat.** QA 81 ran every part in one chat. Open a new chat for each part's session, as the
    README says: a long chat drops its connection, and a report should come from the session it names.
