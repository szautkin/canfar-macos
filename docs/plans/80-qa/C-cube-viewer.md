# QA 80 · C — Cube Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [05-cube-viewer](../../manual/en/05-cube-viewer.md).
**Reports:** `reports/C-<date>-<HHMM>.txt`. **Time:** one session of 10 minutes. **Allocation:** none.
**The person:** C-B4.

## Status, 2026-11-21

- QA 79's C is done but for C-B1c, which no session ran, and the person's.
- **Session 1:** C-B1c, C-T1c. **(person):** C-B4.
- **Run 2026-11-21** (`reports/C-2026-11-21-2050.txt`, `468de60f`): C-B1c, C-T1c PASS, no finding. C-B4
  moves to QA 81.

## What we want to know

That a velocity axis with no unit in its file is given in m/s, as FITS says; that a cube opened from storage
is known by its storage identity.

## Cases

| # | Steps | PASS if |
|---|---|---|
| C-B1c | Open the CGPS cutout C-B1b downloaded (`CGPS_MF1_HI_line_image.cutout-d627e300.fits`); `get_cube_channel_profile`; `probe_cube_spectrum` its middle pixel. | Both give `spectralAxis` type VELO-LSR, unit "m/s", and `axis` values in m/s: a channel the screen shows at −53.40 km/s is near −53400 in `axis`. |
| C-T1c | **79-T-1.** `upload_file_to_vospace` that cutout from Downloads to `verbinal-qa-74/qa80-cube.fits`; `open_vospace_file` it, viewer `cube`; `get_cube_view`; `list_open_tabs`. | `identity` `vos:verbinal-qa-74/qa80-cube.fits` in `get_cube_view` and on its tab in `list_open_tabs`. |
| C-B4 | **(person)** The largest cube CADC offers that downloads in a few minutes: open, play, rotate the volume. | Opens with progress; memory steady; no freeze. |

## Clean-up

Close the cubes you opened (`close_tab` `kind` cube); `delete_vospace_node` `verbinal-qa-74/qa80-cube.fits`.
