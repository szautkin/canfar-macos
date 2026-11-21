# QA 77 · C — Cube Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Reports:** `reports/C-<date>-<HHMM>.txt`.
**Time:** one session, 10 minutes. **The person:** nothing. **Manual:** [05-cube-viewer](../../manual/en/05-cube-viewer.md).

## Status, 2026-11-21

**Done** (`reports/C-2026-11-21-1235.txt`): C1 and C2 PASS. C3 SKIPPED: CADC's JCMT, CGPS and VGPS
records hold no `.fits.gz` under 100 MB; JCMT's gzip files are `.sdf.gz`. The kit's tests cover a gzip cube.

## What it checks

- **76-C-1** (`81010463`): after Full Range, `get_cube_view` read `windowLo` −0.143 and `windowHi` 1.145,
  while the tools said the window runs 0–1, and `set_cube_view` refused the window it had just read. By
  design, 0 and 1 are the cube's 0.1st and 99.9th percentiles, and Full Range goes past them to the data's
  min and max. The descriptions now say so, and any window from the min to the max is taken.
- **76-C-2** (`81010463`): `channel` 1.5 was answered "the arguments are not JSON".
- **gzip** (`f974c4e5`): a cube compressed with gzip opens uncompressed, from a copy made once.

## Before you start

The JCMT HARP cube `jcmth20240902_00030_01_reduced001_nit_000.fits` (Research 2F9E4262, 4 × 4 × 1957, GHz,
K): `open_cube` it.

## Cases

| # | Steps | PASS if |
|---|---|---|
| C1 | `man set_cube_view`. `set_cube_view` `autoWindow` `full`; `get_cube_view`. Then `autoWindow` `percentile`; then `set_cube_view` with the `windowLo` and `windowHi` read after `full`; `get_cube_view`. Then `windowLo` 1 below the one read. | The description says 0 is the cube's 0.1st percentile and 1 its 99.9th, and Full Range goes past them. The window read after `full` is taken back as it was, past 0–1. The last is refused, naming this cube's range: "windowLo and windowHi lie within L…H on this cube, its min and max; 0 and 1 are its p0.1 and p99.9". |
| C2 | `set_cube_view` `{"channel":1.5}`; then `{"channel":2.0}`. | 1.5 refused: "`channel` is a whole number, not 1.5". 2.0 taken: channel 2. |
| C3 | A cube CADC keeps as `.fits.gz`, under 100 MB: at most three tries in `get_data_links` of JCMT, CGPS or VGPS records, saying where you looked. `download_observation` with its `file`; `open_cube`. None found: SKIPPED. | It opens under its own name, on its spectral axis, as an uncompressed cube does. |

## Clean-up

`close_tab` `kind` cube the cubes you opened (`list_open_tabs` gives their index); the HARP cube may stay.
