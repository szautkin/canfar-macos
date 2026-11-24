# QA 80 — QA 79's fixes, and what is left

**Date:** 2026-11-21. **Build:** branch `1_4_3` at `c5eeb241` or later, built and launched by the person (later
commits that change only `docs/` need no rebuild).

QA 79's parts A, X, T, W, K and P ran on build `e8deba26`, older than its rules allowed: the fixes of
`5872b64a` were not in it. Their verdicts stand where the code has not changed since. This round checks:

- every finding of QA 79, fixed in `c5eeb241` (the list below), one short case each;
- the checks QA 79 wrote for `5872b64a` and nobody ran (S, F, C, V);
- what is new: a session that has ended — failed, expired, completed — is said so, and deleting it applies
  at once, with no permission (the person's decision, 2026-11-21);
- the cases QA 79 left: the person's, Z's sweeps, and G.

Each part is one file. A case keeps its QA 76 number; a check of a fix adds a letter (`K-B1c`).

## The fixes to see working

| Finding | What was wrong | Fixed: what you should see | Part |
|---|---|---|---|
| 79-K-1 | `show_launch_form` of a notebook image answered tab "headless" while Standard showed | the tab the form shows | K |
| 79-K-2 | — (the plan's: CANFAR takes a one-character name) | `q` starts, as it did | K |
| 79-K-3 | a 100-character name was sent; HTTP 500 | refused before anything is sent: at most 63 characters | K |
| 79-K-4 | `delete_session` of an unknown id waited in Pending | refused at once: not on the account | K |
| 79-K-5 | the images card said 222 discovered, `coverage` 299 | the same count: the catalogue's images with a manifest | K |
| new | an expired session read Failed, and nothing said how it goes | `expired: true` and a `note`; its delete applies at once | K, X |
| new (QA 79 X) | Stop left an expired compute session listed Failed | Stop and `stop_compute` delete it too, at once | X |
| 79-T-1 | the image and the cube were known by a temporary path | `identity` `vos:…` in `get_fits_view`, `get_cube_view`, `list_open_tabs` | T |
| 79-T-2 | an unreadable file was refused at apply, naming "tmp" | refused when proposed: outside the sandbox, what to do | T |
| 79-T-3 | `qa79#hash.txt` was stored as `qa79` | `#` refused, as `?` and `%` are | T |
| 79-W-1 | a guide named `describe_app` waited in Pending | refused at once: a tool's name | W |
| W-B2 | "invalidStep(5, count: 1)", "notLocal" | words (fixed in `5872b64a`, not in the build W ran) | W |
| 79-P-1 | Baseline windows outside the spectrum: a job ran, then refused | refused before anything runs; no failed run kept | P |
| 79-P-2 | a new project listed the open one's failed run; 300 characters failed in the file system's words | a new project has no runs; at most 200 characters, said | P |
| 79-P-3 | Template redshift on 3C 273: z 0.019, not 0.158 | **not fixed**: the person's decision on the templates (see P) | P |
| 79-P-4 | tools said "± σ" of values that have none | "no σ" for Baseline's rms, Line moments' peak channel, Stack epochs' ends | P |
| 79-P-5 | a run's `call` gave a GHz band in nm, saying nothing | `call.unit` says the unit its band is in | P |
| 79-P-6 | Put It Back gave a new id | the id it had | P |
| 79-P-7 | a copy to storage took only `project.json`; removing the Mac copy lost two products | the copy takes the runs and products; the Mac copy stays while storage lacks a file | P |
| 79-P-8 | a run whose folder never reached storage could not be deleted | it is deleted | P |

## The parts

| Part | Plan | Sessions | The person's part | Allocation |
|---|---|---|---|---|
| S | [Search](./S-search.md) | 10 min | S-B3, S-B10, S-B11 | none |
| R | [Research](./R-research.md) | yours | Results back on; R8's yes, R-B2, R-B6, R-B9 | none |
| F | [FITS Viewer](./F-fits-viewer.md) | 10 min | F-B4's yes, F-B8, F-B12, F-B13 | none |
| C | [Cube Viewer](./C-cube-viewer.md) | 10 min | C-B4 | none |
| V | [Spec Viewer](./V-spec-viewer.md) | 10 min | V7's sheet, V9 | none |
| T | [Storage](./T-storage.md) | 20 min | T4's group, T7, T8, T-B8, T-B10, T-B11 | none |
| W | [Workflows and the AI Guide](./W-workflows-guide.md) | 10 min | W3, on your word | none |
| K | [Portal and Image Discovery](./K-portal-images.md) | 20 min | K-B7; an ended session, when you have one | none |
| X | [Remote Compute](./X-remote-compute.md) | 15 min | X-B6; a failed compute session, when there is one | one start |
| P | [Remote Analysis](./P-remote-analysis.md) | 2 × 30 min | the yes for 2 runs; P-B10; P6's decision | 2 runs |
| A | [The assistant's surface](./A-assistant.md) | 5 min, then yours | A10, A-B6, A-B7, A-B8 | none |
| Z | [Sweeps](./Z-sweeps.md), last | 2 × 30 min | Z4, Z5 | none |
| G | [The Mac app](./G-mac-app.md) | yours | all of it | none |

## Closed, 2026-11-24

Run on 2026-11-21 on `468de60f`, every part but G and R. Each part's **Status** says what passed. Its
findings — 80-F-1, 80-S-1, 80-T-1, 80-Z-1 to 80-Z-13, and Z's stop on Settings ▸ MCP Clients — are fixed
in `0c366698`, `2d534cc4`…`be49b0c5` and `1b737e65`. What is left, and the checks of those fixes, are
[QA 81](../81-qa/README.md).

## Where each part starts

| Part | Starts at | Then |
|---|---|---|
| S | S-B4b | S11b, S-B9b |
| F | F-B5c | F-T1c |
| C | C-B1c | C-T1c |
| V | V-B1b | — |
| T | T-B1c | T3c, T5c, T9 |
| W | W-B4c | W-B2c, W4 |
| K | K-B3c | K-B1c, K4c, K-B6c, K-E1, K-E2 |
| X | X-E1 | X-E2 |
| P | P-B2c | P-B4c, P-D1, P-D2, then session 2: P9c, P-B7c, P-C1, P10c |
| A | A-C1 | — |
| Z | Z1 | Z2, Z3, Z6, Z7 |

In this order, about four hours of sessions: the short checks first (S, F, C, V, T, W, K, X), then P, then
Z. G, R, A and the person's cases whenever suits you. After each report the dev team updates that plan's
**Status**.

## Before the first session (the person)

1. Build and launch from the commit above or later; sign in to CADC.
2. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one.
3. **Settings ▸ Storage ▸ Results:** on (QA 79's R6 left it off).
4. The rest as for QA 76 ([its README](../76-qa/README.md), steps 2–6): the kinds as they are, the compute
   image for X and P, storage project 16293-2422 there, the window on your desktop, the Mac unlocked.
5. Keep in Downloads `1941103i.fits` and `qa78-1941103i.fits.gz`.

## Each session

Open a **new chat** in the QA client and paste, with the part's letter:

> Read docs/plans/80-qa/rules.md and docs/plans/80-qa/<letter>-*.md. Run the next session of that plan.
> Write each case to your own new report file as soon as it ends. Stop after about 30 minutes.

Click **Allow** in Verbinal when it asks. If the client says "the connection was interrupted repeatedly",
do not press Retry: open a new chat with the same prompt; the report file says where it stopped.

## Reports

`docs/plans/80-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
