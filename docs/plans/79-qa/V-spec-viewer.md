# QA 79 · V — Spec Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [17-spec-viewer](../../manual/en/17-spec-viewer.md).
**Reports:** `reports/V-<date>-<HHMM>.txt`. **Time:** two sessions of 30 minutes. **Allocation:** none.
**The person:** V7's Export sheet, V9.

## Status, 2026-11-21

- **Done before:** V1–V5 (QA 76), CADC's gzip `1941103i.fits` (QA 77 V).
- **Done** (`reports/V-2026-11-21-1606.txt`, `reports/V-2026-11-21-1819.txt`): V6, V7 (data), V8, V-B1, V-B2,
  V-B4–V-B10 PASS. V-B3 SKIPPED: no spectrum of a million points; CADC's SPIRou `2572988s.fits` (307,001 points)
  is not read at all (below).
  - **79-V-1** (V-B1): "The SED: 1 bands". **Fixed in `5872b64a`:** "1 band", in English and French.
  - Not read: SPIRou's APERO `s` products, tables `UniformWavelength` and `UniformVelocity` with `Wave` (nm)
    and `FluxAB`, `FluxA`… columns. A reader to add, the person's decision; until then V-B3 stays SKIPPED.
- **Session 3, 5 minutes:** V-B1b. **(person):** V7's sheet, V9.
- Left open by QA 76: `qa74-v1.csv` in `verbinal-qa-74/` (vacuum and nm, said by an assistant). Use it, and
  leave it.

## What we want to know

That every unit change comes back the same; that what is exported is what is shown; that what Spec Viewer
cannot read is said, never a crash.

## Before you start

Spectra on this Mac from QA 76 and 77: `ofsb27010_x1d.fits` (HST STIS), `1525350i.fits` and `1941103i.fits`
(ESPaDOnS), the JCMT 16293 record 10270473. Small text files you make with `upload_text_to_vospace` in
`verbinal-qa-74/` (a BOM is `﻿`, CRLF is `\r\n` in the JSON string), opened with `open_vospace_file`
`viewer: "spec"`.

## Cases

| # | Steps | PASS if |
|---|---|---|
| V6 | `annotate_spectrum` `qa79 line`; `list_spectrum_annotations`; `select_annotation` `viewer: "spec"`; `remove_annotation`. | Shown, listed, picked out, gone. |
| V7 | `export_spectrum` data CSV and ECSV, then the figure (ask); open the CSV and ECSV again in Spec Viewer. **(person)** The Export sheet, zoomed in, with a band, close labelled marks and a line list on. | The same values from both files. The sheet starts on View on screen; its preview is the zoom, flux too, the band in the legend, every label written. |
| V8 | `get_spec_image` (`maxPixels` 768); `close_spectrum`. | The picture; the source gone. |
| V-B1 | A photometry CSV (drawn log–log) with a zero, a negative and a missing flux, and one band only. | No crash; the plot leaves out what a log axis cannot draw, and says so. |
| V-B2 | CSVs with wavelength descending, with duplicates, with one point, with all-NaN flux. | Opens or refuses, said; no crash. |
| V-B3 | A spectrum of a million points, if CADC has one (else SKIPPED, saying where you looked). | Opens binned; `get_spectrum` `maxPoints` honoured. |
| V-B4 | Å → Hz → Å, with `get_spectrum` at each step. | The values come back as they were. |
| V-B5 | A file that names no rest: `velocityAxes`; `velocityFrom` a line mark; `velocityFrom` on a source with no line mark. | None offered; km/s from that mark; refused, naming `annotate_spectrum`. |
| V-B6 | Two sources with one title, then a key by that title; a key by an index past the last. | The shared title refused, naming both and "Spec Viewer"; the index refused. |
| V-B7 | CSV with a BOM, with CRLF, with semicolons; units like `ERG/S/CM2/A`. | Each opens, or says what it could not read. |
| V-B8 | A photometry table; a FITS image by `open_spectrum`. | Photometry; an image source, said. |
| V-B9 | `export_spectrum` twice with one name. | Never over the first. |
| V-B10 | A fact that conflicts with the file (vacuum on a file that says air). | Said as overridden, by the assistant; the file's own value still shown as read. |
| V-B1b | V-B1's photometry table again, with one band drawn: `upload_text_to_vospace` `verbinal-qa-74/qa79-vb1b.csv` as V-B1 made it (100 nm 1.2 Jy band g; 200 nm 0; 400 nm −0.5); `open_vospace_file` viewer `spec`; `list_ui_targets`; then delete it. | The SED's name on screen: "The SED: 1 band". |
| V9 | **(person)** With 16293-2422 open in Remote Analysis: Spec Viewer's Add to Project, then Remove from Project in Remote Analysis. | In the project, then out; the file stays. |

## Clean-up

Remove your marks; close your sources; delete your `qa79-` files in `verbinal-qa-74/`; list exports in the
report.

## Watch

A unit change that moves the marks or the band off their features; an export whose values or units differ
from `get_spectrum`. Old bugs: a log scale with nothing to bound it crashed the plot (V-B1); a key two
sources share once named the wrong screen (V-B6).
