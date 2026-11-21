# QA 76 · C — Cube Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [05-cube-viewer](../../manual/en/05-cube-viewer.md).
**Reports:** `reports/C-<date>-<HHMM>.txt`. **Time:** two sessions of 45 min. **Allocation:** none.
**The person:** C-B4.

## What we want to know

That a cube's spectral axis and units are read right; that a pixel's and a region's spectrum are the cube's
own values; that playback and tabs never leave it stuck.

## Status, 2026-11-20

- Not started. FIX-14 passed: a 1 × 1 × N file says it is one spectrum, not a cube.
- **Session 1:** find the cubes, C1–C4. **Session 2:** C5–C7, C-B1–C-B6.

## Before you start

Two cubes from CADC, the smallest that suit: a JCMT HARP raster map and an ALMA cube. Check each with
`get_fits_header`: NAXIS1 and NAXIS2 above 1, NAXIS3 the spectral axis. One with a Stokes axis if CADC has
one small enough; one in velocity and one in frequency. Not the JCMT 16293 records: each of their files is a
single spectrum. List what you found, with sizes, in the report.

## Cases

| # | Steps | PASS if |
|---|---|---|
| C1 | `list_recent_cubes`; `open_cube` each cube. | Each opens; the panel says its axes and units. |
| C2 | `set_cube_view` channel, playback, colour, `autoWindow` auto, percentile, full; `set_cube_transfer`; `set_cube_camera`; `get_cube_image` (`maxPixels` 768). | Each shows; `get_cube_view` agrees. |
| C3 | `probe_cube_spectrum` a pixel; `show_cube_spectrum`; `get_cube_channel_profile` there. | The spectrum there; the inspector; the profile's values are the probe's. |
| C4 | `annotate_cube` `qa74 cube`; `update_annotation` `viewer: cube` to another channel; `select_annotation`; `list_cube_annotations`; `remove_annotation`. | It moves channel; selecting it goes there. |
| C5 | `export_cube_figure` with a mark, PNG (ask). | The figure. |
| C6 | `open_spectrum` `fromViewer: "cube"`; then with a region mark's `markID`. | Spec Viewer gets the probe's spectrum, then the region's mean, in the cube's units. |
| C7 | Both cubes open: `switch_cube_tab`. | Switches. |
| C-B1 | The Stokes cube; the velocity one and the frequency one. | Each opens on its spectral axis, the unit said. |
| C-B2 | Channel −1, past the last, 1.5. | Refused or rounded, said. |
| C-B3 | A cube of one channel; a 2D image by `open_cube`. | Said, not a crash. |
| C-B5 | A region mark across the cube's edge; its mean spectrum. | The mean of the pixels inside, said. |
| C-B6 | Playback, then `switch_cube_tab`, then close the playing cube. | Playback stops; no crash. |
| C-B4 | **(person)** The largest cube CADC offers that downloads in a few minutes: open, play, rotate the volume. | Opens with progress; memory steady; no freeze. |

## Clean-up

Remove your marks; close your cubes; list exported figures in the report.

## Watch

An empty Cube tab with no cube in it: one was left after R9 deleted the record of a cube that was open
(`reports/R-2026-11-20-2054.txt`, then F's session 1 saw the tab). `get_cube_view` and `list_ui_targets`
at the start: say what is there.

A spectrum in Spec Viewer whose units differ from the cube's; a region mean that takes in pixels outside
the cube.
