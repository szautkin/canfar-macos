# QA 78 · F — FITS Viewer and the file browser

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/F-<date>-<HHMM>.txt`.
**Time:** one session, 15 minutes. **The person:** F5. **Manual:** [04-fits-viewer](../../manual/en/04-fits-viewer.md),
[01-getting-started](../../manual/en/01-getting-started.md) (the file browser).

## Status, 2026-11-21

**Done** (`reports/F-2026-11-21-1444.txt`): F1–F4 PASS. Search Here's line is in Pending ▸ History; a
`.fits.gz` on this Mac is listed as FITS, opens in the FITS Viewer, and shows in the file browser with its
filter on. **Left:** F5, the person's.

## What it checks

- **Search Here's line** (`eb53bc06`): Search Here fills Search's form and does not search (QA 77 F3 saw
  that). Its line, "Search's target set to the crosshair (…)", goes to the agent-activity banner and to
  Pending ▸ History, not to `list_activity`'s tasks, where QA 77 looked.
- **A `.fits.gz` on this Mac** (`f974c4e5`): `open_local_file` of one said "is not a FITS file", and the
  local listing did not call it FITS. Both now take it, read uncompressed.
- **The file browser's filter** (`25a1e184`): it is on as the panel opens, and it went by the last
  extension, `gz`, so it hid every `.fits.gz`. It now shows them, with a FITS file's icon.

## Before you start

In `~/Downloads`: `1096224f.fits.fz`, `1941103i.fits`, and the `.fits.gz` T5 downloaded
(`qa78-1941103i.fits.gz`, as T's report names it).

## Cases

| # | Steps | PASS if |
|---|---|---|
| F1 | `open_local_file` `~/Downloads/1096224f.fits.fz`; `fits_goto_coordinate` its centre (`get_fits_wcs` gives it); `search_at_crosshair`. Then say so, and `open_ui` `Pending Changes`; `list_ui_targets` `kind` all; `close_ui`. | With nothing pending, the sheet opens on History. Its newest line: "Search's target set to the crosshair (RA°, ±Dec°)", the crosshair's position to four places. |
| F2 | `list_local_folder` `~/Downloads`, `supportedOnly` true. | `qa78-1941103i.fits.gz` is listed, `isFITS` true, 7,470,661 bytes, beside `1941103i.fits`. |
| F3 | `open_local_file` `~/Downloads/qa78-1941103i.fits.gz`, no viewer; `get_fits_view`. | It opens in the FITS Viewer, named `qa78-1941103i.fits.gz`, as `1941103i.fits` opened in QA 77 F4: HDU 0, an image 213758 × 12. Never "is not a FITS file". |
| F4 | Say so, then `open_ui` `File browser`; at Downloads, `list_ui_targets`; `capture_view` `maxPixels` 768; `close_ui` `File browser`. | Its filter as it opens (only the files Verbinal opens) lists `qa78-1941103i.fits.gz`, with the star icon the `.fits` files have. If the panel is not at Downloads, say where it is: going there is the person's (F5). |
| F5 | **(person)** In the file browser (⌘B, or the toolbar's sidebar button), click the small round button at the panel's top right, beside "Downloads": **Show only supported files**, blue while on. Turn it off, then on: `qa78-1941103i.fits.gz` stays listed both ways. Then in Terminal `gzip -k ~/Downloads/1525350i.fits`; FITS Viewer ▸ Open FITS File…, choose `1525350i.fits.gz`; then drag it from Finder onto Verbinal's Dock icon. | The panel lets you choose it, and its message lists `.fits.gz`. Both open it as `1525350i.fits` opens. Delete `1525350i.fits.gz` and `qa78-1941103i.fits.gz` after. |

## Clean-up

Close the FITS tabs you opened (`close_tab` `kind` fits). The `.fits.gz` in Downloads stays for F5; name it
in the report.
