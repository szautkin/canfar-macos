# QA 96 — events: what an assistant hears without asking

**Date:** 2026-12-16. **Build:** branch `events` at the commit rule 1 names, or later, built and launched by the
person (later commits that change only `docs/` need no rebuild).

[Plan 96](../96-agent-events.md) lets an assistant hear what happens in Verbinal as it happens, instead of
asking again and again: the MCP Events extension (`events/list`, `events/stream`, `events/poll`) for clients
on MCP 2026-07-28, and `list_events` with `wait_seconds` for every client. Its oracles hold the rules in
tests; what they cannot see is a real Claude Code subscribing, hearing and acting, Verbinal quitting under
it, and the person stopping a stream. That is this round.

| What | Where in the plan | Cases |
|---|---|---|
| Claude Code finds Verbinal's events and subscribes | tier 2 | E-1, E-2 |
| A request, a search, the screen, a viewer, Settings: each heard once, at once | tiers 1, 4 | E-3 to E-6 |
| A platform session's or batch job's status, as it moves | tier 4 | E-7 |
| No one's words in an event | E5, D6 | E-8 |
| Verbinal quits and comes back: the streams stay | tier 3 | E-9 |
| Connected Assistants shows each stream; Stop ends one | tier 5, D4 | E-10 |
| The session ends: the streams end, saying why | E6 | E-11 |
| The idle end, told five minutes before | tier 4 | E-12 |
| `list_events` waits for the next, for any client | part W | E-13 |
| The tool list's change, told | tier 0 | E-14 |
| How many events a busy hour makes (D7) | D7 | D7-1 |

## The part

One part, [E](./E-events.md): the QA assistant is the person's **Claude Code**, with MCP events on, guiding
the person where a case needs them. A session is about 30 minutes; the next starts where the report stops.

## Before the first session (the person)

1. **Quit every Verbinal first** (⌘Q until none is left in the Dock), then build and launch from the commit
   above or later; sign in to CADC.
2. **Claude Code v2.1.345 or later** (`claude --version`), signed in with claude.ai (Pro, Max or Ultra),
   with `verbinal-canfar` added (AGENTS.md, step 4). Start it from a terminal with events on:
   `CLAUDE_CODE_EXPERIMENTAL_MCP_EVENTS=1 claude`. Not in `bypassPermissions` or `dontAsk`: Claude Code
   cannot subscribe there. Code Mode off; if Claude has no tool for events, also
   `CLAUDE_CODE_EXPERIMENTAL_CODE_MODE=0`, and a new session.
3. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one.
4. Pending empty. Keep `1941103i.fits` in Downloads (E-5).

## Each session

Open a **new** Claude Code session, as in step 2, in this repository, and paste:

> Read docs/plans/76-qa/rules.md, docs/plans/96-qa/rules.md and docs/plans/96-qa/E-events.md.
> Run the next session of that plan, guiding me where a case needs me. Write each case to your own new
> report file as soon as it ends. Stop after about 30 minutes.

## Reports

`docs/plans/96-qa/reports/E-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
