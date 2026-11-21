# QA 77 · V — Spec Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/V-<date>-<HHMM>.txt`.
**Time:** one session, 15 minutes. **The person:** nothing. **Manual:** [17-spec-viewer](../../manual/en/17-spec-viewer.md).

## Status, 2026-11-21

**Done** (`reports/V-2026-11-21-1300.txt`): V1–V3 PASS, CADC's gzip `1941103i.fits` read as the dev team's
test read it. V4: `find_spectrum_files` lists it as a spectrum, read by two ranges of the file (HTTP 206).
The report's 77-V-1 is the plan's words, not the app's: the description says "a gzip-compressed one's first
megabyte", the meaning the PASS line gave in other words. Not a bug.

## What it checks (`f974c4e5`, by the person's word)

- **76-V-1:** CADC keeps the ESPaDOnS product `cadc:CFHT/1941103i.fits` (2016, rox 39) gzip-compressed
  under that name, and catalogues it as `application/fits`. Downloaded by its publisher ID, it is gzip;
  `open_spectrum` said it held "no spectrum, image or photometry Spec Viewer can read".
- Spec Viewer now reads a gzip uncompressed, whatever its name, and `find_spectrum_files` reads a gzip's
  headers at CADC from its first bytes. Read by the dev team's test of this file, it is an ESPaDOnS
  product: the PASS lines below give what that test read.

## Before you start

In `~/Downloads`: `1941103i.fits` (7,470,661 bytes) and `1525350i.fits`, which QA 76 V downloaded.

## Cases

| # | Steps | PASS if |
|---|---|---|
| V1 | `open_spectrum` `path` `~/Downloads/1941103i.fits`; `get_spec_view`. | It opens, read as an image of rows: four choices (Normalized, UnNormalized, and both with no autowave correction); 213,758 points in 37 orders, 369.3–1048 nm; air taken, nm taken; heliocentric, −9.577 km/s already corrected. |
| V2 | `open_spectrum` `path` `~/Downloads/1525350i.fits` beside it; `get_spec_view`. | The same reader and four choices, read the same way: 213,578 points, 369.6–1048 nm, −24.324 km/s, as QA 76 V2 read it. |
| V3 | `get_spectrum` of `1941103i.fits`, `maxPoints` 500. | Values across 369–1048 nm, and no error. If the choice shown is Normalized, the flux lies near 1 away from lines. |
| V4 | `find_spectrum_files` `publisher_id` `ivo://cadc.nrc.ca/CFHT?1941103/1941103i`; `man find_spectrum_files`. | `1941103i.fits` is listed as holding a spectrum, its headers read at CADC. The description says a gzip's first megabyte is read, never the whole file (`25a1e184`). |

## Clean-up

`close_spectrum` both.
