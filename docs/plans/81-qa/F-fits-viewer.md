# QA 81 · F — FITS Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [04-fits-viewer](../../manual/en/04-fits-viewer.md).
**Reports:** `reports/F-<date>-<HHMM>.txt`. **Time:** one session of 5 minutes. **Allocation:** none.
**The person:** their cases are in [the person's cases](./persons-cases.md).

## Status, 2026-11-24

- QA 80's F ran on `468de60f`: F-B5c, F-T1c PASS; 80-F-1 found there (see T). Z found 80-Z-9: with no tab,
  the FITS Viewer said only "Open a FITS file to view astronomical images." and offered no recent file,
  while the parity matrix says its empty screen does (`be49b0c5`).
- **Session 1:** F-Z9c.
- **Run 2026-11-24** (`reports/F-2026-11-24-1740.txt`, `4a6a2ebe`): F-Z9c PASS.

## Cases

| # | Steps | PASS if |
|---|---|---|
| F-Z9c | **80-Z-9.** `list_open_tabs`: if a FITS tab is open that you did not open, ask the person before closing it; close the FITS tabs (`close_tab` `kind` fits). `list_recent_fits`. Say you will show the FITS Viewer, then `navigate_to` `fitsViewer`; `list_ui_targets`. | The screen with no tab reads "No FITS file open", "Open a FITS file or drag one here.", the button "Open FITS File…", and "RECENTLY OPENED" with one button per recent file, named by its file name — the names `list_recent_fits` gives, in its order. "Open a FITS file to view astronomical images." is gone. |
