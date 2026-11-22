# QA 79 · T — Storage and the sync

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [09-storage](../../manual/en/09-storage.md),
[14-settings ▸ Storage](../../manual/en/14-settings.md#storage). **Reports:** `reports/T-<date>-<HHMM>.txt`.
**Time:** two sessions of 30 minutes. **Allocation:** none. **The person:** T7's Pause, T8, T-B8, T-B10 (a
second Mac), T-B11.

## Status, 2026-11-21

- **Ran** on `e8deba26` (`reports/T-2026-11-21-1848.txt`): 79-T-1, 79-T-2, 79-T-3 found and fixed; checked in [QA 80 T](../80-qa/T-storage.md), with T4 and the person's cases.
- Not started as a feature. Seen working already: an assistant's `sync_storage`, credited to it and naming its
  slowest request (QA 78 A5); `show_storage_folder`, a folder not there or a file refused, a `.fits.gz`
  uploaded, shown with its icon and downloaded (QA 78 T). A sync that moves nothing takes 30–45 s.
- **Session 1:** T1–T7, then T9 for what you made. **Session 2:** T-B1–T-B9, then T9.

## What we want to know

That any name the person can give a file survives the trip; that nothing outside the person's home can be
reached; that the sync never writes a change twice or loses one.

## Cases

| # | Steps | PASS if |
|---|---|---|
| T1 | `get_storage_quota`; `list_vospace_path` home; `get_vospace_node` a file; `show_storage_folder` a deep folder. | The quota as the Portal card says; the folder; the node; the screen there. |
| T2 | `upload_text_to_vospace` `verbinal-qa-74/qa79-notes.txt`; `read_vospace_file` it, then with an offset. | Uploaded; the text back; the slice. |
| T3 | `upload_file_to_vospace` a small file the person chooses; `download_vospace_file` it (it goes to Downloads). | The same bytes: the node's size and the file's. |
| T4 | `set_vospace_acl` on `verbinal-qa-74`, group read, then back. | Changes and returns; waits as the sharing kind says. |
| T5 | `open_vospace_file` a FITS image, a cube and a spectrum, each with its `viewer`. | Each in its viewer, known by its `vos:` identity. |
| T6 | `list_storage_kinds`; `list_sync_conflicts`. | The kinds the person keeps there; none, or each with why. |
| T7 | **(person)** Pause in Settings ▸ Storage; then `sync_storage`; `list_activity`; `resume_activity` its `id`. | Paused: the call says so and syncs nothing; resumed, it goes on. |
| T-B1 | In `verbinal-qa-74`, `upload_text_to_vospace` files named with a space, accents, `#`, `%`, `?`, `+`, 255 characters, a leading dot; `list_vospace_path`. | Each uploads and lists by its name, or is refused saying why. |
| T-B2 | A folder 20 deep; list it; delete it. | Works. |
| T-B3 | Upload one name twice with different text. | Replaced or refused as `man` says; said either way. |
| T-B4 | A 0-byte file up and down. | Works. |
| T-B5 | `read_vospace_file` past the end; `get_vospace_node` a path that is not there; a path with `../`. | Said; never outside the person's home. |
| T-B6 | Two files of one name from two folders, opened in Spec Viewer, then `sync_storage`. | Two sources, each its own; the sync changes neither. |
| T-B7 | `download_vospace_file` one file twice into Downloads. | The second takes a new name. |
| T-B9 | After an upload: `get_storage_quota`, and the Storage card (`list_ui_targets` on Portal). | Both show the new usage. |
| T8 | **(person)** Settings ▸ Storage: turn one kind on (Saved queries), sync, read its folder; turn it off. | Its folder fills; off, the files stay. |
| T-B8 | **(person)** A folder with thousands of items (`.verbinal/manifests` if there): list and scroll. | Lists within seconds; scrolling smooth. |
| T-B10 | **(person, second Mac)** Change one saved query on each Mac before either syncs: the text on one, the same text differently on the other. | One field: both kept. The same field: storage's stays, this Mac's waits in Conflicts; `resolve_sync_conflict` proposes; the choice is the person's. |
| T-B11 | **(person)** Pause the sync, quit Verbinal, open it. | Still paused, said, until Resume. |
| T9 | Clean-up: `delete_vospace_node` what you made in `verbinal-qa-74/`. | As `permissions` says; only yours. |

## Watch

A name that lists differently from how it was given; a size that differs from the node's. Old bug: the sync
once wrote one change three times (T-B10).
