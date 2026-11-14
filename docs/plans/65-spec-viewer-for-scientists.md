# Plan 65 — Spec Viewer for scientists: lines, velocities, SPIRou, the flux axis, the data

Branch `1_4_3`. Asked by the person on 2026-11-13: "let's focus on the Spec Viewer and its analyses part
please: radio line, velocity axis work, spirous, flux axis clip issue, data export; will this satisfy
and make scientists happy of the Spec Viewer feature?"

## Will this satisfy a scientist? An honest answer

These five close gaps a scientist hits within minutes: a line with no name, a velocity axis that only
exists when the file names a rest, a SPIRou medium that is assumed, a deep line cut off by the axis, and
an export that cannot be opened again. Fixing them makes Spec Viewer trustworthy to look with. It does
not yet make it the place a scientist measures in. Three things decide that, and they are proposed
below (P1–P3) for the person to choose.

- **P1 — Measurements in the units they think in.** A radio astronomer reports a line's centre and
  FWHM in km/s and its integrated intensity in K km/s, not in GHz. This plan shows a fit's results
  in km/s when the axis is a velocity (item 2). An integrated-intensity analysis (moment 0, 1 and 2
  over a velocity range, with σ from the channels) would be a new recipe.
- **P2 — A baseline.** Radio spectra are reduced by fitting a low-order polynomial to the line-free
  channels and taking it off. Normalize continuum does this for optical spectra; a radio form of it,
  with line-free windows chosen on the plot, would be a new recipe.
- **P3 — Smoothing and resampling.** Hanning or boxcar smoothing, and resampling to a coarser velocity
  grid, are how a weak line is seen. A display-only smoothing, and a resampling recipe.

SPIRou users would further want the telluric-corrected `t` files read, order merging, and radial
velocities from line masks (CCF). These are noted, not planned here.

## Items

1. **A radio line list.** "Radio: molecules and masers", rest frequencies as vacuum wavelengths:
   - CO, ¹³CO and C¹⁸O (1–0, 2–1, 3–2) and CO 4–3;
   - HCO⁺, HCN (1–0, 3–2, 4–3), HNC 1–0, CS (2–1, 3–2, 5–4, 7–6), SiO v=0 (2–1, 5–4, 8–7);
   - N₂H⁺ (1–0, 3–2), DCO⁺ 3–2, H₂CO 3₀₃–2₀₂, SO 6₅–5₄, CN 1–0;
   - [C I] ³P₁–³P₀, [C II] 158 µm;
   - H I 21 cm, OH (1665, 1667 MHz), H₂O 22 GHz, NH₃ (1,1) and (2,2), SiO v=1 1–0, CH₃OH 6.7 GHz.

   Source: CDMS and Lovas (2004, NIST recommended rest frequencies). The values are written from those
   lists. **Checking them against Splatalogue from the CANFAR session is an outside call: the person's
   OK first.**
2. **The velocity axis.**
   - **A rest from a line:** a line mark the person made, or a listed line under the cursor, gives a
     velocity axis from it. That covers optical spectra whose files name no rest, and works in the
     spectrum's own medium, so air spectra too.
   - **A fit's results in km/s** while the axis is a velocity. The centre is shown as a velocity, and a
     width (FWHM) as a velocity width, beside the values in the data's unit.
3. **SPIRou's medium, measured.** On the person's CANFAR session, through `run_code`, fit Gl 251's
   K I doublet in `2362486e.fits`, the file in storage. The doublet's air wavelengths are 12432.27 and
   12522.13 Å; vacuum adds about 3.4 Å.
   - The right medium gives both lines one velocity, near Gl 251's topocentric +15 km/s (its RV less
     the BERV). The wrong medium is 82 km/s off.
   - If vacuum is confirmed, `SpectrumHeader` moves SPIRou from documented to measured, with the
     measurement as its reason.
4. **The flux axis does not cut a deep line.**
   - Today the range comes from the 0.5th–99.5th percentiles of the points in view. At 720–738 nm on
     Betelgeuse, a line core at 0.37 fell under the axis's 0.4.
   - New rule: once the noisy orders are set aside (plan 59 3.3), the extremes of a 5-point running
     median. A line core a few pixels wide is in; a 1- or 2-pixel spike, such as a cosmic ray, is not.
5. **A velocity export can be opened again.**
   - An ECSV written on a velocity axis carries its rest (vacuum metres), convention, frame and offset
     in its meta.
   - The text reader rebuilds the velocity unit from them, so Spec Viewer opens it on that axis and can
     show it in GHz or nm. astropy users read the same meta.

