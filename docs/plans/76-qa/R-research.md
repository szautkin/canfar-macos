# QA 76 · R — Research: downloads, cutouts, notes, Move To

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [03-research](../../manual/en/03-research.md).
**Reports:** `reports/R-<date>-<HHMM>.txt`. **Time:** two sessions of 45 min. **Allocation:** none.
**The person:** R-B6, R-B9, the long half of R-B2, and Results off for R-B7.

## What we want to know

That a file is never lost between this Mac and storage; that a record and its notes stay one thing whatever
is done to them; that cutouts are right.

## Status, 2026-11-20

- **Done, do not run again** (`../qa-74-R-2026-11-18.txt`, `../qa-75-fixes-2026-11-19.txt`): R1, R3, R4,
  R5, R-B1; R-B3 and the agent's half of R-B2's tags (fixed and passed: 74-R-1, 74-R-2); R-B4 outside the
  image and of zero size; R-B10 for an image.
- **Left:** R2's row on screen, R6, R7, R8, R9's storage copies, R-B2's long note, R-B4 across RA 0 and of
  a 1D spectrum, R-B5, R-B7, R-B8, R-B10 with a cube. **(person):** R-B2's 50,000 characters and the Tags
  field, R-B6, R-B9.
- **Session 1:** R2, R6, R7, R-B5, R-B7, R8. **Session 2:** R-B2, R-B4, R-B8, R-B10, R9.

## Before you start

- **Settings ▸ Storage ▸ Results is on**: every download is copied to `Verbinal-Results/research/` within a
  second, so a file is soon in both places. R-B7 needs it off (the person), and back on after.
- Small files: DAO spectra such as `dao_r122_1990_000646` (11 KB). A 1D spectrum: an HST STIS `_x1d` (one
  is in storage at `Verbinal-Results/research/ofsb27010_x1d.fits`). A cube: JCMT HARP raster or ALMA, with
  NAXIS1 and NAXIS2 above 1 in `get_fits_header` (the JCMT 16293 records are single spectra, not cubes).

## Cases

| # | Steps | PASS if |
|---|---|---|
| R2 | `show_research_observation` a record of yours, then `list_ui_targets` on Research. | The record's row is the selected one. |
| R6 | `show_move_to` a record whose file is on this Mac only; `get_move_to_view`; `move_research_files` copy to storage, then move. | The sheet as the manual says (Now, After, Copy or Move, what goes); the copy lands in `Verbinal-Results/research/`; the badges change; after the move, the file is in storage only. |
| R7 | `get_research_file_from_storage` R6's file; `remove_research_file_from_mac` of a file in both places; `remove_research_file_from_storage` of a copy you sent. | The file comes back; each removal waits or applies as `permissions` says; the last copy is never removed. |
| R-B5 | If `storage_rules` allows it: `upload_text_to_vospace` `Verbinal-Results/research/<a file's name>` with other text; then `move_research_files` that record to storage. Else SKIPPED. | The file in storage stays, said; the others go. |
| R-B7 | **(person)** Results off. Download a small DAO file; `get_downloaded_observation` says `places: mac`; `remove_research_file_from_mac` it. | Refused: `<file> has no other copy: removing this one would lose it.` Nothing in Pending. Results back on. |
| R8 | Ask the person first, and where: `export_research_bundle` exports all of Research. | Records, notes and files. Without a yes, SKIPPED. |
| R-B2 | A note of 2,000 characters; one with emoji and Arabic; tags `" , ,, x "`. **(person)** Paste 50,000 characters into a record's Notes field, and read the Tags field after the tags call. | Kept whole; tags `["x"]` and the Tags field reads `x`; the screen does not slow. |
| R-B4 | `get_cutout_options` and `download_cutout` of an image whose footprint crosses RA 0 (search a cone at RA 0, Dec 0 for a small one); then of the 1D `_x1d` spectrum. | Across 0h works; the spectrum is refused, saying why. |
| R-B8 | Delete one of your records whose file is open in the FITS Viewer. | The viewer keeps working or says the file is gone; nothing crashes. |
| R-B10 | Open one Research file in the FITS Viewer, the Cube Viewer and Spec Viewer, one after another quickly; the cube in the Cube Viewer. | Each opens (a past bug cancelled the open on the way). |
| R-B6 | **(person)** Quit Verbinal during a Move; open it again. | Each file is where it was or where it went, never in neither. |
| R-B9 | **(person)** Research's menu ▸ Move into the Database…, then Move Back to a File…. | Every record and note comes through each way; the backup is beside the file. |
| R9 | Clean-up: `delete_downloaded_observation` your records; the storage copies of the first run, waiting in Pending, are the person's. | As `permissions` says. |

## Watch

`places` that disagrees with `list_vospace_path`; a badge that disagrees with `places`; a file in neither
place after any step. A note read after its record is deleted is not a bug: the manual says notes come back
when the observation is kept again.
