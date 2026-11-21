# QA 76 · V — Spec Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [17-spec-viewer](../../manual/en/17-spec-viewer.md).
**Reports:** `reports/V-<date>-<HHMM>.txt`. **Time:** two more sessions of 45 min. **Allocation:** none.
**The person:** V7's Export sheet, V9.

## What we want to know

That every reader gives the right units, medium and frame; that every unit change comes back the same; that
what is exported is what is shown.

## Status, 2026-11-21

- Its figure fixes passed before: the figure is the zoomed view, with the band and every label, and close
  words are moved apart with leaders (FIX-12a, b, d).
- **Done, do not run again** (`reports/V-2026-11-21-0859.txt`, `reports/V-2026-11-21-1018.txt`): V1–V5
  PASS.
  - V2: each reader's units, medium and frame (STIS x1d, ESPaDOnS, SPIRou, JCMT 16293, SDSS by DataLink).
  - V3: a unit said keeps the numbers and changes their unit.
  - V4: Å, nm, µm and Hz are c/f of the GHz, and both velocity axes are the rest plus the LSRK offset.
  - V5: CO 2–1 at its rest × 1.05.
  - By design, not bugs:
    - a spectrum in K is shown only in K (plan 61: kept as written);
    - a `range` past the data keeps its width and ends on the data, as the strip's frame does; the
      answer gives the range shown;
    - `get_spectrum` is never smoothed;
    - air wavelengths get no velocity axis.
  - **76-V-1** (V2): `1941103i.fits` (ESPaDOnS, 2016), downloaded by its publisher ID, came from CADC
    gzip-compressed under that name. `open_spectrum` said it held "no spectrum, image or photometry Spec
    Viewer can read".
- **Fixed in `f974c4e5`, by the person's word:** gzip files open, whatever their name: `.fits.gz`, `.csv.gz`, or
  CADC's `1941103i.fits`. Every viewer reads a gzip uncompressed, from a copy made once among the app's
  temporary files; the file itself never changes. `find_spectrum_files` reads a gzip's headers from its
  start. A damaged one says "… is gzip-compressed, but its data is damaged or cut short: download it
  again". (`6d8d2202` had only said a gzip was one.)
- **Session 3:** V2b, then V6–V8 and V-B1–V-B4. **Session 4:** V-B5–V-B10. The person's V7 sheet and V9
  whenever they are there.
- Left open by session 2: `qa74-v1.csv` (vacuum and nm, said by the assistant) and the July 2007 JCMT
  spectrum, with the radio list at z 0.05, Hanning and a band. Close them in clean-up.

## Before you start

Spectra from CADC, one of each reader: HST STIS `_x1d` (one is in storage,
`Verbinal-Results/research/ofsb27010_x1d.fits`), ESPaDOnS (several spectra in one file), SPIRou, a JCMT
16293 file (each is one 1 × 1 × N spectrum), an SDSS spectrum by its DataLink link. Small text files you
make with `upload_text_to_vospace` in `verbinal-qa-74/` (a BOM is `﻿`, CRLF is `\r\n` in the JSON
string), opened with `open_vospace_file` `viewer: "spec"`.

## Cases

| # | Steps | PASS if |
|---|---|---|
| V1 | Open a spectrum each way: `open_spectrum` `path`; `downloaded_observation_id` (and `file`); `fromViewer: "fits"`; `find_spectrum_files`; `open_vospace_file` `viewer: "spec"`. | Each opens as a source; `get_spec_view` lists it with `file` and `identity`. |
| V2 | One of each reader (above). | Each with the right units, medium and frame (`get_spec_view`); ESPaDOnS offers its choices. |
| V3 | A file that does not say its medium or units: `set_spectrum_facts`. | The fact said, by the assistant; the plot moves as the manual says. |
| V4 | `set_spec_view` `spectralUnit` Å, nm, µm, Hz, GHz, then a velocity axis from `velocityAxes` (radio and optical, LSRK); `fluxUnit`; `range`; `fluxRange` and `autoFlux`; `band`; `smooth`; `showUncertainty`. | Each shows; `get_spectrum`'s values agree with the unit. |
| V5 | `list_line_lists`; a line list on; a redshift. | Lines where the list says, moved by (1 + z). |
| V2b | **Session 3.** `open_spectrum` `path` `~/Downloads/1941103i.fits` (session 1 downloaded it); `get_spec_view`. Then `open_local_file` the same path, and `open_local_file` `~/Downloads/1525350i.fits` beside it. Then `find_spectrum_files` on `ivo://cadc.nrc.ca/CFHT?1941103/1941103i`. | Spec Viewer opens it: four choices (Normalized, UnNormalized, both with no autowave correction), 213,758 points in 37 orders, 369.3–1048 nm, air and nm taken, heliocentric −9.577 km/s already corrected. The FITS Viewer opens it as it opens `1525350i.fits`. `find_spectrum_files` lists `1941103i.fits` as a spectrum. |
| V6 | `annotate_spectrum` `qa74 line`; `list_spectrum_annotations`; `select_annotation` `viewer: "spec"`; `remove_annotation`. | Shown, listed, picked out, gone. |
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
| V9 | **(person)** With 16293-2422 open in Remote Analysis: Spec Viewer's Add to Project, then Remove from Project in Remote Analysis. | In the project, then out; the file stays. |

## Clean-up

Remove your marks; close your sources; delete your files in `verbinal-qa-74/`; list exports in the report.

## Watch

A unit change that moves the marks or the band off their features; an export whose values or units differ
from `get_spectrum`. Old bugs: a log scale with nothing to bound it crashed the plot (V-B1); a key two
sources share once named the wrong screen (V-B6).
