# QA 77 · R — Research

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/R-<date>-<HHMM>.txt`.
**Time:** one session, 10 minutes. **The person:** nothing. **Manual:** [03-research](../../manual/en/03-research.md).

## Status, 2026-11-21

**Done** (`reports/R-2026-11-21-1210.txt`): R1 and R2 PASS.

## What it checks (`3c59916a`)

- **76-R-1:** a cutout of the HST `ofsb27010_x1d.fits`, kept in Research by its name with no main file,
  said "none is on this computer" while it was. The record's one file here is now the file a cutout is
  of, so it is refused for what it is: a spectrum table, with no image to cut.
- **76-R-2:** `move_research_files` with `keepCopy: true`, on a record already in both places, proposed
  "Remove from This Mac". A copy now never removes: it is refused, there being nothing to copy.

## Before you start

`list_downloaded_observations`: the record of `ofsb27010_x1d.fits` (WDFS0458-56, HST), and one record
whose `places` is `both`. With Results on, every download is in both places.

## Cases

| # | Steps | PASS if |
|---|---|---|
| R1 | `get_cutout_options` `publisherId` of the `ofsb27010_x1d.fits` record. Then `download_cutout` the same `publisherId`, `artifactId` `mast:HST/product/ofsb27010_x1d.fits`, `cutBy` `local`, `circle` of 0.01° at the record's position. | The local way is this Mac's file, unavailable, and the cutout refused, for what the file is: "the file has no uncompressed 2-D image with sky coordinates to cut". Never "none is on this computer". Nothing downloaded. |
| R2 | On the record in both places: `move_research_files` `to` `storage`, `keepCopy` true. Then `list_pending_proposals`, and the record again. | Refused: "nothing to copy, and a copy removes nothing: every file is already in your storage. To keep only that copy, call with keepCopy false, to storage — " and the record's title. Nothing waits in Pending, and the record is still `both`. |

## Clean-up

Nothing is made.
