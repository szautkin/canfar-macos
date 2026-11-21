# QA 76 · C — Cube Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [05-cube-viewer](../../manual/en/05-cube-viewer.md).
**Reports:** `reports/C-<date>-<HHMM>.txt`. **Time:** one more session of 30 min. **Allocation:** none.
**The person:** C-B4.

## What we want to know

That a cube's spectral axis and units are read right; that a pixel's and a region's spectrum are the cube's
own values; that playback and tabs never leave it stuck.

## Status, 2026-11-20

- **Done, do not run again** (`reports/C-2026-11-21-0835.txt`, `reports/C-2026-11-21-0849.txt`): C1, C4,
  C5, C6, C7, C-B5, C-B6 PASS, on a JCMT HARP cube (4 × 4 × 1957, GHz, K) and a MIRI s3d (39 × 41 × 769, µm,
  MJy/sr). C-B1's frequency and wavelength cubes; C-B3's 2D image ("is a 2D image (256×256), not a cube").
  - **76-C-1** (C2): Full Range gave `windowLo` −0.143 and `windowHi` 1.145; the tools said 0–1. That is
    the design: 0 and 1 are the cube's p0.1 and p99.9, and Full Range goes past them. The descriptions
    were wrong, and `set_cube_view` refused what `get_cube_view` read.
  - **76-C-2** (C-B2): channel 1.5 answered "the arguments are not JSON".
  - C3: the channel profile is each channel's mean over the whole image, as its tool says; the plan's
    "the probe's values" was wrong. The probe and the inspector PASS.
  - Not run: C-B1's velocity and Stokes cubes, C-B3's cube of one channel. Only open files were tried.
  - "2 assistants" and the DRAGONS cube with three marks were another assistant's, not a finding.
- **Fixed in `81010463`:** what 0 and 1 are, in both tools, and
  `set_cube_view` takes any window from the data's min to its max; a fraction for a whole number names
  the argument: "`channel` is a whole number, not 1.5".
- **Session 3, about 30 minutes:** C2b, C-B2b, then the cubes C-B1 and C-B3 did not have.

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
| C3 | `probe_cube_spectrum` a pixel; `show_cube_spectrum`; `get_cube_channel_profile`. | The spectrum there; the inspector; the profile is each channel's mean over the image, in the probe's unit and axis. |
| C4 | `annotate_cube` `qa74 cube`; `update_annotation` `viewer: cube` to another channel; `select_annotation`; `list_cube_annotations`; `remove_annotation`. | It moves channel; selecting it goes there. |
| C5 | `export_cube_figure` with a mark, PNG (ask). | The figure. |
| C6 | `open_spectrum` `fromViewer: "cube"`; then with a region mark's `markID`. | Spec Viewer gets the probe's spectrum, then the region's mean, in the cube's units. |
| C7 | Both cubes open: `switch_cube_tab`. | Switches. |
| C-B1 | The Stokes cube; the velocity one and the frequency one. | Each opens on its spectral axis, the unit said. |
| C-B2 | Channel −1, past the last, 1.5. | Refused or rounded, said. |
| C-B3 | A cube of one channel; a 2D image by `open_cube`. | Said, not a crash. |
| C-B5 | A region mark across the cube's edge; its mean spectrum. | The mean of the pixels inside, said. |
| C-B6 | Playback, then `switch_cube_tab`, then close the playing cube. | Playback stops; no crash. |
| C2b | **Session 3.** `set_cube_view` `autoWindow` full; `get_cube_view`; `autoWindow` percentile; then `set_cube_view` with the `windowLo` and `windowHi` read; then `windowLo` 1 below the one read. | The read window is taken back, past 0–1; the last refused, naming this cube's range. |
| C-B2b | **Session 3.** `set_cube_view` channel 1.5. | Refused: "`channel` is a whole number, not 1.5". |
| C-B1b | **Session 3.** Find on CADC, two tries each, under 100 MB, and list them: a velocity cube (`CTYPE3` `VELO-LSR` or `VRAD`), as a `download_cutout` of 0.1° from a CGPS or VGPS HI cube (the whole cubes are far over 100 MB); a cube with a Stokes axis (VLASS Quick Look images have one, with one frequency). `open_cube` each. | Each opens on its spectral axis, the unit said; the Stokes axis said or refused, saying why. None found: SKIPPED, saying which were tried. |
| C-B3b | **Session 3.** A cube of one channel: the VLASS image above, or a JCMT SCUBA-2 reduced map (`NAXIS3` 1). `open_cube`. | Said, not a crash. |
| C-B4 | **(person)** The largest cube CADC offers that downloads in a few minutes: open, play, rotate the volume. | Opens with progress; memory steady; no freeze. |

## Clean-up

Remove your marks; close your cubes; list exported figures in the report.

## Watch

An empty Cube tab with no cube in it: one was left after R9 deleted the record of a cube that was open
(`reports/R-2026-11-20-2054.txt`, then F's session 1 saw the tab). `get_cube_view` and `list_ui_targets`
at the start: say what is there.

A spectrum in Spec Viewer whose units differ from the cube's; a region mean that takes in pixels outside
the cube.
