# QA 78 — the fixes not yet seen working

**Date:** 2026-11-21. **Build:** branch `1_4_3` at `98884323` or later, built and launched by the person
(later commits that change only `docs/` need no rebuild).

Every fix that no session has yet seen working live, and only those:

- the two fixes of QA 77's run, in `c7904446`;
- the refusal of a storage folder that is not there (`98884323`);
- the icon and the file browser's filter for a `.fits.gz` (`25a1e184`);
- the QA 77 A cases that did not run, and Search Here's line, which QA 77 read in the wrong place.

QA 77 is closed: what it left is here. QA 76 keeps its cases not yet run.

## The plans

| Part | Plan | Time | The person's part | What it checks |
|---|---|---|---|---|
| A | [The assistant's surface](./A-assistant.md) | 15 min | none | 77-A-1 a miss told from a tie; 76-A-1 long words cut; 76-A-3 screen reads; 74-A-4 the sync; whole numbers |
| T | [Storage](./T-storage.md) | 10 min | none | 77-T-1 the folder listed is the one named; a folder not there, or a file, refused; a `.fits.gz`'s icon |
| F | [FITS Viewer](./F-fits-viewer.md) | 15 min | F5 | Search Here's line; a `.fits.gz` on this Mac listed, opened, and shown by the file browser |

Run them in this order: A reads the standing rules, and T makes the `.fits.gz` that F opens.

**Done, 2026-11-21:** A, T and F, every case PASS, no findings. **Closed:** F5, the person's, is F-B13 in
[QA 79](../79-qa/README.md).

## Before the first session (the person)

1. Build and launch from the commit above or later; sign in to CADC.
2. **Settings ▸ AI Agent ▸ Connected Assistants:** close every assistant but the QA one. Every QA 77
   session saw "2 assistants", and A stopped on it.
3. The rest as for QA 76 ([its README](../76-qa/README.md), steps 2–6).
4. Keep `1941103i.fits` and `1096224f.fits.fz` in Downloads.

## Each session

Open a **new chat** in the QA client and paste, with the part's letter:

> Read docs/plans/78-qa/rules.md and docs/plans/78-qa/<letter>-*.md. Run that plan. Write each case to
> your own new report file as soon as it ends. Stop after about 30 minutes.

Click **Allow** in Verbinal when it asks. If the client says "the connection was interrupted repeatedly",
do not press Retry: open a new chat with the same prompt; the report file says where it stopped.

## Reports

`docs/plans/78-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
