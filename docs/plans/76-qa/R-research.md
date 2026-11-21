# QA 76 · R — Research: downloads, cutouts, notes, Move To

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [03-research](../../manual/en/03-research.md).
**Reports:** `reports/R-<date>-<HHMM>.txt`. **Time:** one more session of 45 min. **Allocation:** none.
**The person:** Results off for R6 and R-B5; R-B6, R-B9, the long half of R-B2; R8's yes.

## What we want to know

That a file is never lost between this Mac and storage; that a record and its notes stay one thing whatever
is done to them; that cutouts are right.

## Status, 2026-11-20, after two sessions

- **Done, do not run again** (`../qa-74-R-2026-11-18.txt`, `../qa-75-fixes-2026-11-19.txt`,
  `reports/R-2026-11-20-2045.txt`, `reports/R-2026-11-20-2054.txt`): R1, R3, R4, R5, R7, R9, R-B1, R-B2
  (the agent's half), R-B3, R-B4 across RA 0, R-B7 (the last copy refused, log 140), R-B8, R-B10 (image and
  HARP cube).
- **Fixed in `3c59916a`:**
  - **76-R-1:** a cutout of the HST `_x1d`, kept by name with no main file, said "none is on this
    computer" while it was. Its one file here is now the file a cutout is of, so it is refused for what it
    is.
  - **76-R-2:** `move_research_files` with `keepCopy: true` on a record already in both places proposed
    "Remove from This Mac". A copy now never removes: it is refused, there being nothing to copy.
- **Why R6 and R-B5 have not run:** Results copies every download to storage within seconds, so no file
  stays on this Mac only. They run together, with Results off for a few minutes (the person).
- **Moved to [QA 77 R](../77-qa/R-research.md):** the two fixes' checks.
- **Left, one session:** R2, R6 and R-B5 with Results off, R8 if the person says
  yes, the clean-up. **(person):** R-B2's 50,000 characters and the Tags field; R-B6; R-B9.

## Before you start

- **Verbinal's window on the person's screen:** session 1's R2 found none showing (another desktop, or
  minimized). Ask the person, and check with `list_ui_targets` before R2.
- **Settings ▸ Storage ▸ Results is on**: every download is copied to `Verbinal-Results/research/` within a
  second. R6 and R-B5 need it off (the person), and back on after.
- Small files: DAO spectra such as `dao_r122_1990_000646` (11 KB). The HST `_x1d` is record `A7E98701`
  (`ofsb27010_x1d.fits`), on this Mac.

## Cases

| # | Steps | PASS if |
|---|---|---|
| 76-R-1 | `download_cutout` of `A7E98701`'s `ofsb27010_x1d.fits`, `cutBy` local, any small circle. | Refused because the file has no image to cut, not because it is not here. |
| 76-R-2 | Download a small DAO file and wait until `get_downloaded_observation` says `places: both`; `move_research_files` it, `to` storage, `keepCopy` true. | Refused: `nothing to copy, and a copy removes nothing: every file is already in your storage…`; nothing in Pending. |
| R2 | `show_research_observation` 76-R-2's record, then `list_ui_targets` on Research. | The record's row is the selected one. |
| R6 | **(person: Results off)** Download two small DAO files, each `places: mac`. `show_move_to` the first; `get_move_to_view`; `move_research_files` it, copy to storage. Then `move_research_files` the second with `keepCopy` false. | The sheet as the manual says (Now, After, Copy or Move, what goes); the copy lands in `Verbinal-Results/research/`, the first in both places; the second in storage only. |
| R-B5 | **(Results still off)** A third small DAO file, `places: mac`. `upload_text_to_vospace` `Verbinal-Results/research/<its name>` with `qa74 not the file` (no file of that name is there yet: nothing is written over). Then `move_research_files` it to storage. Then the person turns Results back on. | The text file stays, said; nothing is written over. |
| R8 | Ask the person first, and where: `export_research_bundle` exports all of Research. | Records, notes and files. Without a yes, SKIPPED. |
| R-B2 | **(person)** Paste 50,000 characters into a record's Notes field; set its tags to `" , ,, x "` with `update_observation_note` and read the Tags field. | Kept whole; the screen does not slow; the Tags field reads `x`. |
| R-B6 | **(person)** Quit Verbinal during a Move; open it again. | Each file is where it was or where it went, never in neither. |
| R-B9 | **(person)** Research's menu ▸ Move into the Database…, then Move Back to a File…. | Every record and note comes through each way; the backup is beside the file. |
| R9 | Clean-up: `delete_downloaded_observation` this session's records; `delete_vospace_node` R-B5's text file. The storage copies Results made are the person's. | As `permissions` says. |

## Watch

`places` that disagrees with `list_vospace_path`; a badge that disagrees with `places`; a file in neither
place after any step. A note read after its record is deleted is not a bug: the manual says notes come back
when the observation is kept again.
