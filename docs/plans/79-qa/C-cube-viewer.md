# QA 79 · C — Cube Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [05-cube-viewer](../../manual/en/05-cube-viewer.md).
**Reports:** `reports/C-<date>-<HHMM>.txt`. **Time:** one session of 25 minutes. **Allocation:** none.
**The person:** C-B4.

## Status, 2026-11-21

- **Done before:** C1–C7, C-B1's frequency and wavelength cubes, C-B2, C-B3's 2D image, C-B5, C-B6, and the fixes
  76-C-1 and 76-C-2 (QA 77 C). No `.fits.gz` cube under 100 MB at CADC (QA 77 C3).
- **Session 1:** the cubes not yet tried: C-B1b, C-B3b. **(person):** C-B4.

## Cases

| # | Steps | PASS if |
|---|---|---|
| C-B1b | Find on CADC, two tries each, under 100 MB, and list them: a velocity cube (`CTYPE3` `VELO-LSR` or `VRAD`), as a `download_cutout` of 0.1° from a CGPS or VGPS HI cube (the whole cubes are far over 100 MB); a cube with a Stokes axis (VLASS Quick Look images have one, with one frequency). `open_cube` each. | Each opens on its spectral axis, the unit said; the Stokes axis said or refused, saying why. None found: SKIPPED, saying which were tried. |
| C-B3b | A cube of one channel: the VLASS image above, or a JCMT SCUBA-2 reduced map (`NAXIS3` 1). `open_cube`. | Said, not a crash. |
| C-B4 | **(person)** The largest cube CADC offers that downloads in a few minutes: open, play, rotate the volume. | Opens with progress; memory steady; no freeze. |

## Clean-up

Close the cubes you opened (`close_tab` `kind` cube); list in the report what you downloaded.

## Watch

An empty Cube tab with no cube in it; a cube opened on the wrong axis; a Stokes axis read as spectral.
