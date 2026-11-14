# Plan 66 — Spec Viewer for radio astronomers: moments, baselines, smoothing

Branch `1_4_3`. The person, 2026-11-13, on plan 65's proposals: "ok for P1-P2 P3". The rule for the
data: "use only cadc data collections please, look them up thoroughly and find your data for testing
if you cannot then you can look up the other sources".

Plan 65 made Spec Viewer trustworthy to look with. This plan makes it a place a radio astronomer
measures in: an integrated intensity in K km/s with its σ (P1), a baseline taken off (P2), and a weak
line seen by smoothing or resampling (P3).

## The pieces

0. **A run's spectrum opens in Spec Viewer.** Today a run's products can only be saved. A product that
   is a spectrum gets **Open in Spec Viewer**, for the person and for assistants
   (`open_spectrum run`, `product`). Its ECSV carries the source's meta, so it opens with its object,
   medium and frame (the reader reads them since plan 65's fix). Then:
   - the baseline-subtracted spectrum (P2) and the resampled one (P3) open as new sources;
   - so do Normalize continuum's normalized spectrum and Stack epochs' stack, which are saved today
     but cannot be looked at.

   A source made by a run says so in its facts: "made by run …, from …".

1. **P1 — Moments: `spec_line_moments`, on CANFAR.**
   - **Inputs.** One spectrum. The band is required: the line's window, as the person selects it on
     the velocity axis.
   - **What it gives.**
     - Moment 0, the integrated intensity: Σ T Δx, in the flux unit times the spectral unit.
     - Moment 1, the centroid.
     - Moment 2, the dispersion.
     - The peak and where it is.
     - The number of channels, and the S/N of moment 0.
   - **Axis.** Each is said on the velocity axis shown, as a fit's values already are (plan 65, item 2):
     K GHz becomes K km/s.
   - **σ.** As built:
     - **Each channel's σ:** from the file's errors, or from `rms`, the scatter of the line-free
       channels, which P2's Baseline will give.
       - A "beside the window" rms was dropped: a recipe receives the spectrum already cut to the
         band.
       - With neither, the moments come without σ, and that is said.
       - Given `rms`, the "no error column" caution is not said (`Inputs.errorsParameter`).
     - **The moments' σ:** propagated to first order.
     - **`clip` n:** moments 1 and 2 take only the channels above n σ; moment 0 takes them all.
   - **Warnings:**
     - a window that cuts the line (first or last channel above 3σ);
     - moment 0 under 3σ, when moments 1 and 2 are not given;
     - too few channels above the clip;
     - a spread that is not positive. Seen in the tests: at ±8σ windows, noise in the wings outweighs
       the line in 0.3 % of draws. The warning says to narrow the band or set a clip.
   - **Checked against.** specutils 2.4 (`line_flux`, `centroid`, `gaussian_sigma_width`) on CANFAR,
     on JCMT 16293-2422 CO 2–1: an independent implementation, on CADC's data.

2. **P2 — Baseline: `spec_baseline`, on CANFAR.**
   - **Inputs.** One spectrum. The band is optional: the stretch to fit, else the whole spectrum.
   - **Parameters.**
     - `order`: the polynomial's order, 0–7, default 1.
     - `exclude`: the line windows to leave out, as [from, to] pairs. This is a new parameter kind,
       `.ranges(.spectral)`. The form suggests the band marks on the spectrum.
     - With no windows, the line is found and left out by iterative 3σ clipping.
   - **What it gives.**
     - The rms of the residuals in the fitted channels.
     - The coefficients.
     - The baseline and the subtracted spectrum as series.
     - The subtracted spectrum as an ECSV product. It keeps each channel's σ, or the rms when the
       file has none, and opens as a new source (piece 0).
   - **Checked against.** A CADC JCMT spectrum with a known polynomial added (a known answer:
     recovered within the noise), and numpy's `polyfit` on the same channels.

3. **P3 — Smoothing and resampling.**
   - **Display smoothing (the viewer, Swift).**
     - A **Smooth** menu: None, Hanning, Boxcar 3/5/9, Gaussian (FWHM in channels).
     - What is shown is smoothed, with σ propagated for the ±1σ band (√Σw²σ²). The legend and the
       figure plate say "Hanning-smoothed".
     - Runs and data exports take the data as read, and the export sheet says so.
     - Debounced, computed off the main thread.
   - **Resampling: `spec_resample`, on CANFAR.**
     - Onto channels of `width` km/s: uniform in radio velocity (linear in ν) for a frequency axis,
       uniform in ln λ for a wavelength axis.
     - Flux-conserving: overlap-weighted, with σ propagated. The correlation between new channels is
       said.
     - The product opens as a new source (piece 0).
     - Checked against specutils' `FluxConservingResampler` on CANFAR, on a CADC spectrum.

## Test data — CADC first

- **JCMT ACSIS reduced spectra** (`reduced-…` planes):
  - 16293-2422 CO 2–1, kept;
  - more lines of the same source, which CADC catalogues: ¹³CO, C¹⁸O 2–1 and 3–2, HCO⁺ 4–3,
    CS 7–6 and H¹³CO⁺ 3–2. A weak C¹⁸O line is the smoothing case.
- **A baseline:** the same spectra with a known polynomial added, since reduced products are already
  baselined, plus any CADC product whose baseline is left in. Search JCMT `cal level 1` stare spectra.
- **Optical cases** (resampling to km/s, moments of an absorption line), on CADC data:
  - CFHT ESPaDOnS Betelgeuse, kept;
  - CFHT SPIRou Gl 251, kept.

## Order of work

1. P1, moments. It gives values only and needs nothing from piece 0, and it is what radio
   astronomers report first.
2. P3's display smoothing.
3. Piece 0: a product as a source.
4. P2, baseline, with the ranges parameter kind.
5. P3's resampling.

## Status

- **P2, Baseline, built and tested (2026-11-14), committed:** all 159 recipe tests pass on CANFAR.
  - **A new parameter kind, `.ranges(unit:, max:)`:** [from, to] pairs, none by default, a pair given
    high first taken low first, an empty one refused; its schema a list of pairs. Typed in the form as
    the person writes them — "6555–6570, 6580-6590", "-12 – -4", "20 to 30" — and shown back so; sent
    in the spectrum's own unit, low first again (a band in GHz on a spectrum in Å).
  - **`spec_baseline` 1.0.0:** a polynomial of order 0–7 (`numpy.polynomial.Polynomial.fit`) through the
    channels outside `exclude`, or those iterative 3 × robust-rms clipping keeps; weighted by 1/σ; the
    residuals' rms and the channels fitted; the polynomial in words; the baseline and the subtracted
    spectrum as series; the product — Subtracted (σ each channel's, else the rms), Spectrum,
    Baseline — carrying its source's description, a radio line's rest with it.
  - **Tests:** the kind (kit), the field's parse (app), the conversion (app, each piece shown failing
    undone); the recipe's against a known polynomial under a line, numpy's `polyfit` on the same
    channels and weighted, the line found by clipping, too few channels refused, and the product.
  - **Found by the person's first run (2026-11-14), on 16293-2422's CO 2–1:** the image check blocked
    Baseline — "its own known answer came out wrong". Its line's wings (σ 0.002 GHz) reached past its
    window at 2e-5 K, where an exact answer is held to 1e-9; and no test ran the recipes' own known
    answers, only the checker's mechanics. The line is now ±10σ inside its window, and a test runs
    every recipe's own known answer where the science is — shown failing with the old line.
    The form's **Leave out** is in GHz on a km/s axis, as plan 64 D6 sets a run up in the
    spectrum's own unit: the manual said "the unit the plot shows", corrected.
  - **Seen on the person's rebuild (2026-11-14), on CADC's JCMT 16293-2422 CO 2–1** (run
    20261114-184828-0fe6, order 1, the line and its outflow wing left out, 230.508–230.557 GHz): 6137
    channels fitted, rms 0.0716 K, −0.0024 + 0.0111 (x − 230.5429) K — a reduced product, near flat —
    the baseline drawn over the spectrum; the product opened from storage as Subtracted, Spectrum,
    Baseline, on km/s axes from its carried 230.538 GHz rest, Made by said.
  - **The known answer on the person's data (CANFAR):** a polynomial of order 2, −0.38 to +0.56 K across
    the band, added to that spectrum, recovered to 7e-16 K — the noise allows 0.0009 K — and the same
    to 1e-15 K as numpy's weighted `polyfit` on the same channels; the rms unchanged, 0.07157 K.
  - **Found there and fixed, test first:** only barycentric velocity axes were offered on the product,
    as LSRK needs where the source is on the sky: the description carries RA and Dec now.
  - **Left:** the form suggesting the source's band marks for **Leave out** — built in plan 68 T7
    (`.bandMarks`, 2026-11-14); closed there once seen on the rebuild.
- **Piece 0, the recipes' part, built and tested (2026-11-14), committed c41ffbbe:** a product carries what its sources
  are, so it opens as they did.
  - **The kit:** `Observation.described` — object, telescope, instrument, program, date_obs,
    resolving_power, temperature_scale, rest_frequency or rest_wavelength, velocity_convention,
    source_frame, line, frame, frame_velocity — and the text reader reads each back.
  - **The app:** a run's input table carries its source's description, beside the time and place an
    analysis asks for, each key once.
  - **The recipes:** `inputs.carried(sources)`, what every source says alike; Normalize continuum's
    product carries its source's, Stack epochs' what its epochs share, in the medium and frame it put
    them in (vacuum when both media were there; the frame all were put in, else none; never one
    epoch's date or velocity). Both 1.2.0.
  - **Tests:** the kit's round trip; the engine's (each key once, shown failing undone); the recipes'
    two on CANFAR, with a stack corrected into the barycentric frame saying so: all 153 recipe tests
    pass there, and each change undone fails its test (4). The first bundle carried macOS's `._`
    attribute files, which the package's stray-file test caught: bundles are made with
    `COPYFILE_DISABLE=1` and `--no-xattrs`.
  - **Seen on the person's data (2026-11-14):** Stack epochs again on Betelgeuse's two ESPaDOnS
    epochs (run 20261114-181708-da8d): the product says Betelgeuse, CFHT 3.6m, ESPaDOnS, R 65000,
    heliocentric, air, normalized — corrections 0 km/s, both already heliocentric — and opens titled
    Betelgeuse, In air and Heliocentric "from the file", beside the stack of 10 November, which still
    says Not said and As observed.
- **Piece 0, the app's part, built and tested (2026-11-14), committed 4b2c206f:**
  - **The kit:** a product names the spectra its table holds (`Output.spectra`): Normalize continuum's
    `table` — Normalized (`normalized` ± `normalized_uncertainty`, "normalized"), Spectrum, Continuum;
    Stack epochs' `table` — Stack (`flux` ± `uncertainty`), then each Epoch n. The text reader opens a
    product as those spectra, the one the run was for first, and reads astropy's meta (`!!omap`, in
    its section only, a value's colons kept) and a flag column's True and False — Normalize's product
    could not be read at all. The run that made it is its provenance (`RunProduct`: analysis, run,
    sources).
  - **The app:** a product that holds spectra has **Open in Spec Viewer** on the result: asked first
    while a project is open, as any file; the project's own file on this Mac, or read from storage and
    known there (`vos:`). The Source pane says **Made by** "Stack epochs, run …, from a.fits, b.fits".
  - **Assistants:** `open_spectrum` `run`, `product` (the one spectrum product when absent), into a
    project only with `addToProject`; a table of values, an unknown run, no project: refused, saying
    why. `get_spec_view` `sources[].madeBy`.
  - **Tests:** the kit's `ProductSpectrumTests` (4) and the app's `SpecRunProductTests` (3), each piece
    shown failing undone (8 in the kit, 5 in the app). An older product (Betelgeuse's stack, 2026-11-10)
    is read the same: its analysis names its spectra.
  - **Seen on the person's rebuild (2026-11-14):** in Betelgeuse's project, the result's Open in Spec
    Viewer beside Save a Copy… and Show in Finder; `open_spectrum run` opened the stack of 10 November
    (213,444 points) from the project's `products/`: Stack, Epoch 1, Epoch 2; Made by "Stack epochs,
    run 20261110-020504-c1ef, from 1525350i.fits, 1573200i.fits"; Hα at 656.3 nm.
  - **What it showed wrong, the recipes' part:** Wavelengths "Not said" and Frame "As observed
    (taken)", where both epochs are in air and heliocentric — a radial velocity measured on the stack
    would correct it again. Each product is to carry its source's meta — object, instrument, date,
    frame, medium, the rest of a radio line — what all of a stack's epochs share. Recipe tests on CANFAR.
- **P3's display smoothing, committed a2ff6c44 (2026-11-14):**
  - **The math, in the kit** (`Spectrum1D.smoothed`, `SpectrumSmoothing`): Hanning ¼ ½ ¼ (the channels
    kept, not halved), Boxcar 3/5/9, Gaussian of FWHM 2/3/5/10 channels out to 3σ. Each segment on its
    own; σ √Σw²σ²; at an edge or beside a gap the weights left are used, summing to 1 again, and a gap
    stays a gap.
  - **The viewer:** a Smooth menu beside ±1σ, its label the choice. What is drawn, the ±1σ band, the
    cursor's value, σ and S/N are smoothed; `SpecPlotData.spectrum` stays as read. A figure's legend
    says it ("Hanning-smoothed"); Export's data says it writes the data as read.
  - **Off the main actor, the last choice winning,** and the plot on show stays until the smoothed one
    is drawn: never blanked to "Preparing the plot…". A menu is a choice, not a slider: no debounce
    beyond that.
  - **Assistants:** `set_spec_view` `smooth`; `get_spec_view` `display.smoothing`, `smoothed`;
    `get_spectrum` says it is never smoothed.
  - **Tests, against answers known without the code:** the kit's 8 (a kernel's response to one
    channel; σ said against the scatter measured on seeded noise, 1/√n and √(3/8); FWHM 8 and 6 making
    10, the area kept; a flat spectrum flat to its ends; gaps; unequal σ; orders apart; the names),
    each rule shown failing undone (5); the app's 4, each piece shown failing undone.
  - **On the person's rebuild (2026-11-14):** the Smooth menu beside ±1σ, its items in sections, on
    JCMT's C¹⁸O 2–1 of 16293-2422 (`acsis_00018_20070712T061512`, 7,742 channels of 0.04 km/s: a line
    of 3 K in 1 K of noise per channel). Search's ADQL results now show their columns (plan 67's fix).
  - **Found there and fixed, tests first:** no menu of Spec Viewer ticked its choice — units, flux,
    Lines, Smooth — nor Search's column units: a checkmark drawn as the item's image is not shown in a
    Mac menu (macOS 27), while Wavelengths' picker showed its ✓. `MenuChoice`, a toggle, ticks it as
    the system does; and an open menu's chosen item is read `checked: true` by `list_ui_targets` and
    `open_ui`, so an assistant sees it too. A window test opens the toolbar's menus as `open_ui` does
    and reads the ✓; each piece shown failing undone (4).
  - **On the next rebuild (2026-11-14), seen:** `set_spec_view smooth` Hanning, then Gaussian 5 on the
    C¹⁸O line: about ±2 K of noise per channel down to about ±0.5 K, the line clear at 3.2 K; the
    menu's label "Gaussian 5" and its ✓ (`checked: true` read by `open_ui`); Export's data sheet saying
    the data are written as read; `get_spec_image`'s legend "Smoothing: Gaussian-smoothed, FWHM 5
    channels".
  - **Found there and fixed, test first:** `set_spec_view` answered before the plot was drawn: a
    picture taken straight after showed the plot before (and a unit changed, "Preparing the plot…").
    It now answers once what it changed is drawn, three seconds at most; each part shown failing
    undone.
