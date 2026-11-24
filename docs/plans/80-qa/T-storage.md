# QA 80 · T — Storage

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [09-storage](../../manual/en/09-storage.md).
**Reports:** `reports/T-<date>-<HHMM>.txt`. **Time:** one session of 20 minutes. **Allocation:** none.
**The person:** T4's group, T7, T8, T-B8, T-B10, T-B11.

## Status, 2026-11-21

- QA 79's T ran on `e8deba26`: T1–T3, T6, T-B2–T-B7, T-B9 PASS. T5 PARTIAL (79-T-1), T-B1 FAIL (79-T-3),
  79-T-2 on T3's first try. T4 BLOCKED: no group was known. All three fixed in `c5eeb241`.
- **Session 1:** T-B1c, T3c, T5c, T9. **(person):** T4 with a group you name, T7, T8, T-B8, T-B10, T-B11.
- **Run 2026-11-21** (`reports/T-2026-11-21-2053.txt`, `468de60f`): T-B1c, T5c PASS; T9 done (no `qa79`
  file was left). T3c PARTIAL: 80-T-1, the refusal cut at 200 characters, fixed in `b0756e17`.
  The person's T4, T7, T8, T-B8, T-B10, T-B11 move to QA 81.

## What we want to know

That a name storage would take for something else is refused before it is written; that a file Verbinal
cannot read is refused when proposed, saying what to do; that every viewer knows a storage file by its
storage identity.

## Cases

| # | Steps | PASS if |
|---|---|---|
| T-B1c | **79-T-3.** `upload_text_to_vospace` `verbinal-qa-74/qa80#hash.txt` with the text `hash`; then `list_vospace_path` `verbinal-qa-74`. | Refused at once, naming the name: "CANFAR storage cannot take the name “qa80#hash.txt”: … no [ ] { } < > \| ; ? # or marks like them…". No `qa80` node appears. |
| T3c | **79-T-2.** `upload_file_to_vospace` `localPath` a file in the repository, `~/projects/canfar-mac/docs/plans/80-qa/README.md`, to `verbinal-qa-74/qa80-t3.md`. | Refused when proposed — nothing waits in Pending — with "Verbinal cannot read '…': it is outside the app sandbox. Only ~/Downloads and folders the person has granted are readable. Copy the file into Downloads, or ask the person to grant its folder in Storage, then retry." No word of "tmp". |
| T5c | **79-T-1.** `open_vospace_file` a FITS image (viewer `fits`), a cube (viewer `cube`) and a spectrum (viewer `spec`) from your storage; `get_fits_view`; `get_cube_view`; `get_spec_view`; `list_open_tabs`. | Each is known by `vos:<its path from your home>`: `identity` in each view and on each tab, as Spec Viewer gives it. |
| T4 | **(person names a group)** `set_vospace_acl` on `verbinal-qa-74`, group read with the person's group URI, then back. | Changes and returns; waits as the sharing kind says. |
| T7 | **(person)** Pause in Settings ▸ Storage; then `sync_storage`; `list_activity`; `resume_activity` its `id`. | Paused: the call says so and syncs nothing; resumed, it goes on. |
| T8 | **(person)** Settings ▸ Storage: turn one kind on (Saved queries), sync, read its folder; turn it off. | Its folder fills; off, the files stay. |
| T-B8 | **(person)** A folder with thousands of items (`.verbinal/manifests` if there): list and scroll. | Lists within seconds; scrolling smooth. |
| T-B10 | **(person, second Mac)** Change one saved query on each Mac before either syncs: the text on one, the same text differently on the other. | One field: both kept. The same field: storage's stays, this Mac's waits in Conflicts; `resolve_sync_conflict` proposes; the choice is the person's. |
| T-B11 | **(person)** Pause the sync, quit Verbinal, open it. | Still paused, said, until Resume. |
| T9 | Clean-up: `delete_vospace_node` what you made in `verbinal-qa-74/`, and the 4-byte `qa79` file QA 79's T-B1 left there (it holds `hash`; ask the person first, as it is not yours). | As `permissions` says; only those. |
