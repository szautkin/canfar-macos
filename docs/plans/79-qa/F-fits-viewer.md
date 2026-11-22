# QA 79 · F — FITS Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [04-fits-viewer](../../manual/en/04-fits-viewer.md).
**Reports:** `reports/F-<date>-<HHMM>.txt`. **Time:** 10 minutes, and the person's cases. **Allocation:** none.
**The person:** F-B4's yes, F-B8, F-B12, F-B13.

## Status, 2026-11-21

- **Done before:** F1–F12, F11b, F-B1, F-B2, F-B3 (BZERO), F-B5's `.fz`, F-B6, F-B7, F-B9, F-B10, F-B11, and
  every fix since (QA 77 F, QA 78 F). F-B1b SKIPPED for good: a test covers it.
- **Fixed in `9810bda5`, found while writing this plan:** a text file named `.fits`, and a FITS file cut short,
  said only "No image HDU found". F-B5b checks the words now.
- **Done** (`reports/F-2026-11-21-1558.txt`): F-B5b PASS, the new words said. Its answer carried them inside
  the Swift values themselves, `backendError("AstronomyOpenError(message: …)")`, which QA 76's rules call a
  bug: **fixed in `5872b64a`**, every error a tool or Pending gives is in its own words.
- **Session 2, 5 minutes:** F-B5c. **(person):** F-B4 with their yes, F-B8, F-B12, F-B13 (QA 78's F5).

## Cases

| # | Steps | PASS if |
|---|---|---|
| F-B5b | With `upload_text_to_vospace`, two files in `verbinal-qa-74/fb5/`, each under 2,000 characters: `text.fits` holding one sentence, and `short.fits` holding 10 FITS cards of 80 characters each (`SIMPLE`, `BITPIX`, `NAXIS 2`, `NAXIS1 100`, `NAXIS2 100`, …) with no `END`, on one line. `open_vospace_file` each, viewer `fits`. Copy each answer whole. | Each said, in the answer or as the FITS Viewer's problem (`get_fits_view`), with no Try Again: "text.fits is not a FITS file: it does not begin with SIMPLE, as every FITS file does"; "short.fits is cut short: it ends before its first FITS header does". "No image HDU found" is the old message (`9810bda5`): a finding. |
| F-B5c | F-B5b's `text.fits` again: `upload_text_to_vospace` `verbinal-qa-74/fb5/text.fits` with one sentence; `open_vospace_file` it, viewer `fits`; then delete the folder. | The answer ends "text.fits is not a FITS file: it does not begin with SIMPLE, as every FITS file does", with no `AstronomyOpenError(` and no `backendError("` inside it. The same words in Pending, if it waits there. |
| F-B4 | **(person's yes)** The MegaPrime file: open; `select_hdu` each. | Opens within a minute, with progress; memory steady (the person watches). |
| F-B8 | **(person)** Drag the stretch and cut sliders fast for ten seconds. | The image follows; the window never freezes. |
| F-B12 | **(person)** Delete an open file in the Finder, then change the stretch and export a figure. | Works from what was read, or says the file is gone. |
| F-B13 | **(person)** In the file browser (⌘B, or the toolbar's sidebar button), click the small round button at the panel's top right, beside "Downloads": **Show only supported files**, blue while on. Turn it off, then on: `qa78-1941103i.fits.gz` stays listed both ways. Then in Terminal `gzip -k ~/Downloads/1525350i.fits`; FITS Viewer ▸ Open FITS File…, choose `1525350i.fits.gz`; then drag it from Finder onto Verbinal's Dock icon. | The panel lets you choose it, and its message lists `.fits.gz`. Both open it as `1525350i.fits` opens. Delete `1525350i.fits.gz` and `qa78-1941103i.fits.gz` after (QA 78 left the second for this). |

## Clean-up

`delete_vospace_node` `verbinal-qa-74/fb5/` and its two files (yours). Close your tabs.
