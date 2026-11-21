# QA 77 · T — Storage

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/T-<date>-<HHMM>.txt`.
**Time:** one session, 10 minutes. **The person:** nothing. **Manual:** [09-storage](../../manual/en/09-storage.md).

## Status, 2026-11-21

- **Session 1** (`reports/T-2026-11-21-1307.txt`): T1, T3, T4, T5 PASS: a `.fits.gz` opens from storage in
  each viewer.
  - **77-T-1** (T2): `show_storage_folder` `verbinal-qa-74` answered `shown: true`, and the breadcrumb said
    Home › verbinal-qa-74, but the list stayed on the home folder (203 items). The bridge that applies it
    cleared its request first, which cancelled the folder's listing. **Fixed in `c7904446`:** the folder is
    listed; and a listing that is stopped or fails leaves the breadcrumb where the list is.
- **Moved to [QA 78 T](../78-qa/T-storage.md):** T2b.

## What it checks (`f974c4e5` and `25a1e184`, by the person's word)

A file named `.fits.gz` in storage is FITS: Storage shows it so (its icon, and its right-click menu's Open
In, which is the person's), and `open_vospace_file` opens it in the FITS Viewer and in Spec Viewer, read
uncompressed. Before, its name's last extension, `gz`, was taken as what it held: "no FITS file", with
an archive's icon. The file is CADC's `1941103i.fits`, gzip under its `.fits` name, uploaded
under a `.fits.gz` name: the same bytes.

## Before you start

`~/Downloads/1941103i.fits` (7,470,661 bytes), from QA 76 V.

## Cases

| # | Steps | PASS if |
|---|---|---|
| T1 | `upload_file_to_vospace` `localPath` the file above, `remotePath` `verbinal-qa-74/qa77-1941103i.fits.gz`; `list_vospace_path` `verbinal-qa-74` until its size is 7,470,661. | Uploaded whole: 7,470,661 bytes. |
| T2 | `navigate_to` storage, in `verbinal-qa-74`; `list_ui_targets`; `capture_view` `maxPixels` 768. | `qa77-1941103i.fits.gz` is listed, with a FITS file's star icon, as the `.fits` files there have, not an archive's box. |
| T3 | `open_vospace_file` `verbinal-qa-74/qa77-1941103i.fits.gz` `viewer` `spec`; `get_spec_view`. | It opens in Spec Viewer as `1941103i.fits` does: four choices, 213,758 points in 37 orders. |
| T4 | `open_vospace_file` the same, `viewer` `fits`; `get_fits_view`. | It opens in the FITS Viewer, named `qa77-1941103i.fits.gz`. |
| T5 | `open_vospace_file` the same, no viewer. | It opens in the viewer it is for, or asks which, as an uncompressed `.fits` of the same content would. Never "no FITS file". |

| T2b | **Session 2.** T1 again (the upload); `show_storage_folder` `verbinal-qa-74`; `list_ui_targets`; `capture_view` `maxPixels` 768. Then `show_storage_folder` the home folder, and `verbinal-qa-74` again. | Each time the list is the folder the breadcrumb names: in `verbinal-qa-74` its few entries, `qa74-v1.csv` and `qa77-1941103i.fits.gz` among them, not the home folder's 200. `qa77-1941103i.fits.gz` has a FITS file's star icon, not an archive's box. |

## Clean-up

`close_spectrum` it and close its FITS tab. `delete_vospace_node` `verbinal-qa-74/qa77-1941103i.fits.gz`
(yours: allowed). The copy downloaded to this Mac stays; name it in the report.
