# QA 77 · F — FITS Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/F-<date>-<HHMM>.txt`.
**Time:** one session, 20 minutes. **The person:** F6. **Manual:** [04-fits-viewer](../../manual/en/04-fits-viewer.md).

## Status, 2026-11-21

- **Session 1** (`reports/F-2026-11-21-1229.txt`): F1, F2, F4 PASS; F5 SKIPPED (five records, no `.fits.gz`
  under 100 MB); F6 waits for the person.
  - F3: the form holds the crosshair and nothing searched, as the fix says. The report's 77-F-1 is the
    plan's: its line goes to the agent-activity banner and Pending ▸ History, not to `list_activity`'s
    tasks, where the plan looked. Not a bug; F3b reads it where it is.
- **Moved to [QA 78 F](../78-qa/F-fits-viewer.md):** F3b and F6.

## What it checks

- **A pointing** (`7afc2520`, `eb53bc06`): a JCMT 16293 file, 1 × 1 × N, said only "The image could not be
  drawn". It now says it holds one spectrum, its shape written with no thousands separator: 1×1×7742,
  not 1×1×7,742.
- **Search Here** (`7afc2520`, `eb53bc06`): it fills Search's form and does not search; the activity line
  said "Searching".
- **76-F-2** (`eb53bc06`): `select_hdu` of an `_x1d`'s table said "HDU 1 is not an image HDU", never that
  it is a table.
- **gzip** (`f974c4e5`, by the person's word): `open_local_file` of a `.fits.gz` said "is not a FITS file",
  and a gzip under a `.fits` name, as CADC keeps ESPaDOnS `1941103i.fits`, held "nothing" readable. Every
  viewer now reads a gzip uncompressed, from a copy among the app's temporary files; the file never
  changes.
- Covered by a test, not run here: an image with no WCS refuses `search_at_crosshair` ("This image has no
  WCS, so no point of it has a sky position to search at"). QA 76 found no such file at CADC.

## Before you start

On this Mac: `jcmth20070712_00018_01_reduced001_obs_000.fits` (Research 10270473, 7742 channels),
`ofsb27010_x1d.fits` (its Research record), and in `~/Downloads` `1096224f.fits.fz`, `1941103i.fits`,
`1525350i.fits`.

## Cases

| # | Steps | PASS if |
|---|---|---|
| F1 | `open_local_file` the JCMT file above, no viewer. | Refused: "jcmth20070712_00018_01_reduced001_obs_000.fits holds one spectrum (1×1×7742), not an image: open it in Spec Viewer". No comma in 7742. |
| F2 | Open `ofsb27010_x1d.fits` in the FITS Viewer; `select_hdu` 1. | Refused: "HDU 1 is a binary table (SCI), not an image: get_fits_spectrum reads its columns". |
| F3 | `get_search_results` (what Search holds now). `open_local_file` `~/Downloads/1096224f.fits.fz`; `fits_goto_coordinate` its centre (`get_fits_view` gives it); `search_at_crosshair`; then `list_activity`, `get_search_form`, `get_search_results`. | The activity line: "Search's target set to the crosshair (RA°, ±Dec°)", at the crosshair's position. It goes to Search, whose form holds that position, and no search ran: the results are what they were. No "Searching". |
| F4 | `list_local_folder` `~/Downloads`: `1941103i.fits` and `1525350i.fits`. `open_local_file` `1525350i.fits`, then `1941103i.fits`; `get_fits_view` after each. Then `list_local_folder` again. | `1941103i.fits` is `isFITS`, and opens as `1525350i.fits` does: the same HDUs and the same kind of view. Its `sizeBytes` is 7,470,661 before and after: the file itself is not changed. |
| F5 | A CADC file named `.fits.gz`, under 100 MB: look in `get_data_links` of at most five records (JCMT and DAO keep some), and say where you looked. `download_observation` with its `file`; then `open_local_file` it, no viewer; `get_fits_view`. None found: SKIPPED. | It opens under its own name, in the viewer it is for, and `get_fits_view` gives its HDUs. A refusal that names gzip is a finding. |
| F3b | **Session 2.** `open_local_file` `~/Downloads/1096224f.fits.fz`; `fits_goto_coordinate` its centre; `search_at_crosshair`; then say so, and `open_ui` `Pending Changes`; `list_ui_targets` `kind` all; `close_ui`. | With nothing pending, the sheet opens on History. Its newest line: "Search's target set to the crosshair (RA°, ±Dec°)", the crosshair's position to four places. |
| F6 | **(person)** In Terminal, `gzip -k ~/Downloads/1525350i.fits`. Then in Verbinal, FITS Viewer ▸ Open FITS File…, and choose `1525350i.fits.gz`; then drag it from Finder onto Verbinal's Dock icon. | The panel lets you choose it, and its message lists `.fits.gz`. Both open it as `1525350i.fits` opens. Delete `1525350i.fits.gz` after. |

## Clean-up

Close the tabs you opened. Keep the downloads; list in the report any you added (F5).
