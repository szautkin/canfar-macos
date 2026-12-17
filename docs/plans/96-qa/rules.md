# QA 96 — the rules

For the QA assistant: the person's Claude Code, with MCP events on. QA 76's rules hold: read
[them](../76-qa/rules.md) first, then this page, then [the cases](./E-events.md). These are the differences.

1. **The build, every session.** Before the first case of every session, call `describe_app` and read
   `buildCommit`. It must hold plan 96's tier 5: in this repository,
   `git merge-base --is-ancestor "$(git log -1 --format=%H --grep='^Plan 96 tier 5')" <buildCommit>` succeeds
   (a `+` after the commit is Xcode rewriting the string catalog: drop it). If it fails, stop, write that in
   your report, and tell the person to rebuild. A later commit that changes only `docs/` is as good.
   **`otherVerbinals` in `describe_app`:** if it is there, stop, and ask the person to quit every Verbinal
   (⌘Q until none is left in the Dock), then Run once from Xcode.
2. **Events on.** Before the first case, look whether you have a way to subscribe to an MCP server's events
   (Claude Code's own tool for them). If not, stop: write it, and give the person the README's step 2.
   Subscribing is not a Verbinal tool: it is Claude Code's, and Claude Code asks the person to approve each
   subscription. Ask them, and wait.
3. **Reports** go to `docs/plans/96-qa/reports/E-<YYYY-MM-DD>-<HHMM>.txt`, and findings are named `96-E-<n>`.
   Write each case as soon as it ends. Start where [the cases'](./E-events.md) **Status** and the newest
   report leave off (QA 76 rule 5). `start_session` says "QA 96, E".
4. **The standing rules** are read in the first QA 96 session and listed in its report. Later sessions name
   that report and do not read them again — but rule 1 is read every time.
5. **What you heard, as you heard it.** For each event of a case write its name, `eventId`, `timestamp` and
   `data` as they came (short JSON), and how long after its cause it came: before you cause it, read the
   time (`date +%T` in a shell), and again when the event arrives.
6. **Hearing is not asking.** Between a case's cause and its event, call no Verbinal tool unless the case
   says so: the case checks that the event comes by itself.
7. **Each stream ends with its case.** When a case is done, stop the subscriptions it made (ask yourself to,
   or the person, through `/tasks`), unless the next case says it keeps one. At the end of a session none is
   left: Connected Assistants lists none for you.
8. **The allocation is the person's** (QA 76 rule 14). E-7 asks the person to launch and end a session or a
   job themselves; if they would rather not, it is SKIPPED.
9. **What you make** goes in `verbinal-qa-74/` and is named `qa96-…`, removed at the end (QA 76 rule 13).
10. **One part per chat:** a new Claude Code session for each session, as the README says.
11. **New this round.**
    - **Ids are not words.** An event names a session, a job, a run or a tab by its id; that is not a
      finding. A name, a title, a message or a path that a service or a person wrote is (E-8).
    - **`truncated: true` after Verbinal restarts is right** (the plan's D7 (a)): what happened while it was
      closed is read again with the tools.
    - **Heartbeats** come every 30 seconds on a quiet stream; Claude Code may not show them. Not a finding.
    - **What your own calls caused** is what requests, activity, changes, proposals and searches tell by
      default (`mine`); `mine: false` hears everyone's, the person's included.
