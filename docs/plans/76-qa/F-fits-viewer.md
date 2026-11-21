# QA 76 · F — FITS Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [04-fits-viewer](../../manual/en/04-fits-viewer.md).
**Reports:** `reports/F-<date>-<HHMM>.txt`. **Time:** one more session of 20 min. **Allocation:** none.
**The person:** F-B8, F-B12, F-B4's yes for its size and its memory in Activity Monitor.

## What we want to know

That what the viewer shows and says is the data: pixel values as FITS defines them, sky positions as the
WCS defines them, marks and figures where they belong.

## Status, 2026-11-20

- **Done, do not run again** (`reports/F-2026-11-20-2110.txt`, `reports/F-2026-11-20-2117.txt`): F1–F12,
  F-B2 (SIP corners within 0.06″ of CADC's footprint), F-B3 (BZERO 32768 read as physical values; NaNs,
  an all-zero image and BSCALE ≠ 1 not found, SKIPPED). FIX-15 passed before.
  - **76-F-1** (F7): Search Here fills Search's form and does not search, as the button, the mark menu
    and the tool all do; the manual said it searches. The manual is corrected.
  - F-B1: the DAO file has RA and DEC cards, so its WCS is approximate, as the manual says; it is not a
    file with no WCS.
- **Fixed in `7afc2520`:** a 1 × 1 × N file (a JCMT 16293 pointing) opened in the FITS
  Viewer said only "The image could not be drawn"; it now says it holds one spectrum, for Spec Viewer.
- **Done, do not run again** (`reports/F-2026-11-20-2146.txt`): F11b (the fix above), F-B7, F-B9, F-B10,
  F-B11 PASS; F-B5's `.fz` opened.
  - **76-F-2** (F-B6): `select_hdu` of an `_x1d`'s table said "HDU 1 is not an image HDU", never that it
    is a table.
  - F11b's shape read "1×1×7,742": a number, grouped.
  - F-B1b SKIPPED: no calibration frame without RA and DEC was found, and a TAP query timed out. It is
    covered by a test instead, below; do not look again.
- **Fixed in `eb53bc06`:** `select_hdu` says what an HDU holds ("HDU 1 is a
  binary table (SCI), not an image: get_fits_spectrum reads its columns"); a shape is written 1×1×7742;
  `search_at_crosshair` on an image with no WCS says "This image has no WCS, so no point of it has a sky
  position to search at", and the activity line says Search's target was set, not "Searching".
- **gzip FITS opens since `f974c4e5`**, by the person's word: a `.fits.gz`, or a gzip under a `.fits` name,
  as CADC keeps ESPaDOnS `1941103i.fits` (QA 76 V2; V2b checks that one). `open_local_file` had said a
  `.fits.gz` "is not a FITS file".
- **Session 4, about 25 minutes:** F-B6's table again, F11b's shape, F-B5's text file and short header,
  F-B5c's `.fits.gz`. Then F is done but for the person's cases.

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
| F11b | `open_local_file` one of the JCMT 16293 files (1 × 1 × N), no viewer. **Session 4:** again, the 7742 one. | Refused: `<file> holds one spectrum (1×1×N), not an image: open it in Spec Viewer`, N written with no comma: 1×1×7742. |
| F-B1b | A file with no RA or DEC at all: a calibration frame (a bias or flat) under 100 MB; at most three tries. `fits_goto_coordinate`, `search_at_crosshair`, `get_fits_wcs`. | Each says there is no WCS; nothing crashes. None found: SKIPPED, saying which were tried. |
| F-B4 | **(person's yes)** The MegaPrime file: open; `select_hdu` each. | Opens within a minute, with progress; memory steady (the person watches). |
| F-B5 | `.fz` file; a text file named `.fits`; a truncated FITS. | The `.fz` opens; the others are refused, saying why. |
| F-B5b | **Session 4.** With `upload_text_to_vospace`, two files in `verbinal-qa-74/fb5/`, each under 2,000 characters: `text.fits` holding one sentence, and `short.fits` holding 10 FITS cards of 80 characters each (`SIMPLE`, `BITPIX`, `NAXIS 2`, `NAXIS1 100`, `NAXIS2 100`, …) with no `END`, on one line. `open_vospace_file` each, viewer `fits`. Copy each answer whole. | Each refused, saying why: not FITS, or the header cut short. A message that says only "no image" is a finding. |
| F-B5c | **Session 4.** A CADC file named `.fits.gz`, under 100 MB: look in `get_data_links` of at most five records (JCMT and DAO keep some), and say where you looked. `download_observation` with its `file`; then `open_local_file` it, no viewer. None found: SKIPPED. | It opens under its own name, in the viewer it is for; `get_fits_view` gives its HDUs. A refusal that names gzip is a finding. |
| F-B6 | `select_hdu` −1, the count, a table HDU. **Session 4:** the table again, on `ofsb27010_x1d.fits`. | Out of range refused; a table says it is a table: "HDU 1 is a binary table (SCI), not an image: get_fits_spectrum reads its columns". |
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
