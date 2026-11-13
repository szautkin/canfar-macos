# Plan 64 — A velocity axis, as a radio astronomer reads a line

Branch `1_4_3`. Asked by the person on 2026-11-13: "implement on the suggestions for scientists", after
"what would a scientist want?" about the JCMT CO 2–1 spectrum (plan 61).

## What a scientist wants, and what is in the file

A radio line is read in km/s from its rest frequency, in the radio convention, in the LSR frame. The
JCMT file says all it takes:

| Card | Value | Used for |
| --- | --- | --- |
| `RESTFRQ` | 230538000000 | the rest frequency |
| `DOPPLER` | radio | the convention the observatory used |
| `SPECSYS` | BARYCENT | the frame the axis is in |
| `SSYSSRC` | LSRK | the frame the source's velocity is quoted in |
| `OBSRA`, `OBSDEC` | 248.0954583°, −24.4765556° (FK5 J2000) | the direction, for the LSRK correction |
| `MOLECULE`, `TRANSITI` | CO, 2 - 1 | the line's name |

## Decisions (made for the person's ask; theirs to change)

- **D1 — The rest comes from the file:** `RESTFRQ`/`RESTFREQ`, else `RESTWAV`/`RESTWAVE`. With none,
  no velocity axis is offered. A rest taken from a line the person marks is a later step.
- **D2 — Conventions.** Radio and optical are both offered. The file's `DOPPLER`, or else the axis
  (radio for frequency, optical for wavelength), is listed first.
- **D3 — Frames.** The file's own frame, by its name, and LSRK when the axis is barycentric or
  heliocentric and the direction is known. LSRK is the Sun's 20 km/s motion toward the B1900 apex
  (18h, +30°), as astropy and Starlink define it. The kit holds the apex in ICRS and the speed, and
  adds their projection on the line of sight to the file's velocities. The known answers come from
  astropy 8 on the person's CANFAR session, not from this code.
- **D4 — Vacuum only.** Velocity is offered for frequency axes and vacuum wavelengths. Air wavelengths
  against a vacuum rest would be 82 km/s off.
- **D5 — A unit, not a second plot.** A velocity is a `SpectralUnit` of a new dimension, `.velocity`,
  carrying its rest, convention, frame offset and frame name, all held in its id. Everything that goes
  through metres follows it: the plot, marks, bands, line lists, overlays and exports. Kept and read
  back by its id, a velocity unit is the same unit.
- **D6 — Analyses stay in the data's unit.** A band chosen on a velocity axis goes to a run in the
  spectrum's own unit, and results are given in it.
- **D7 — The line is named.** "CO 2 - 1" (`MOLECULE` + `TRANSITI`) and the rest go in the Source pane
  and in a figure's legend.

## Tiers

1. **Kit.**
   - `.velocity` units: conversions allow non-positive velocities, and `Segment.make` keeps them on a
     velocity axis.
   - `Observation` gains `restFrequency` (Hz), `restWavelength` (m), `velocityConvention`,
     `sourceFrame`, `line`, and a direction read from `OBSRA`/`OBSDEC`.
   - `RestFrames.lsrkCorrection(rightAscension:declination:)`.
   - `SpectralUnit.velocityChoices(for spectrum:)`: radio and optical, in the file's frame and LSRK, as
     they apply.
2. **App.**
   - The spectral unit menu gets a Velocity section.
   - The axis title reads "Velocity (radio, LSRK) (km/s)".
   - A figure's legend gives the rest and the line.
   - `set_spec_view` and `get_spec_view` take and give the velocity choices by id.
   - Bands and marks keep their own unit, and runs get the data's.
3. **Words.** French, and the manual (chapter 17, English and French).

## Tests

- Kit: conversions both ways in radio, optical and relativistic conventions; negative velocities kept;
  the LSRK correction against astropy's for five directions; the JCMT fixture's choices; a velocity
  unit read back by its id.
- App: the axis title, the menu's choices for the JCMT spectrum and none for an air one, a band set on a
  velocity axis sent to a run in GHz, and the legend's rest and line.

## Status (2026-11-13)

Built and tested; not yet seen on screen, and uncommitted.

- **Kit.**
  - `SpectralDimension.velocity`, and `SpectralUnit.Velocity` (rest, convention, offset, frame), kept
    in the unit's id.
  - Conversions allow velocities below zero; `Segment.make(anyValue:)` keeps them.
  - `Observation` reads `RESTFRQ`, `RESTWAV`, `DOPPLER`, `SSYSSRC`, `MOLECULE`, `TRANSITI`, and
    `OBSRA`/`OBSDEC`.
  - `RestFrames.lsrkCorrection` uses astropy's apex and speed. `SpectralUnit.velocityChoices`.
- **App.**
  - `SpecAxisNames` is now the one wording for the axis, which the plot, the source's facts and a run's
    figure each had a copy of.
  - The unit menu has a Velocity section; a velocity is dropped on selecting a spectrum it is not of.
  - `runSpectralUnit` and `inRunUnit` keep a run's band, its spectral parameters, the form's fields
    and the suggested centres in the spectrum's own unit. `CanfarEngine.spectralParameters` is shared
    with the data-unit conversion.
  - A figure's legend gives Velocity and Line; the Source pane gives Line and Rest, and no longer
    shows "K (K)".
  - `get_spec_view` gives `velocityAxis` and `velocityAxes`; `set_spec_view` takes a velocity axis by
    its words.
- **Known answers.** LSRK from astropy 8.0.1's SpectralCoord, run on the person's CANFAR session
  through `run_code`. Fitted over 32 directions, its corrections are one vector of 20.000 km/s toward
  (270.9593926°, +30.0046709°) ICRS, the B1900 apex precessed, to 0.0007 km/s. Toward 16293-2422 the
  correction is +10.3807 km/s.
- **Tests.**
  - Kit: `VelocityAxisTests`, 7 tests.
  - App: `SpecVelocityAxisTests`, 5 tests. Each failed with its piece undone: the run unit, the reset
    on another spectrum, the legend, and the tool's words.
  - Kit 553 (1 skip), app 2673 passed (1 skip, Python), iOS builds.
- **French** strings, and the manual (chapter 17, English and French).

### On screen (2026-11-13, the person's rebuild)

- **The JCMT file.**
  - `velocityAxes` offers radio LSRK, radio barycentric, optical LSRK and optical barycentric, in that
    order. The menu's Velocity section lists the same.
  - "km/s radio LSRK" sets the axis, offset 10.3809 km/s (astropy's 10.3807).
  - At −25 to 35 km/s, the axis reads "Velocity, radio, LSRK (km/s)" against "Antenna temperature TA*
    (K)".
  - CO 2–1's self-absorption dip sits at about +4 km/s LSRK: IRAS 16293-2422's systemic velocity, as
    the file's ZSOURCE gives it (cz = 4.0 km/s, LSRK).
  - The figure's legend says "radio, LSRK, from 230.538 GHz" and "CO 2 - 1".
  - The Source pane shows Flux K, Line CO 2 - 1, Rest 230.538 GHz.
- **Fixed after the check:** the flux menu's help said a K spectrum had "no physical unit". It now says
  it is a temperature, not shown as a flux without the telescope's beam and efficiencies
  (`SpecPlotToolbar.fluxHelp`, tested, French).

Left: a radio line list (CO and its isotopologues, HCO⁺,
HCN, CS, SiO, N₂H⁺) to name the lines on a velocity axis; a rest from a line the person marks, for
optical spectra whose files name none.
