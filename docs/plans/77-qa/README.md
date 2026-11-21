# QA 77 — the fixes, checked

**Date:** 2026-11-21. **Build:** branch `1_4_3` at `c7904446` or later, built and launched by the person
(later commits that change only `docs/` need no rebuild).

Every fix made since QA 76 began, and the new gzip reader, checked on a build that has them. None has
been seen working live yet. One plan per part of Verbinal; each is one short session. QA 76's plans keep
their cases not yet run, and their check rows moved here: run QA 77 first.

## The plans

| Part | Plan | Time | The person's part | What it checks | Status |
|---|---|---|---|---|---|
| A | [The assistant's surface](./A-assistant.md) | 15 min | none | 76-A-1 hint words, 76-A-3 screen reads, 74-A-4 the sync's timing and who asked, whole numbers for every tool | 77-A-1 fixed; A1 again and A2–A5 left: close the other assistant first |
| S | [Search](./S-search.md) | 20 min | none | 76-S-1 a name of two words and its radius, the data train's ticks, a page past the last, checking the ADQL editor | done, all PASS |
| R | [Research](./R-research.md) | 10 min | none | 76-R-1 a cutout of a file kept by name, 76-R-2 a copy that would remove | done, all PASS |
| F | [FITS Viewer](./F-fits-viewer.md) | 20 min | F6: a `.fits.gz` from Finder | 76-F-2 a table HDU, a pointing's shape, Search Here's line, gzip FITS | F3b left, 5 min; F6 yours |
| C | [Cube Viewer](./C-cube-viewer.md) | 10 min | none | 76-C-1 the window's 0 and 1, 76-C-2 a fraction for a whole number | done; no gzip cube at CADC |
| V | [Spec Viewer](./V-spec-viewer.md) | 15 min | none | 76-V-1 CADC's gzip `1941103i.fits`, its headers read at CADC | done, all PASS |
| T | [Storage](./T-storage.md) | 10 min | none | a `.fits.gz` kept in storage, opened from there | 77-T-1 fixed; T2b left, 5 min |

Any order; A first, as it reads the standing rules for the rest. After each report the dev team updates
that plan's **Status** and this table.

**Next, after rebuilding from the build above:** close the other assistant in Settings ▸ AI Agent ▸ Connected
Assistants (every session saw "2 assistants"), then A, F3b and T2b: about 25 minutes in all.

## Before the first session (the person)

1. Build and launch from the commit above or later; sign in to CADC.
2. The rest as for QA 76 ([its README](../76-qa/README.md), steps 2–6): external agents allowed, the kinds
   as they were, Results on, one assistant at a time, the window on your desktop and the Mac unlocked.
3. Keep in Downloads what QA 76 left there: `1941103i.fits`, `1525350i.fits`, `1096224f.fits.fz`. The
   plans say which Research records they use.

## Each session

Open a **new chat** in the QA client and paste, with the part's letter:

> Read docs/plans/77-qa/rules.md and docs/plans/77-qa/<letter>-*.md. Run that plan. Write each case to
> your own new report file as soon as it ends. Stop after about 30 minutes.

Click **Allow** in Verbinal when it asks. If the client says "the connection was interrupted repeatedly",
do not press Retry: open a new chat with the same prompt; the report file says where it stopped.

## Reports

`docs/plans/77-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
