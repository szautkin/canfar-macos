# QA 97 — whose work an event is, and what it says

**Date:** 2026-12-17. **Build:** branch `events` at the commit rule 1 names, or later, built and launched by the
person (later commits that change only `docs/` need no rebuild).

[Plan 97](../97-events-signal.md) answers the QA review of 2026-12-17 (`dev_info/qa_review_subs.txt`): an
assistant subscribed to its own `request.finished` heard the storage sync's requests as its own, and the
Portal's list kept current; it had no event for a hidden window; an operation's end did not say how long it
took or what it asked. Its oracle O7 holds whose work each request is, and O6 what an operation's events say;
what they cannot see is the same workflow again in a real Claude Code, and in Claude Desktop. That is this
round. One case (S-8) is optional, and not PASS or FAIL: it finds why a `run_code` file was public. The
person decided D5 without it (leave as is): run it only if they ask.

| What | Where in the plan | Cases |
|---|---|---|
| The review's workflow: a `mine` stream hears the assistant's own requests only | tier 0 (F1–F3) | S-1 |
| An assistant's change that wakes the sync: the sync is Verbinal's, and the log says so | tier 0 (D1) | S-2 |
| The Portal's list kept current is Verbinal's | tier 0 (F1) | S-3 |
| A run waited on by its event; its requests name `run_code` and its line | tiers 1, 2 | S-4 |
| A sync's and a line's end: how long, how many requests, which line | tier 2 | S-5 |
| One line of the activity bar, by its number | tier 2 | S-6 |
| The window hidden, minimized, closed and back: `window.changed` | tier 3 | S-7 |
| Files `run_code` writes: why public (optional; D5 is decided) | tier 4 | S-8 |
| What the words say: which events to hear | tier 1 | S-9 |
| The same with `list_events` alone, in Claude Desktop | all | [D-1 to D-4](./D-desktop.md) |

## The parts

- **[S](./S-signal.md):** the person's **Claude Code**, with MCP events on, guiding the person where a case
  needs them. A session is about 30 minutes; the next starts where the report stops.
- **[D](./D-desktop.md):** the person's **Claude Desktop**, which has no MCP events: the same with
  `list_events` and `wait_seconds`. One session.

## Before the first session (the person)

1. **Quit every Verbinal first** (⌘Q until none is left in the Dock), then build and launch from the commit
   above or later; sign in to CADC. **Settings ▸ Storage:** the sync on, with at least the Searches
   collection chosen (S-1, S-2, S-5). **Settings ▸ AI Compute:** a compute image chosen (S-4, S-8).
2. **Claude Code v2.1.345 or later**, signed in with claude.ai, with `verbinal-canfar` added (AGENTS.md,
   step 4) and pointing at this build. Start it from a terminal in this repository with events on:
   `CLAUDE_CODE_EXPERIMENTAL_MCP_EVENTS=1 MCP_PROTOCOL_NEGOTIATION=auto CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=0 claude`.
   Not in `bypassPermissions` or `dontAsk`: Claude Code cannot subscribe there.
3. **For part D:** Claude Desktop with `verbinal-canfar` pointing at the same build (Settings ▸ MCP Clients
   shows the command).
4. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one. Pending empty.

## Each session

Open a **new** Claude Code session, as in step 2, and paste:

> Read docs/plans/76-qa/rules.md, docs/plans/97-qa/rules.md and docs/plans/97-qa/S-signal.md.
> Run the next session of that plan, guiding me where a case needs me. Write each case to your own new
> report file as soon as it ends. Stop after about 30 minutes.

For part D, in Claude Desktop, paste the same with `D-desktop.md`; Claude Desktop cannot read this
repository, so paste the three files' text after it.

## Reports

`docs/plans/97-qa/reports/S-<YYYY-MM-DD>-<HHMM>.txt` and `D-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never
edited after. Claude Desktop gives its report in the chat: the person saves it there.
