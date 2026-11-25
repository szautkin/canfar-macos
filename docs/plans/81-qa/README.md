# QA 81 — QA 80's findings, the newest Remote Analysis, and what is left

**Date:** 2026-11-24. **Build:** branch `1_4_3` at `1b737e65` or later, built and launched by the person (later
commits that change only `docs/` need no rebuild).

QA 80 ran on the evening of 2026-11-21 on `468de60f` ([its reports](../80-qa/reports/)). Every fix of
QA 79 it checked passed, but T3c, in part. It found 80-F-1, 80-S-1, 80-T-1 and, in Z's sweep, 80-Z-1 to
80-Z-13, and Z stopped when `list_ui_targets` on Settings ▸ MCP Clients ended the app. This round checks:

- each finding's fix, one short case each (below);
- what no round has seen: verbinal_analysis 1.6.0 and the Inspector's changes (`8310529e`, `05eea02e`,
  `92f66f9a`), in P;
- Z from where it stopped, then its other sessions;
- what needs a session that has ended (K-E2, X-E1b), when there is one;
- the person's cases, all in [one page](./persons-cases.md).

## The fixes to see working

| Finding | What was wrong | Fixed: what you should see | Part |
|---|---|---|---|
| 80-F-1 | an upload into a folder not there waited as "Remove or replace", then failed with HTTP 404 | refused when proposed: "No folder … in your storage: make it first with vospace_mkdir, then upload"; a new file's upload is "Add to your CANFAR storage" | T |
| 80-T-1 | an unreadable file's refusal stopped at "Copy the file in… (truncated)" | the whole sentence, to "…then retry." | T |
| 80-S-1 | `delete_saved_query` said it waits; an assistant's queries were deleted at once | the description says both kinds: its own, and "Remove what an assistant made" | S |
| 80-Z-3 | eight buttons on Results had no name: empty Proposal ID and P.I. Name cells | "Proposal ID: no value"; `unnamed` 0 | S, Z |
| 80-Z-9 | the FITS Viewer with no tab offered no recent file | "RECENTLY OPENED", a button per file | F |
| 80-Z-8, 12, 13 | Recent Launches' Remove and Clear, Settings' Clear Cache and image-discovery Clear had no tool | `remove_recent_launch`, `clear_recent_launches`, `clear_image_cache`, `clear_image_manifests` | K |
| 80-Z-1, 2, 4–7, 10, 11 | controls with no tool and no word of why | a tool the sweep missed, or a row saying it is the person's, in `docs/agent-ui-parity.md` | Z |
| Z's stop | `list_ui_targets` on Settings ▸ MCP Clients ended the app | it answers (`0c366698`) | Z |
| — | three Remote Analysis lines read English on a French Mac | French | the person's G6 |

## The parts

| Part | Plan | Sessions | The person's part | Allocation |
|---|---|---|---|---|
| T | [Storage](./T-storage.md) | 15 min | — | none |
| S | [Search](./S-search.md) | 10 min | — | none |
| F | [FITS Viewer](./F-fits-viewer.md) | 5 min | — | none |
| K | [Portal and Image Discovery](./K-portal-images.md) | 20 min | a word for K-Z8b, a yes for K-Z12 | none |
| X | [Remote Compute](./X-remote-compute.md) | 5 min, when it can run | — | none |
| P | [Remote Analysis](./P-remote-analysis.md) | 2 × 30 min | the yes for session 2 | 3 runs and one `run_code` |
| Z | [Sweeps](./Z-sweeps.md), last | 3 × 30 min | — | none |
| — | [The person's cases](./persons-cases.md) | yours | S, F, C, V, T, W, K, X, P, A, R, Z, G | as each says |

## Closed, 2026-11-24

Run on 2026-11-24 on `4a6a2ebe`, every agent part, in one chat. Each part's **Status** says what passed.
Found: 16293-2422 emptied by a project made while it was open (`7cd97afb`), 81-Z-1 (`9cc06caa`), and
log lines with two verbs (`d413189a`). What is left — the applies no one said yes to, the cases
that wait for an ended session, P-U1a, the person's cases — is [QA 82](../82-qa/README.md).

## Where each part starts

| Part | Starts at | Then |
|---|---|---|
| T | T-F1c | T-F1d, T-F1e, T-F1f, T3d, T9 |
| S | S-B9c | S-Z3c |
| F | F-Z9c | — |
| K | K-Z8a | K-Z8b, K-Z8c, K-Z12, K-Z13, K-E2 |
| X | X-E1b | — |
| P | P-161a | P-U1a, P-U1b, P-U2, P-92, then session 2: P-S1, P-S4, P-S5, P-S6, P10d |
| Z | Z1b | session 2: Z2, Z3; session 3: Z6, Z7 |

In this order, about three and a half hours of sessions: T, S, F, K, X, then P, then Z. The person's cases
whenever suits you. After each report the dev team updates that plan's **Status** and this table.

## Before the first session (the person)

1. Build and launch from the commit above or later; sign in to CADC.
2. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one.
3. **Settings ▸ Storage ▸ Results:** on, if QA 79's R6 left it off.
4. The rest as for QA 76 ([its README](../76-qa/README.md), steps 2–6): the kinds as they are, the compute
   image for P, storage project 16293-2422 there, the window on your desktop, the Mac unlocked.
5. Keep in Downloads `1941103i.fits` and `CGPS_MF1_HI_line_image.cutout-d627e300.fits`.

## Each session

Open a **new chat** in the QA client and paste, with the part's letter:

> Read docs/plans/81-qa/rules.md and docs/plans/81-qa/<letter>-*.md. Run the next session of that plan.
> Write each case to your own new report file as soon as it ends. Stop after about 30 minutes.

Click **Allow** in Verbinal when it asks. If the client says "the connection was interrupted repeatedly",
do not press Retry: open a new chat with the same prompt; the report file says where it stopped.

## Reports

`docs/plans/81-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
