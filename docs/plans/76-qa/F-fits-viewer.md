# QA 76 · F — FITS Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [04-fits-viewer](../../manual/en/04-fits-viewer.md).
**Reports:** `reports/F-<date>-<HHMM>.txt`. **Time:** three sessions of 45 min. **Allocation:** none.
**The person:** F-B8, F-B12, F-B4's yes for its size and its memory in Activity Monitor.

## What we want to know

That what the viewer shows and says is the data: pixel values as FITS defines them, sky positions as the
WCS defines them, marks and figures where they belong.

## Status, 2026-11-20

- **Done, do not run again** (`reports/F-2026-11-20-2110.txt`): F1–F6, all PASS: the probe at M31 within
  0.04″ of the resolver; North Up the WCS's north angle; Fit shows the whole image unrotated, as the
  manual's zoom row has it. FIX-15 (the cut steppers named) passed before.
- **Session 2:** F7–F12, F-B1–F-B3. **Session 3:** F-B4–F-B12.
- **Open from session 1:** four FITS tabs (two NICMOS M31 `_cal`, the HLA RA-0 cutout, `ocmv53020_sx1`):
  use them, and close them in F12.

## Before you start

Find on CADC, small first — the standing rule says nothing over about 100 MB through the client — and list
them in the report:
- SIP distortion: a WFC3/IR `_flt` (about 16 MB) carries `A_ORDER`; check with `get_fits_header`. Not an
  ACS `_flc` (168 MB).
- A 16-bit image with `BZERO 32768`, and one with `BSCALE` not 1: look in the headers of small raw files
  (`BITPIX 16`); if none under 100 MB is found in a few tries, SKIPPED, saying which were looked at.
- An `.fz` file: `1096224f.fits.fz` (12.6 MB) was found.
- An HST `_x1d` (F10): Research `A7E98701`, `ofsb27010_x1d.fits`, on this Mac.
- No WCS: a DAO file (2000 × 2).
- F-B4's MegaPrime file is 340–400 MB: past the standing rule, so it is the person's call; without their
  yes, SKIPPED.

## Cases

| # | Steps | PASS if |
|---|---|---|
| F1 | Open an image each way: from Research (`open_fits_file`), `open_vospace_file`, `open_local_file`, `list_recent_fits` then `open_fits_file`. | Each opens in a tab; `list_open_tabs` lists them. |
| F2 | `get_fits_header`; `get_fits_wcs`; `select_hdu` another HDU of a multi-extension file. | The header; the WCS; the other HDU shows. |
| F3 | `set_fits_view` stretch, colour map, cuts, zoom, fit, north up; `fits_auto_cut`; `get_fits_image` (`maxPixels` 768). | Each shows; `get_fits_view` and the picture agree. |
| F4 | `resolve_target` a star in the field; `fits_goto_coordinate` there; `probe_fits_pixel`. | The view centres on the star; the probe's RA/Dec matches the resolver within the image's astrometry. |
| F5 | `save_fits_bookmark` `qa74-bm`; `list_fits_bookmarks`; `delete_fits_bookmark`. | Saved, listed, gone. |
| F6 | Two images: `start_blink`, `set_blink`, `stop_blink`, `blink_fits_tabs`, `switch_fits_tab`, `set_tab_sync` crosshair and zoom. | Each works as the manual says. |
| F7 | `search_at_crosshair`. | Search at that position. |
| F8 | `annotate_fits` a circle `qa74 mark`; `update_annotation`; `select_annotation`; `list_fits_annotations`; `export_annotations` DS9; `remove_annotation`. | Each shows; the DS9 region's position is the mark's. |
| F9 | `export_fits_figure` whole, then around a mark, PNG and PDF (ask). | Figures whose plate names the observation, with the marks drawn. |
| F10 | The `_x1d`: `get_fits_spectrum`. | The plot; the target as title; columns and error band. |
| F11 | A 3-axis file by `open_local_file` with no viewer; `get_current_view` `pendingViewerChoice`; `choose_viewer` 2D. | The choice offered, then the FITS Viewer. |
| F12 | `close_tab` by index; `close_active_tab`. | Those tabs close. |
| F-B1 | The image with no WCS: `fits_goto_coordinate`, `search_at_crosshair`, `get_fits_wcs`. | Each says there is no WCS; nothing crashes. |
| F-B2 | The SIP image: probe its four corners; compare with `get_observation_caom2`'s footprint. | The corners fall inside the footprint. |
| F-B3 | Images with NaNs, all zeros, negative values, `BZERO 32768`, `BSCALE` not 1: probe each. | Each displays; the probe gives BSCALE × raw + BZERO. |
| F-B4 | **(person's yes)** The MegaPrime file: open; `select_hdu` each. | Opens within a minute, with progress; memory steady (the person watches). |
| F-B5 | `.fz` and gzip files; a text file named `.fits`; a truncated FITS. | The first two open; the others are refused, saying why. |
| F-B6 | `select_hdu` −1, the count, a table HDU. | Out of range refused; a table says it is a table. |
| F-B7 | Probe and go to a point outside the image. | Said, not a crash. |
| F-B9 | Twenty tabs; close one while blinking; switch while a figure exports. | No crash; the blink stops or skips the closed tab. |
| F-B10 | A mark with 1,000 characters of text; a mark on RA 0; `export_annotations` DS9. | Kept whole; the DS9 text is valid. |
| F-B11 | Two files of one name from two storage folders, each by `open_vospace_file`; a mark on one. | Two tabs, each its own file; the mark is not on the other. |
| F-B8 | **(person)** Drag the stretch and cut sliders fast for ten seconds. | The image follows; the window never freezes. |
| F-B12 | **(person)** Delete an open file in the Finder, then change the stretch and export a figure. | Works from what was read, or says the file is gone. |

## Clean-up

Remove your marks and bookmarks; close your tabs; list exported figures in the report.

## Watch

A probe value that is the raw one when `BSCALE`/`BZERO` are set; a position off by one pixel (0- or
1-based); a mark that moves when the stretch or zoom changes. Old bugs: the sliders once froze the window
(F-B8); two downloads of one name once shared a file (F-B11).
