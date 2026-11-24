# QA 80 · K — Portal and Image Discovery

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [06-portal-sessions](../../manual/en/06-portal-sessions.md),
[08-image-discovery](../../manual/en/08-image-discovery.md). **Reports:** `reports/K-<date>-<HHMM>.txt`.
**Time:** one session of 20 minutes. **Allocation:** none — nothing is launched. **The person:** K-B7; K-E2
when a session of theirs has ended.

## Status, 2026-11-21

- QA 79's K ran on `e8deba26`: K1–K8, K-B5, K-B6 PASS; K-B1 FAIL (79-K-2, 79-K-3), K-B3 FAIL (79-K-4);
  79-K-1 in K4, 79-K-5 in K-B6. K-B2 and K-B4 SKIPPED (no limit reached, no desktop app). 79-K-2 was the
  plan's: CANFAR started a session named `q`, so a one-character name is one it takes. The rest fixed in
  `c5eeb241`.
- **New:** a session that has ended — failed, expired, completed — holds no work. CANFAR ends a session at
  its expiry and lists it as Failed until it is deleted. Such a session is said so (`expired`, `note`), its
  card says **Expired**, and deleting it applies at once, whatever Settings ▸ AI Agent says for stopping
  work (the person's decision, 2026-11-21). A live session's delete waits as before.
- **Session 1:** K-B3c, K-B1c, K4c, K-B6c, K-E1, then K-E2 if an ended session is listed. **(person):** K-B7.
- **Run 2026-11-21** (`reports/K-2026-11-21-2058.txt`, `468de60f`): K-B3c, K-B1c, K4c, K-B6c, K-E1
  PASS. K-E2 SKIPPED: no session had ended. K-E2 and K-B7 move to QA 81.

## Cases

| # | Steps | PASS if |
|---|---|---|
| K-B3c | **79-K-4.** `delete_session` `qa80-nosuch`; then `list_pending_proposals`. | Refused at once: "No session qa80-nosuch on the account: list_sessions lists them". Nothing waits. |
| K-B1c | **79-K-3.** `launch_session` type notebook, an image from `list_session_images`, names of 100 characters and of 64. **Do not** send a name of 63 or less: it would launch. | Both refused before anything is sent — nothing in Pending, no session listed: "A session's name is at most 63 characters; this one has 100…" and "…has 64…". |
| K4c | **79-K-1.** `show_launch_form` `tab` `headless`; `close`; then `show_launch_form` `image` a notebook-only image (`list_session_images` type notebook); `list_ui_targets` on the sheet; `close`. | The second answer's `tab` is `standard`, and the sheet shows Standard with that image. Nothing launched. |
| K-B6c | **79-K-5.** `find_images_with_packages` with no packages; then `python` `astropy`. Read the Portal's images card ("N of M discovered", `list_ui_targets`). | Both answers' `coverage.discovered` is the card's N, and `coverage.total` its M. |
| K-E1 | **New.** `list_sessions`; `get_session` of each; read the tool descriptions of `list_sessions`, `get_session` and `delete_session` (tools/list). | Each session as CANFAR lists it; an ended one carries a `note` saying it holds no work and that `delete_session` removes it with no permission, and an expired one `expired: true`; a live one has neither. The descriptions say so, and `delete_session`'s that an ended session's delete applies at once. With none ended, write what is listed. |
| K-E2 | **New, only if K-E1 found an ended session.** Its card on Portal (`list_ui_targets`); `delete_session` it; `list_pending_proposals`; `list_sessions`. Else SKIPPED. | The card says **Expired** for an expired one (Failed for one that failed before its time). The delete applies at once — its summary "Delete session <id>, expired: it holds no work" (or its status) — nothing waits, and it is gone from the list. |
| K-B7 | **(person)** Batch Jobs with many jobs: filter by typing, Show 500 More. | The sheet stays responsive (a past bug froze it with 10,000 jobs). |

## Clean-up

Nothing launched. Close the launch form.
