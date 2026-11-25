# QA 81 · K — Portal and Image Discovery

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [06-portal-sessions](../../manual/en/06-portal-sessions.md),
[08-image-discovery](../../manual/en/08-image-discovery.md), [14-settings](../../manual/en/14-settings.md).
**Reports:** `reports/K-<date>-<HHMM>.txt`. **Time:** one session of 20 minutes. **Allocation:** none —
nothing is launched or probed. **The person:** a word for K-Z8b, a yes for K-Z12; their other cases are in
[the person's cases](./persons-cases.md).

## Status, 2026-11-24

- QA 80's K ran on `468de60f`: K-B3c, K-B1c, K4c, K-B6c, K-E1 PASS. K-E2 SKIPPED: no session had ended.
- **New tools** (QA 80 Z1 found these controls with none): `remove_recent_launch` and
  `clear_recent_launches` (Recent Launches' Remove and Clear, 80-Z-8), `clear_image_cache` (Settings ▸
  Portal ▸ Clear Cache, 80-Z-12), `clear_image_manifests` (Settings ▸ Image Discovery ▸ Clear, 80-Z-13).
- **Session 1:** K-Z8a, K-Z8b, K-Z8c, K-Z12, K-Z13, then K-E2 if a session of the person's has ended.
- **Run 2026-11-24** (`reports/K-2026-11-24-1745.txt`, `4a6a2ebe`): K-Z8a, K-Z8c, K-Z13 PASS; K-Z12
  PASS as proposed then withdrawn (no yes to apply). K-Z8b SKIPPED: the person chose no row.
  K-E2 SKIPPED: no session had ended. The applies left go to QA 82.

## What we want to know

That each new tool does what its control does, and only that — a row, not a session; a list kept on this
Mac, not CANFAR's — that an id not listed is refused when proposed, and that each waits or applies as its
kind says.

## Cases

| # | Steps | PASS if |
|---|---|---|
| K-Z8a | **New.** `man` `remove_recent_launch`, `clear_recent_launches`, `clear_image_cache`, `clear_image_manifests`. `list_recent_launches`. Then `remove_recent_launch` with a made-up UUID, and with `qa81`; `list_pending_proposals`. | Each description says which control it is and what stays (no session stopped; the images the person added and the launch defaults stay; running probes carry on), and ends with its kind: "Remove notes and saved things on this Mac" for the first, "Clear or delete everything at once" for the others. Refused at once: "No recent launch <id>: list_recent_launches lists them" and "id is not a launch's id: list_recent_launches gives them". Pending empty. |
| K-Z8b | **New, the person's word.** Ask the person which recent launch may go (or none: SKIPPED). `list_sessions`; `remove_recent_launch` its `id`; `list_pending_proposals`; once it applies, `list_recent_launches`, the Portal's Recent Launches card (`list_ui_targets`), `list_sessions`. | Summary "Remove the launch “<name>” from Recent Launches on this Mac". It waits or applies as `permissions` says for "Remove notes and saved things on this Mac". Then that row is gone from the list and the card, every other row stays, and `list_sessions` is as before. |
| K-Z8c | **New, proposed then withdrawn** (rule 10). `clear_recent_launches`; `list_pending_proposals`; `withdraw_proposal`; `list_recent_launches`. | It waits: "Empty Recent Launches on this Mac", of the kind "Clear or delete everything at once". After the withdrawal Pending is empty and every launch is still listed. |
| K-Z12 | **New, the person's yes** (else proposed then withdrawn, rule 10). `list_my_images`. Settings ▸ Portal's Image Cache line (`open_settings` portal; `list_ui_targets`): "Cached …". `clear_image_cache`; the person applies it; the line again. Then `close_settings`, `navigate_to` portal, `show_launch_form` and close it; `open_settings` portal; the line once more. | Summary "Delete the image list kept on this Mac; it is fetched again when needed", waiting as "Clear or delete everything at once". Applied, the line reads "No cache on disk"; after the Portal and the launch form, "Cached …" with a new time and the images counted. `list_my_images` is as before. |
| K-Z13 | **New, proposed then withdrawn** (rule 10) — never applied: finding each image's packages again takes a probe job. `find_images_with_packages` with no packages (note `coverage`); `clear_image_manifests`; `list_pending_proposals`; `withdraw_proposal`; `find_images_with_packages` again. | It waits: "Forget every image looked into, and what each has installed", of the kind "Clear or delete everything at once". After the withdrawal, `coverage` is as before. |
| K-E2 | **Only if `list_sessions` lists a session that has ended** (failed, expired, completed); else SKIPPED (rule 9). Its card on Portal (`list_ui_targets`); `delete_session` it; `list_pending_proposals`; `list_sessions`. | The card says **Expired** for an expired one (Failed for one that failed before its time). The delete applies at once — its summary "Delete session <id>, expired: it holds no work" (or its status) — nothing waits, and it is gone from the list. |

## Clean-up

Pending empty. Close Settings.