6. **A run that can find nothing is refused before it is sent** (found live, 2026-11-13, below).
   - A band that holds none of a source's points: said with the band and where the source's points are.
     Before, `check_analysis` said "ready" and that the source had no error column, though it has one.
     The band is in the unit shown (the selected spectrum's Å), so a GHz band typed for another source
     falls there.
   - A template redshift of a spectrum the library cannot reach at any redshift tried: its rest range
     (1115.3–10486.5 Å, `templates/index.json`) from `LEAST_Z` (−0.005) to `zmax`. A CO 2–1 spectrum at
     230 GHz was "ready". Only what can never be compared is refused; whether enough is shared stays the
     recipe's to say. A test holds the reach to the index and the recipe.
   - One kit function (`AnalysisCautions.refusals`), worded and in French like the cautions. The tool, `check_analysis`
     (`problems`) and the form (Run waits, the reason under it) say the same, before signing in or a
     session is asked for.

## Status (2026-11-13): built and tested, uncommitted

- **1 Radio list:** 40 lines, `SpectralLineLists.radio`; the test holds CO 2–1, H I and others to
  their rest frequencies. Splatalogue check: waits for the person's OK.
- **2 Velocity axis:** a line mark gives an axis (gauge button on the mark, `set_spec_view
  velocityFrom`); its id carries the line's name. A fit's centre, FWHM, σ and line flux are said on the
  axis shown ("On the axis shown: …"); radio K GHz becomes K km/s.
- **3 SPIRou: vacuum, measured** on CANFAR from Gl 251's K I 12432/12522 and Al I 13123/13150 Å.
  Vacuum gives +14.32, +14.85, +14.75 and +15.08 km/s, one velocity. Air would give +96.4 to +97.1
  km/s. `measuredMedia` holds it with the measurement as its reason.
- **4 Flux axis:** the running median was tried and dropped: it smoothed the 0.37 core to 0.42. Instead,
  a point whose σ is over 3× its segment's median σ is set aside, and so is a lone pixel more than 5×
  its four neighbours' range from their median. The rest's extremes are padded. The Betelgeuse test's
  ceiling moved from 1.4 to 1.75: the old 1.4 was a property of the percentile rule, which clipped the
  core. The noise guard stays.
- **5 Velocity export:** `velocity_rest_m`, `velocity_convention`, `velocity_frame` and
  `velocity_offset_m_s`, in the ECSV meta or as CSV `#` comments; read back onto the same axis. A CSV
  header bug that dropped the comments was fixed on the way.
- **6 Refusals before the run:** as above.
- **Live (2026-11-13), on the build running:**
  - A fact said by an assistant (`set_spectrum_facts frame observed`) shows "An assistant said" with
    the robot, and `by: assistant` in the view. Given back with "file", it is taken again.
  - `check_analysis` answers "ready" for an Hα fit on the SDSS spectrum, and refuses a one-spectrum
    radial velocity by name.
  - The two cases in item 6 were found then.
- **Seen on screen (2026-11-13, the person's rebuild `921328b7+`), on CADC data:**
  - **Radio list** on JCMT 16293-2422: "CO 2–1" at 230.538 GHz beside the self-absorbed line.
  - **Betelgeuse** (CFHT 1573200), 720–738 nm: the axis now runs 0.36–1.12, and the 0.38 cores are in.
  - **An axis from a marked Hα:** optical, heliocentric, ±150 km/s.
  - **A velocity export, reopened:** on the same axis, 340 points.
  - **Fit results in km/s:** a 2-component fit of CO 2–1 on the LSRK axis gives centres +2.372 ±
    0.039 and +6.329 ± 0.032 km/s, FWHM 2.67 and 3.75 km/s, and 37.5 and 60.8 K km/s. These are
    the values worked out by hand from its GHz ones.
  - **The refusal under Run:** a template redshift of the CO spectrum, with Run waiting.
- **Found by that check and fixed** (tests first, each shown failing with its piece undone):
  - `set_spec_view` with `velocityFrom` and `range` took the range in nm, before the axis became a
    velocity. Now the axis is set first, as with `spectralUnit`, and asking for both is refused.
  - The reopened export lost its medium (air), frame (heliocentric) and object. The ECSV reader now
    reads what Verbinal writes: object, telescope, instrument, date_obs, resolving_power, program,
    wavelengths/medium, and `frame`/`frame_velocity`. The writer adds those last two because
    `already_corrected` is formatted in the person's locale.
  - The fit's km/s values came after 18 rows in GHz. On a velocity axis they now come first, then
    "In the spectrum's own unit, GHz".
  - `open_spectrum` without `file` answered "observationNotFound" for a record whose files were
    fetched by name. It now says what the FITS tools say: no main file, and the files it has.
- **The radio list, checked: all 40 lines.**
  - **Against CADC's own JCMT metadata** (CAOM-2 `energy_restwav` around 16293-2422, Orion KL,
    Sgr B2 and IRC+10216): 21 lines, each within 0.13 km/s.
    - CADC's wavelengths were made with c = 2.997925×10⁸ m/s. Converted back with it, they are
      JCMT's tuning frequencies, and 10 lines agree within 10 kHz.
    - The others differ by a rounded tuning value, by Lovas against CDMS, or by another hyperfine
      component (HCN 1–0, HCN 3–2).
  - **Against Splatalogue,** for the 19 that CADC has no line for or carries rounded, as the person
    allowed (from CANFAR, astroquery 0.4.11): each within 0.03 km/s of CDMS, JPL or Lovas.
  - **CADC's DRAO H I** rest wavelength is c / 1.42 GHz exactly: rounded in CADC's metadata,
    85.6 km/s off the line. That is worth telling CADC.
- **Left:** seen on screen after the next rebuild: the km/s rows first, and the reopened export's
  facts.

## Rules (as before)

Tests first, with known answers from outside the code under test. Each fix is shown failing with its
piece undone. French, and the manual. No Python on the Mac. Outside calls only through Verbinal's tools,
with the person's OK where they leave CADC, CANFAR and the VizieR and Sesame mirrors. Commit on the
person's word.
