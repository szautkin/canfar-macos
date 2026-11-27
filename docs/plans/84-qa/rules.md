# QA 84 — the rules

For the QA assistant. QA 76's rules hold: read [them](../76-qa/rules.md) first, then this page, then your
part's plan. These are the differences; QA 83's are kept, with this round's build and names.

1. **The build, every session.** Before the first case of **every** session — not only the first one —
   call `describe_app` and read `buildCommit`. It must be `3a70e4c6` or a later one. If it is one of these,
   it is older: stop at once, write that in your report, and tell the person to rebuild.
   `1629dda2` `68e935a6` `a2ef7439` `bfaf543c` `35400a6f` `73f0c4eb` `4d75d02a` `3dc46671` `c92a415f` `36da95da` `69713917` `d9ee51b1` `6a46f61d` `433b8267` `7c6b40b5`
   `1c4b47b5` `547e164a` `77f0ec91` `ec882323` `825f07d6` `d5cfc119` `9a8e5f99` `19536a02` `1ca53be4` `5730dd25`
   `4aab686b` and every one QA 83's rule 1 lists, and every earlier one.
   A later commit that changes only `docs/` is as good as `3a70e4c6`. A `+` after the commit is Xcode
   rewriting the string catalog during the build: as good as without. Write the `buildCommit` you read.
   **`otherVerbinals` in `describe_app`** (new this round) lists other copies of Verbinal running on this
   Mac. If it is there, stop: ask the person to quit every Verbinal (⌘Q until none is left in the Dock),
   then Run once from Xcode, and call `describe_app` again. Restart Now relaunches Verbinal outside Xcode,
   and the next Run starts a new build beside it; a bridge stays with the one it found first.
2. **One assistant.** Before the first case, `list_ui_targets`: if the activity bar's assistants control
   reads "2 assistants", stop, and ask the person to close the other in Settings ▸ AI Agent ▸ Connected
   Assistants. Go on when it reads one.
3. **Reports** go to `docs/plans/84-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, and findings are named
   `84-<letter>-<n>`. Write each case as soon as it ends. Start where your plan's **Status** and the newest
   report of your part leave off (QA 76 rule 5). `start_session` says "QA 84, <part>".
4. **The standing rules** are read in the first QA 84 session, whichever part it is, and listed in its
   report. Later sessions name that report and do not read them again — but rule 1 is read every time.
5. **Case numbers are QA 76's.** A check of a fix adds a letter: `P-U1b` checks a fix of P-U1. A case
   marked **new** checks something no earlier round had. Each is run once.
6. **Where to look** is part of the case: when the plan names a tool or a sheet, read it there. If the words
   are not where the plan says, look once more on screen (`list_ui_targets`) before calling it a finding,
   and say where you looked.
7. **What you make** goes in `verbinal-qa-74/` and is named `qa84-…`, and is removed at the end (QA 76 rule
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
12. **New this round.**
    - **⌘? is macOS's.** Its Show Help menu shortcut takes the key before an app sees it: ⌘? does nothing
      in the Finder either. It is not a finding.
    - **Coordinates keep the decimal point** in French ("r 10.8″ @ 150.54800°, +2.59400°"): a decimal comma
      would run into the comma between RA and Dec. "client" is French too. Neither is a finding.
    - **"Headless"** stays "Headless" in French, as the French manual names the tab.
    - **Home is read with `includeScrolled` true**: a tile out of sight is still there.
    - **Tab through a form** needs System Settings ▸ Keyboard ▸ Keyboard navigation on; with it off, Tab
      moves only between text fields, as on any Mac.
