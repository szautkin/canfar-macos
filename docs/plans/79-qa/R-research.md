# QA 79 · R — Research: downloads, cutouts, notes, Move To

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [03-research](../../manual/en/03-research.md).
**Reports:** `reports/R-<date>-<HHMM>.txt`. **Time:** one session of 30 minutes. **Allocation:** none.
**The person:** Results off for R6 and R-B5, then on; R8's yes; R-B2's long half, R-B6, R-B9.

## Status, 2026-11-21

- **Done before:** R1, R3, R4, R5, R7, R9, R-B1, R-B2 (the agent's half), R-B3, R-B4, R-B7, R-B8, R-B10; the
  fixes 76-R-1 and 76-R-2 (QA 77 R).
- **Done** (`reports/R-2026-11-21-1537.txt`): R2, R6, R-B5, R9 PASS; R8 SKIPPED, no yes. No findings.
- **Left, the person's:** turn Settings ▸ Storage ▸ Results back on (it is still off); R8's yes, if you want
  the bundle; R-B2, R-B6, R-B9.

## What we want to know

That a file is never lost between this Mac and storage; that a record and its notes stay one thing whatever
is done to them.

## Before you start

- **Settings ▸ Storage ▸ Results is on**: every download is copied to `Verbinal-Results/research/` within a
  second, so no file stays on this Mac only. R6 and R-B5 need it off: ask the person, and to turn it back on
  after R-B5.
- Small files: DAO spectra such as `dao_r122_1990_000646` (11 KB).

## Cases

| # | Steps | PASS if |
|---|---|---|
| R2 | `show_research_observation` a record whose `places` is `both` (`list_downloaded_observations`), then `list_ui_targets` on Research. | The record's row is the selected one. |
| R6 | **(person: Results off)** Download two small DAO files, each `places: mac`. `show_move_to` the first; `get_move_to_view`; `move_research_files` it, copy to storage. Then `move_research_files` the second with `keepCopy` false. | The sheet as the manual says (Now, After, Copy or Move, what goes); the copy lands in `Verbinal-Results/research/`, the first in both places; the second in storage only. |
| R-B5 | **(Results still off)** A third small DAO file, `places: mac`. `upload_text_to_vospace` `Verbinal-Results/research/<its name>` with `qa79 not the file` (no file of that name is there yet: nothing is written over). Then `move_research_files` it to storage. Then the person turns Results back on. | The text file stays, said; nothing is written over. |
| R8 | Ask the person first, and where: `export_research_bundle` exports all of Research. | Records, notes and files. Without a yes, SKIPPED. |
| R9 | Clean-up: `delete_downloaded_observation` this session's records; `delete_vospace_node` R-B5's text file. The storage copies Results made are the person's. | As `permissions` says. |
| R-B2 | **(person)** Paste 50,000 characters into a record's Notes field; set its tags to `" , ,, x "` with `update_observation_note` and read the Tags field. | Kept whole; the screen does not slow; the Tags field reads `x`. |
| R-B6 | **(person)** Quit Verbinal during a Move; open it again. | Each file is where it was or where it went, never in neither. |
| R-B9 | **(person)** Research's menu ▸ Move into the Database…, then Move Back to a File…. | Every record and note comes through each way; the backup is beside the file. |

## Watch

`places` that disagrees with `list_vospace_path`; a badge that disagrees with `places`; a file in neither
place after any step. A note read after its record is deleted is not a bug: the manual says notes come back
when the observation is kept again.
