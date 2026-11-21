# QA 76 — one plan per feature

**Date:** 2026-11-20. **Build:** branch `1_4_3` at `98884323` or later, built and launched by the person (later commits that
change only `docs/` need no rebuild).

**Run [QA 78](../78-qa/README.md) first:** it checks the fixes not yet seen working. [QA 77](../77-qa/README.md),
which checked every fix made since these plans began and the gzip reader, is closed; their check rows moved
there.

**Replaces** [plan 74](../74-qa-full-app.md)'s tracks and [handout 75](../75-qa-run-2.md) for the runs to
come. They ran long, and the QA agent's client stopped three times with "the connection was interrupted
repeatedly". Each plan here is one feature: it says what is done, what is left, in sessions of 45 minutes,
and only that feature's cases. With [the rules](./rules.md), an assistant reads under 15 KB to start.

## The plans

| Feature | Plan | Sessions | The person's part | Allocation | Status |
|---|---|---|---|---|---|
| A | [The assistant's surface](./A-assistant.md) | 1 | Sync Now for A8; A10, A-B6, A-B7, A-B8 | none | A8 and the person's cases left; its fixes in QA 77 |
| S | [Search, ADQL, catalogues](./S-search.md) | 1 more | a typed cone, S-B10, S-B11 | none | session 1 done; session 2: S6b, S10–S12, Break it; its fixes in QA 77 |
| R | [Research](./R-research.md) | 1 | Results off for R6 and R-B5; R-B2's paste and Tags field; R-B6, R-B9; R8's yes | none | one session left; its fixes in QA 77 |
| F | [FITS Viewer](./F-fits-viewer.md) | 1 more, 10 min | F-B4’s yes, F-B8, F-B12 | none | sessions 1–3 done; session 4: F-B5b; its fixes in QA 77 |
| C | [Cube Viewer](./C-cube-viewer.md) | 1 more, 25 min | C-B4 | none | sessions 1–2 done; session 3: the cubes not yet tried; its fixes in QA 77 |
| V | [Spec Viewer](./V-spec-viewer.md) | 2 more | V7’s Export sheet, V9 | none | sessions 1–2 done (V1–V5); session 3: V6–V8, V-B1–V-B4; its fixes in QA 77 |
| P | [Remote Analysis](./P-remote-analysis.md) | 3 | the yes for up to 6 runs; P-B10 | up to 6 runs | not started |
| T | [Storage and the sync](./T-storage-sync.md) | 2 | T7's Pause, T8, T-B8, T-B10, T-B11 | none | not started |
| K | [Portal, batch jobs, Image Discovery](./K-portal-jobs-images.md) | 2 | K5's and K8's yes; K-B7 | one small notebook | not started |
| X | [Remote Compute](./X-remote-compute.md) | 1 | X4's and X-B2's yes; X-B6 | a few short runs | about half left |
| W | [Workflows and the AI Guide](./W-workflows-guide.md) | 1 | W3, on your word | none | not started |
| G | [The Mac app](./G-mac-app.md) | yours | all of it | none | not started |
| Z | [Sweeps](./Z-sweeps.md), last | 2 | Z4, Z5 | none | not started |

Any order, A first and Z last. The dev team updates each plan's **Status** after reading its reports.

## Before the first session (the person)

1. Build and launch from the commit above or later; sign in to CADC.
2. Settings ▸ AI Agent: **Allow external AI agents** on; the kinds as they are (notes and saved things,
   files on this Mac, adding to storage, sessions, batch, and removing what an assistant made allowed; the
   rest Ask me).
3. Settings ▸ Storage ▸ **Results** on (R-B7 turns it off for a moment).
4. For P and X: Settings ▸ AI Compute has the compute image; storage project **16293-2422** is there.
5. One assistant at a time: close any other in Settings ▸ AI Agent ▸ Connected Assistants.
6. Keep Verbinal's window on the desktop you are using, and the Mac awake and unlocked. An assistant can
   bring back a window that is closed, minimized or hidden, but not one on another desktop, and it reads
   nothing on a locked screen.

## Each session

Open a **new chat** in the QA client and paste, with the feature's letter:

> Read docs/plans/76-qa/rules.md and docs/plans/76-qa/<letter>-*.md. Run the next session of that plan.
> Write each case to your own new report file as soon as it ends. Stop after about 45 minutes.

Click **Allow** in Verbinal when it asks. If the client says "the connection was interrupted repeatedly",
do not press Retry: open a new chat with the same prompt; the report file says where it stopped.

## Reports

`docs/plans/76-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after. The
first runs' reports stay where they were: `docs/plans/qa-74-<track>-2026-11-18.txt` and
`qa-75-fixes-2026-11-19.txt`.
