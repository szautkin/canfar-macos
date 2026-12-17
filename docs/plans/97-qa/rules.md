# QA 97 — the rules

For the QA assistant: the person's Claude Code with MCP events on (part S), or their Claude Desktop (part D).
QA 76's rules hold: read [them](../76-qa/rules.md) first, then [QA 96's](../96-qa/rules.md), then this page,
then the cases. These are the differences.

1. **The build, every session.** Before the first case of every session, call `describe_app` and read
   `buildCommit`. It must hold plan 97's tiers 0–3: in this repository,
   `git merge-base --is-ancestor "$(git log -1 --format=%H --grep='^Plan 97 tiers 0')" <buildCommit>` succeeds
   (a `+` after the commit is Xcode rewriting the string catalog: drop it). If it fails, stop, write that in
   your report, and tell the person to rebuild. Claude Desktop cannot run git: it writes `buildCommit` in its
   report, and the person checks it. **`otherVerbinals`:** if it is there, stop, and ask the person to quit
   every Verbinal, then launch this build once.
2. **Reports** go to `docs/plans/97-qa/reports/`, and findings are named `97-S-<n>` or `97-D-<n>`. Write each
   case as soon as it ends; start where the cases' **Status** and the newest report leave off.
   `start_session` says "QA 97, S" (or "QA 97, D").
3. **What you heard, as you heard it** (QA 96 rule 5): each event's name, `eventId`, `timestamp` and `data`,
   short, and how long after its cause it came.
4. **Hearing is not asking** (QA 96 rule 6). Between a case's cause and its event, call no Verbinal tool
   unless the case says so.
5. **Each stream ends with its case** (QA 96 rule 7). At the end of a session, Connected Assistants lists
   none for you.
6. **The allocation is the person's.** S-4 and S-8 run code on their CANFAR account with the image they
   chose: ask before the first run; if they would rather not, SKIPPED.
7. **What you make** goes in `verbinal-qa-74/` and is named `qa97-…`, removed at the end; a saved search is
   named `qa97-…` too and deleted at the end.
8. **New this round.**
    - **Verbinal's own work is not yours.** The storage sync, the Portal's list kept current and the jobs
      monitor are Verbinal's (`startedBy` "app"), even when your change set them going. In a `mine` stream
      one of their requests is a finding.
    - **`request.finished` is for diagnosing.** Wait on an operation's own end (`compute.run_finished`,
      `sync.finished`, `activity.finished` by its `task`), not on requests.
    - **A line on the bar has a number** (`list_activity`); `activity.*` take it as `task`.