- **P1, built and tested (2026-11-13), committed 732ad72e.** The question it left — a run with no
  project making "16293-2422_2" — was settled by plan 67's D3: a run needs a project open.
  - **What was built:**
    - the descriptor, with `errorsParameter`;
    - an `optional` number parameter (`rms`). Found by the first app test: a number with no
      default was required, so moments could not run without an rms;
    - the recipe, with its known answer, and taking Show Code's `seed`. Found by reading
      AnalysisPython: every recipe's call is written with a seed;
    - the recipe tests (9);
    - the app's warnings, in English and French;
    - the descriptor's French, and the manual's table.
  - **Tests:**
    - On CANFAR: all 151 recipe tests pass.
    - Kit: 564 (1 skipped).
    - App: the analysis, velocity and parity tests pass.
  - **Checked against specutils 2.4 on CADC's JCMT 16293-2422 CO 2–1** (the fit run's input, 806
    channels, 230.5306–230.5552 GHz): m0, m1, m2 and σ(m0) agree to 10⁻¹³.
    - On the LSRK axis that is 130.95 ± 0.08 K km/s, a centroid of 5.196 ± 0.005 km/s and a
      dispersion of 3.97 km/s (FWHM 9.34).
    - "lineCut" is said, correctly: at S/N 1714 the wings at −12 and +20 km/s are still above 3σ.
  - **Live on the person's rebuild (2026-11-13 17:50):**
    - **The run:** the person pressed Run on JCMT 16293-2422 CO 2–1, band −15…+25 km/s LSRK. It
      took 50 s, including putting the updated package in storage.
    - **The result on screen:** the km/s block comes first. 131.832 ± 0.085 K km/s, centroid
      5.3117 ± 0.0075 km/s, dispersion 4.181 ± 0.013 km/s, FWHM 9.846 km/s. Then the GHz block.
    - **Show Code:** its script, run on CANFAR as written, gives the run's numbers exactly.
    - **Plan 65's fixes, seen live:**
      - `velocityFrom` with `range` in one call;
      - the reopened export's facts: air and heliocentric "from the file", the object, instrument,
        date and R;
      - `open_spectrum`'s "no main file" message.
  - **Found by that check and fixed** (tests first, each shown failing):
    - **"Set: Channel rms"** with the rms left empty: the optional parameter's null counted as a
      change. `AnalysisRunLoading.changed` now leaves nulls out.
    - **Show Code's comments** said "the spectrum the run fitted" and "the Monte Carlo draws". Now
      "measured" and "its seed: any random draws".
    - **A flux with no astropy unit** came back "relative" on reopening. A JCMT K was written beside
      its column as `flux_unit_text` and never read; Betelgeuse's "normalized" was not written at
      all. Both are now written and read back.
      - A recipe's input carries the same words, so a normalized spectrum's line flux is said in
        "normalized nm" instead of "nm".
  - **Left:**
    - See this round's three fixes on screen after the next rebuild.
    - A question for the person: a run with no project open made "16293-2422_2" beside the
      existing "16293-2422". Should it open the target's existing project instead? Settled by plan
      67's D3: Run needs a project open.

Each piece:
- tests first, with known answers from outside the code under test;
- shown failing with its piece undone;
- the recipe checked on CANFAR against the independent implementation, in a dev-check bundle;
- French, the manual, an on-screen check, and the tools' parity (each analysis has its tool).

## Rules (as before)

- No Python on the Mac: recipes run on CANFAR.
- Outside calls only through Verbinal's tools: CADC first, other sources when CADC has none.
- Commit on the person's word.
