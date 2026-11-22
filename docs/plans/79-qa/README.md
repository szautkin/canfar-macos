# QA 79 — the rest of the app

**Date:** 2026-11-21. **Build:** branch `1_4_3` at `5872b64a` or later, built and launched by the person (later
commits that change only `docs/` need no rebuild).

Every case not yet run, in every part of Verbinal. QA 76's parts left them, and seven parts never started.
Every fix found by QA 76, 77 and 78 has now been seen working, so none is repeated here. Each part is one
file, with only its cases still to run; each case keeps its QA 76 number, so a verdict can be traced.
QA 76 and QA 78 are closed: QA 78's one open case, the person's F5, is F-B13 here.

## The parts

| Part | Plan | Sessions | The person's part | Allocation |
|---|---|---|---|---|
| S | [Search, ADQL, catalogues](./S-search.md) | 2 × 30 min | S-B3, S-B10, S-B11 | none |
| R | [Research](./R-research.md) | 1 × 30 min | Results off for R6 and R-B5; R8's yes; R-B2, R-B6, R-B9 | none |
| F | [FITS Viewer](./F-fits-viewer.md) | 10 min | F-B4's yes, F-B8, F-B12, F-B13 | none |
| C | [Cube Viewer](./C-cube-viewer.md) | 1 × 25 min | C-B4 | none |
| V | [Spec Viewer](./V-spec-viewer.md) | 2 × 30 min | V7's sheet, V9 | none |
| A | [The assistant's surface](./A-assistant.md) | 10 min | Sync Now for A8; A10, A-B6, A-B7, A-B8 | none |
| X | [Remote Compute](./X-remote-compute.md) | 1 × 30 min | X-B2's and X4's yes; X-B6 | a few short runs |
| T | [Storage and the sync](./T-storage-sync.md) | 2 × 30 min | T7's Pause, T8, T-B8, T-B10, T-B11 | none |
| W | [Workflows and the AI Guide](./W-workflows-guide.md) | 1 × 30 min | W3, on your word | none |
| K | [Portal, batch jobs, Image Discovery](./K-portal-jobs-images.md) | 2 × 30 min | K5's and K8's yes; K-B7 | one small notebook |
| P | [Remote Analysis](./P-remote-analysis.md) | 3 × 30 min | the yes for up to 6 runs; P-B10 | up to 6 runs |
| G | [The Mac app](./G-mac-app.md) | yours | all of it | none |
| Z | [Sweeps](./Z-sweeps.md), last | 2 × 30 min | Z4, Z5 | none |

**Status, 2026-11-21: closed.** S, R, F, C and V ran on `e8deba26` (its app is `9810bda5`'s), their findings fixed in `5872b64a`. A, X, T, W, K and P ran on `e8deba26` — older than rule 1 allowed, as each read the build from an earlier report — and their findings are fixed in `c5eeb241`, but 79-P-3 (Template redshift on 3C 273, the person's). Every check of those fixes, the person's cases, Z and G go on in [QA 80](../80-qa/README.md). **Settings ▸ Storage ▸ Results is still off** from R6: turn it back on.

In this order, about ten hours of sessions: the parts already begun first, then those never started, the
runs last but Z. G is yours, whenever suits you. After each report the dev team updates that plan's
**Status**.

## Before the first session (the person)

1. Build and launch from the commit above or later; sign in to CADC.
2. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one.
3. The rest as for QA 76 ([its README](../76-qa/README.md), steps 2–6): the kinds as they are, Results on,
   the compute image for X and P, storage project 16293-2422 there, the window on your desktop, the Mac
   unlocked.
4. Keep in Downloads what earlier runs left: `1941103i.fits`, `1525350i.fits`, `1096224f.fits.fz`, and
   `qa78-1941103i.fits.gz` for F-B13.

## Each session

Open a **new chat** in the QA client and paste, with the part's letter:

> Read docs/plans/79-qa/rules.md and docs/plans/79-qa/<letter>-*.md. Run the next session of that plan.
> Write each case to your own new report file as soon as it ends. Stop after about 30 minutes.

Click **Allow** in Verbinal when it asks. If the client says "the connection was interrupted repeatedly",
do not press Retry: open a new chat with the same prompt; the report file says where it stopped.

## Reports

`docs/plans/79-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
