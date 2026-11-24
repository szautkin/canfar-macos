# QA 80 · F — FITS Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [04-fits-viewer](../../manual/en/04-fits-viewer.md).
**Reports:** `reports/F-<date>-<HHMM>.txt`. **Time:** one session of 10 minutes. **Allocation:** none.
**The person:** F-B4's yes, F-B8, F-B12, F-B13.

## Status, 2026-11-21

- QA 79's F is done but for F-B5c, which no session ran, and the person's.
- **Session 1:** F-B5c, F-T1c. **(person):** F-B4, F-B8, F-B12, F-B13.
- **Run 2026-11-21** (`reports/F-2026-11-21-2044.txt`, `468de60f`): F-B5c, F-T1c PASS. 80-F-1 (an upload
  into a folder not there waited as "Remove or replace", then HTTP 404): refused when proposed,
  `2d534cc4`. The person's F-B4, F-B8, F-B12, F-B13 move to QA 81.

## What we want to know

That a text file under a `.fits` name is said in plain words; that an image opened from storage is known by
its storage identity, as Spec Viewer knows a spectrum.

## Cases

| # | Steps | PASS if |
|---|---|---|
| F-B5c | `upload_text_to_vospace` `verbinal-qa-74/qa80-fb5/text.fits` with one sentence; `open_vospace_file` it, viewer `fits`; then delete the folder. | The answer ends "text.fits is not a FITS file: it does not begin with SIMPLE, as every FITS file does", with no `AstronomyOpenError(` and no `backendError("` inside it. The same words in Pending, if it waits there. |
| F-T1c | **79-T-1.** `open_vospace_file` a FITS image from your storage (one in `verbinal-qa-74/` or `Verbinal-Results/`; `list_vospace_path` to find one), viewer `fits`. `get_fits_view`; `list_open_tabs`. Then `open_fits_file` a downloaded observation, and `get_fits_view` again. | From storage: `identity` is `vos:<its path from your home>`, in both answers, beside the temporary `filePath`. The downloaded one has `identity` `caom:…`, or none when it is not a Research record's; never a temporary path as `identity`. |
| F-B4 | **(person's yes)** The MegaPrime file: open; `select_hdu` each. | Opens within a minute, with progress; memory steady (the person watches). |
| F-B8 | **(person)** Drag the stretch and cut sliders fast for ten seconds. | The image follows; the window never freezes. |
| F-B12 | **(person)** Delete an open file in the Finder, then change the stretch and export a figure. | Works from what was read, or says the file is gone. |
| F-B13 | **(person)** In the file browser (⌘B, or the toolbar's sidebar button), click the small round button at the panel's top right, beside "Downloads": **Show only supported files**, blue while on. Turn it off, then on: `qa78-1941103i.fits.gz` stays listed both ways. Then in Terminal `gzip -k ~/Downloads/1525350i.fits`; FITS Viewer ▸ Open FITS File…, choose `1525350i.fits.gz`; then drag it from Finder onto Verbinal's Dock icon. | The panel lets you choose it, and its message lists `.fits.gz`. Both open it as `1525350i.fits` opens. Delete `1525350i.fits.gz` and `qa78-1941103i.fits.gz` after (QA 78 left the second for this). |

## Clean-up

`delete_vospace_node` `verbinal-qa-74/qa80-fb5/` (yours). Close your tabs.
