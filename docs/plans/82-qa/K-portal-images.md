# QA 82 · K — Portal and Image Discovery

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [06-portal-sessions](../../manual/en/06-portal-sessions.md),
[14-settings](../../manual/en/14-settings.md). **Reports:** `reports/K-<date>-<HHMM>.txt`. **Time:** one
session of 10 minutes. **Allocation:** none. **The person:** a row for K-Z8b, a yes for K-Z12.

## Status, 2026-11-24

- QA 81's K: K-Z8a, K-Z8c, K-Z13 PASS; K-Z12 PASS as proposed then withdrawn. Not yet seen applied:
  `remove_recent_launch` (K-Z8b, no row chosen) and `clear_image_cache` (K-Z12, no yes). K-E2 waits for a
  session that has ended.
- **Session 1:** K-Z8b, K-Z12, then K-E2 if a session has ended.
- **Run 2026-11-24** (`reports/K-2026-11-24-1942.txt`, `d9d0f4bb`): K-Z8b, K-Z12 PASS, both applied by the
  person. K-E2 SKIPPED: no session had ended. Noted, not a bug: the cache on disk is fetched again when the
  Portal is next opened, as the manual says; while the Portal stays open, the launch form uses the list it
  has, so the plan's "navigate_to portal" while on the Portal did not fetch it.

## Cases

| # | Steps | PASS if |
|---|---|---|
| K-Z8b | **The person picks a row** (or none: SKIPPED). `list_recent_launches`; `list_sessions`; `remove_recent_launch` its `id`; `list_pending_proposals`; once it applies, `list_recent_launches`, the Portal's Recent Launches card (`list_ui_targets`), `list_sessions`. | Summary "Remove the launch “<name>” from Recent Launches on this Mac", waiting or applied as `permissions` says for "Remove notes and saved things on this Mac". Then only that row is gone, from the list and the card; `list_sessions` is as before. The session log's line reads "Removed the launch “<name>”…", one verb. |
| K-Z12 | **The person's yes** (else SKIPPED). `list_my_images`. Settings ▸ Portal's Image Cache line (`open_settings` portal; `list_ui_targets`): "Cached …". `clear_image_cache`; the person applies it; the line again. Then `close_settings`, `navigate_to` portal, `show_launch_form` and close it; `open_settings` portal; the line once more. | Applied, the line reads "No cache on disk"; after the Portal and the launch form, "Cached …" with a new time and the images counted. `list_my_images` is as before. The log's line reads "Deleted the image list kept on this Mac…", one verb. |
| K-E2 | **Only if `list_sessions` lists a session that has ended** (failed, expired, completed); else SKIPPED (rule 9). Its card on Portal (`list_ui_targets`); `delete_session` it; `list_pending_proposals`; `list_sessions`. | The card says **Expired** for an expired one (Failed for one that failed before its time). The delete applies at once — its summary "Delete session <id>, expired: it holds no work" (or its status) — nothing waits, and it is gone from the list. |

## Clean-up

Pending empty. Close Settings.
