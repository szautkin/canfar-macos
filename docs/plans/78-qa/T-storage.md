# QA 78 · T — Storage

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/T-<date>-<HHMM>.txt`.
**Time:** one session, 10 minutes. **The person:** nothing. **Manual:** [09-storage](../../manual/en/09-storage.md).

## Status, 2026-11-21

**Done** (`reports/T-2026-11-21-1443.txt`): T1–T5 PASS. The list is the folder the breadcrumb names; a
folder not there and a file are refused, each in its words; a `.fits.gz` has the FITS star.
- By design: while a listing loads, its progress indicator shows and the breadcrumb is already the folder
  asked for; the list follows when it answers.

## What it checks

- **77-T-1** (`c7904446`): `show_storage_folder` `verbinal-qa-74` answered `shown: true`, and the
  breadcrumb said Home › verbinal-qa-74, but the list stayed on the home folder (203 items): the screen
  cancelled its own listing. The folder is now listed; a listing stopped or failed leaves the breadcrumb
  where the list is.
- **A folder not there** (`98884323`), found while writing this plan: `show_storage_folder` would have
  answered `shown: true` for it too. A folder not there, or a file, is now refused, saying which.
- **A `.fits.gz`'s icon** (`25a1e184`): Storage drew an archive's box for it, while its menu offered the
  FITS Viewer. Its icon now goes by what it holds.

## Before you start

`~/Downloads/1941103i.fits` (7,470,661 bytes): CADC's ESPaDOnS product, gzip under its `.fits` name.

## Cases

| # | Steps | PASS if |
|---|---|---|
| T1 | `upload_file_to_vospace` `localPath` the file above, `remotePath` `verbinal-qa-74/qa78-1941103i.fits.gz`; `list_vospace_path` `verbinal-qa-74` until its size is 7,470,661. | Uploaded whole: 7,470,661 bytes. |
| T2 | `show_storage_folder` `verbinal-qa-74`; `list_ui_targets`; `capture_view` `maxPixels` 768. | The breadcrumb says verbinal-qa-74, and the list is that folder: a few entries, `qa74-v1.csv` and `qa78-1941103i.fits.gz` among them, not the home folder's 200. `qa78-1941103i.fits.gz` has a FITS file's star icon, as `.fits` files have, not an archive's box. |
| T3 | `show_storage_folder` `""` (the home); `list_ui_targets`. Then `verbinal-qa-74` again; `list_ui_targets`. | Each time the list is the folder the breadcrumb names. |
| T4 | `show_storage_folder` `verbinal-qa-74/qa78-no-such-folder`; then `show_storage_folder` `verbinal-qa-74/qa78-1941103i.fits.gz`; `list_ui_targets` after each. | The first refused: "'verbinal-qa-74/qa78-no-such-folder' is not in your storage: list_vospace_path lists what is there". The second: "'verbinal-qa-74/qa78-1941103i.fits.gz' is a file, not a folder: show its folder, or open the file with open_vospace_file". Each time the screen stays on `verbinal-qa-74`, its list and breadcrumb together. |
| T5 | `download_vospace_file` `verbinal-qa-74/qa78-1941103i.fits.gz`; `list_local_folder`. | In `~/Downloads`, named `qa78-1941103i.fits.gz` (or as the answer names it), 7,470,661 bytes. Write its name in the report: F opens it. |

## Clean-up

`delete_vospace_node` `verbinal-qa-74/qa78-1941103i.fits.gz` (yours: allowed). The copy in Downloads stays
for F.
