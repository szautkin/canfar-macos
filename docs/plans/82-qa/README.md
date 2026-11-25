# QA 82 — a project kept whole, the log's words, and what QA 81 left

**Date:** 2026-11-24. **Build:** branch `1_4_3` at `d413189a` or later, built and launched by the person (later
commits that change only `docs/` need no rebuild).

QA 81 ran every agent part on 2026-11-24 on `4a6a2ebe` ([its reports](../81-qa/reports/)). Every check of
QA 80's fixes passed, and verbinal_analysis 1.6.0 was seen working. It found:

- **16293-2422 had lost its sources.** On 2026-11-22 an assistant made a storage project, empty, while
  16293-2422 was open; closing what was open settled into a save of the project still open, written with
  nothing in it. Fixed in `7cd97afb`. Its files and its 22 runs are untouched; its sources can be put back
  from what its runs name — with your yes (P-R1).
- **81-Z-1:** Remote Analysis's refusals named Spec Viewer's `set_spec_view` (`9cc06caa`).
- **The log's words:** "Deleted Recursively delete…", "Made Create VOSpace folder…" — a summary that did
  not start with its verb was written after another (`d413189a`).

## The fixes to see working

| Finding | What was wrong | Fixed: what you should see | Part |
|---|---|---|---|
| 16293-2422 | a storage project made empty emptied the project open | the open project's `rev` and sources unchanged | P (P-RACEc) |
| — | — | 16293-2422's sources back, those you say yes to | P (P-R1) |
| 81-Z-1 | "(set_spec_view band)" in Remote Analysis | "(set_analysis_view band)" | P (P-Z1c) |
| log verbs | two verbs in a change's line | one, the summary's own | T (T-L1), K |
| QA 81's skips | P-U1a never reached three cautions; K-Z8b, K-Z12 never applied | three cautions folded; both applied | P, K |

## The parts

| Part | Plan | Sessions | The person's part | Allocation |
|---|---|---|---|---|
| T | [Storage, and the log's words](./T-storage.md) | 10 min | — | none |
| K | [Portal](./K-portal-images.md) | 10 min | a row for K-Z8b, a yes for K-Z12 | none |
| X | [Remote Compute](./X-remote-compute.md) | 5 min, only when it can run | — | none |
| P | [Remote Analysis](./P-remote-analysis.md) | 2 × 30 min | the yes for P-R1 | none |
| — | [The person's cases](./persons-cases.md) | yours | S, F, C, V, T, W, K, X, P, A, R, Z, G | as each says |

## Run, 2026-11-24

Every agent part ran on `d9d0f4bb`: every case PASS but those waiting for a session that has ended (K-E2,
X-E1b), SKIPPED. No finding. 16293-2422 has 4 of its 8 sources back; the other four are named in
[P's Status](./P-remote-analysis.md). Left: those four (the person's call), K-E2 and X-E1b when a session
has ended, and [the person's cases](./persons-cases.md).

**Session H, the same day:** the clean-up and the person's cases, the agent guiding — see
[the person's cases](./persons-cases.md). 16293-2422 has 7 of 8 sources; the eighth is named in
[P's Status](./P-remote-analysis.md). Its findings are fixed in `1b0c3f41`…`4aab686b`; their checks, and
the person's cases from G-B1, are [QA 83](../83-qa/README.md).

## Where each part starts

| Part | Starts at | Then |
|---|---|---|
| T | T-L1 | T9 |
| K | K-Z8b | K-Z12, K-E2 |
| X | X-E1b | — |
| P | P-RACEc | P-U1a, P-Z1c, then session 2: P-R1 |

T, K, then P; X whenever the compute session has failed or expired. After each report the dev team updates
that plan's **Status** and this table.

## Before the first session (the person)

1. Build and launch from the commit above or later; sign in to CADC.
2. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one — QA 81 ran beside an idle
   second one (cursor-vscode); close it.
3. Pending empty: QA 81's P left four deletes of `qa81-p` there; apply them.
4. Keep `1941103i.fits` in Downloads.

## Each session

Open a **new chat** in the QA client for each part and session, and paste, with the part's letter:

> Read docs/plans/82-qa/rules.md and docs/plans/82-qa/<letter>-*.md. Run the next session of that plan.
> Write each case to your own new report file as soon as it ends. Stop after about 30 minutes.

Click **Allow** in Verbinal when it asks. If the client says "the connection was interrupted repeatedly",
do not press Retry: open a new chat with the same prompt; the report file says where it stopped.

## Reports

`docs/plans/82-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
