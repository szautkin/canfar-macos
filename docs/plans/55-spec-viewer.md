# Plan 55 — Spec Viewer: spectra, photometry, and what is measured from them

**Status: planned on branch `1_4_3`** (from `main` at `ced7bb4d`, tag `v1.4.2`, verified equal to
`origin/main` after a fetch). D1–D16 are decided: D14–D16 by the person, D1–D13 as recommended ("looks good, proceed",
2026-11-04). D17 is decided: NED, like every outside service, through Verbinal's own client and tool. Tier
0 is done, but for a second compute image's check.

History:
- **2026-11-04, first pass.** The plan was written.
- **2026-11-04, second pass.** The person asked what Python Verbinal has, then gave a new direction (quoted
  below). The plan was reviewed against it; see "Review of this plan (second pass)".
  - Analyses run on Remote Compute only. Nothing depends on another app.
  - The compute environment is verified before it is trusted.
  - Without a CANFAR account, a native Swift subset works on this Mac.
- **2026-11-04, D16 decided.** Suggest images, let the person choose their own, show what is missing, and
  install it when the person ticks the option, in one clear workflow: see "Getting ready for analyses".
- **2026-11-04, D14 and D15 decided.** One Spec Viewer tile. A signed-out person sees the one quiet line,
  option (a).
- **2026-11-04, fourth pass.** D17 decided, plus two principles: Verbinal encloses every outside call and
  every pipeline, and long pipelines run as the app's headless jobs, whose results it collects. See
  "Everything through Verbinal, and jobs for pipelines".
- **2026-11-04, D1–D13 accepted as recommended.** D9's reference stars are still to be named by the
  person.
- **2026-11-04, fifth pass: the person's look at the viewer.** Marks were missing from the overview, it
  had no window to draw, marks could not be looked for, zoom had no buttons, gestures were hidden, and
  there was no export. Built, and judged by Norman's principles and Nielsen's heuristics (NN/g), as the
  person asked: see "Working the viewer (fifth pass)". Projects (1.3) follow, kept on the Mac when the
  person has no CANFAR storage.
- **2026-11-08, 1.3 projects built.** See tier 1.3 under "Steps" for what was built and what changed from
  the design.

The person (2026-11-04):
- "let's plan new work on spectrum and photometry feature … Spec Viewer app in the landing page; we need to
  plan the work around simplifying workflow to generate photometry, spectrum and related analysis; consider
  to think as an astronomer researcher, check this project with posters … the idea is to really simplify
  that process, make it gui alike, with smart hints and guidance if user needed, fully 100% AI agent
  accessible, with annotation marks as well, dynamic charts and robust outstanding ui/ux there a must; ETC
  SOLID DRY and Orthogonality, and other relevant principles from Progmatic programmer is a must; detailed
  plan first"
- "we need to use remote compute for analysis, but it should be seamlessly as separate tools within that
  new feature"
- "priorities to store data in the VO space unless user direct to keep work within local machine (user
  accomodation is a priority here)"
- "do not worry about other projects, focus on running anapysis in remote compute only, consider to have a
  remote compute env verification (whether the Python env has everything for our work) however, we need to
  keep something for local machine if user does not havea canfar account, we can have 1) separate tile for
  canfar users and lock untill user logs in, 2) inside the Spec app hide remote compute heavy functionality
  but keep something that we can do locally using native swift code based on the Python libraries ... re
  consider this part please and review plans"
- On D16: "we need to suggest available image for work, but user can select theirs, in this case we need to
  show missed packages/readiness for analysis, we can install misssed ones if user check this option, it
  should be a nice clear workflow"
- On D14 and D15: "D14 one tile, and D15, option a"
- On D17: "api calls to any external resources should happened via verbinal tools always when the app works
  for development you can use it for testing but the app should enclose everything to run it and its
  pipelines; do not forget that app can run jobs and collect results ...."

Words used here:
- **Spec Viewer:** the new area (`Verbinal/SpecViewer/`) and its Home tile.
- **Project:** one piece of analysis work. It holds its sources, marks, apertures, runs and products in one
  folder, in the person's CANFAR storage by default.
- **Source:** a spectrum, an image or series of images, or a photometry table that a project uses. It is
  known by its file identity (`vos:`, `caom:`, or a path; `FileOrigins`).
- **Analysis:** one of Verbinal's own measurements. Each one is a tool on screen and a tool for an assistant.
  Each analysis has exactly one engine:
  - **CANFAR analysis:** a Python **recipe** that ships with Verbinal, is versioned and readable, and runs on
    Remote Compute next to the data. These are the heavy, authoritative and batch analyses.
  - **Native analysis:** Swift in VerbinalKit, running on this Mac. It is a faithful port of a function of
    astropy, specutils or photutils, held to it by golden tests. It is instant, works without an account,
    and stays live while the person drags.
- **Run:** one analysis applied to its inputs. It records its parameters, result, products, engine, who
  asked for it and why.
- **Product:** a file that a run writes: a table, a normalized or model spectrum, a figure.
- **Environment check:** the verification that the person's compute image and their account's Python on
  CANFAR have what the recipes need, and that those recipes compute the right numbers there.
- **Suggestion:** a next step that the viewer proposes from the state of the data, with its reason. It is
  not a UI hint (plan 27), which points at a control, but a suggestion can use one to show where its
  control is.
- **Mark:** an annotation kept with a file, as today. Spectra get their own space for marks.
- **Aperture:** a photometry measurement region: a centre, a radius and a background annulus. It is drawn
  with the same geometry as marks, but it is not a mark.

## What the review found

1. **A spectrum can be shown, but nothing can be measured from it.**
   - The FITS viewer plots a table HDU's spectrum (`FITSTableContentView`, `FITSSpectrum`) with Swift Charts.
     It bins to 4,000 points before drawing, and offers Export Figure. There is no zoom, cursor readout,
     unit choice, line list, redshift or marks.
   - The Cube Viewer's spectrum panel (`CubeSpectrumView`) is a `Path` through one spaxel, with a channel
     marker. `get_cube_channel_profile` gives an assistant binned means. There is no region extraction and
     no way to send the spectrum anywhere.
   - `FITSSpectrum.read` reads binary tables only. A spectrum stored as a 1D image with a linear or
     log-linear wavelength WCS, or as an image whose rows are wavelength, flux and error, is not read as a
     spectrum. **Step 0.1 checks real DAO and ESPaDOnS products from CADC**, rather than assuming.
2. **Photometry has no home at all.** No code does aperture photometry, zero points, light curves or SEDs.
3. **The two research workflows that cover this hand the science to hand-written code.**
   - In `dao-espadons-spectroscopy`, 3 of 9 steps are `run_code`: normalize, measure RVs and EWs, compare
     epochs.
   - In `variable-star-photometry`, 3 of 10 steps are `run_code`: write the photometry code, measure each
     epoch, search for variability.
4. **Each analysis would be new code every time.** `run_code` runs any code an assistant writes. The person
   cannot easily check that code, and nothing records it as a reusable measurement. The channel is a file
   drop on `/arc`: polled every 5 s, a cold session takes minutes, and the result is stdout of at most 1 MB.
   That is fine for a measurement that matters, but too slow for anything that should follow the mouse.
5. **Verbinal has no Python on the Mac, and will not get one.**
   - Python exists only in the compute images on CANFAR.
   - Image Discovery already records each image's interpreter and packages (`ImageManifest.pythonPackages`).
     But the manifest is of the *image*: it cannot see the account's own `~/.local` packages on `/arc`,
     which shadow the image's.
   - `clear_user_site` already exists, because a `pip install --user` that bumped numpy across a major
     version broke later jobs.
6. **Spectral units are converted in three places:**
   - `Search/Helpers/SpectralConverter.swift`;
   - `VerbinalKit/Cube/CubeWCS.swift`;
   - `FITSSpectrum` (LOGLAM).

   There are no flux units at all.
7. **Marks have no place on a spectrum.** Their spaces are `imagePixel`, `sky` and `data`, and their kinds
   are circle, rect, callout and text.
8. **Results go to the Mac first.** `ResultDestination` sends a result to storage only when the person chose
   that. The person now wants analysis work in CANFAR storage first.
9. **Swift Charts is the wrong engine for an interactive spectrum.** It makes a mark per point, and binning
   before zooming hides narrow lines. This is the same trap as the SwiftUI List at 10k rows.
10. **Legal lists no third-party code.** The native ports (BSD-3-Clause: astropy, specutils, photutils) need
    their notices shown.

## Goals

- **G1. From a file to a measured number with nothing to code**, in three clicks.
- **G2. Every number is reproducible.** It is recorded with its engine, its recipe or port and version, its
  parameters, its inputs (by identity and checksum) and the environment. It can be copied as Python.
- **G3. Real analysis runs on Remote Compute, next to the data, as separate named tools.** The person never
  meets `run_code` unless they ask to see the code.
- **G4. The compute environment is verified before it is trusted.** Packages, where they came from, and a
  known-answer test of the numbers. When something is missing, the person is told what and offered the fix.
- **G5. Spec Viewer is for everyone.** Without a CANFAR account, the person can view, annotate, and measure
  with the native analyses. What needs CANFAR stays out of their way until they sign in.
- **G6. Work is kept in the person's CANFAR storage by default,** and on this Mac only when they choose or
  have no account.
- **G7. Whatever the person can do, an assistant can do**, through the same code. The parity guardrails
  hold.
- **G8. Guidance when it is wanted, silence when it is not.**
- **G9. A plot that is a pleasure to use:**
  - instant at a million points;
  - linked panels, lines, marks and units;
  - live measurements while dragging;
  - light and dark figures;
  - VoiceOver and audio graphs.

**Not in 1.4.3:**
- reduction from raw frames;
- PSF and forward-model photometry (8FYXLW);
- photometric redshifts (L8WEQ3);
- full SED modelling (WXZLEG);
- telluric correction (MNGQUJ);
- iOS (D10).

## Who can do what

| | No CANFAR account | Signed in, compute not ready | Signed in, compute verified |
|---|---|---|---|
| Open, view, units, z, line lists, marks, figures | yes | yes | yes |
| Native analyses (on this Mac) | yes | yes | yes |
| CANFAR analyses | hidden; one quiet line: "More analyses run on CANFAR — Sign in" (D15) | listed, each saying what it needs: "Choose a compute image", "Verify the environment", "Needs photutils ≥ 2.0" | yes |
| Where a new project goes | this Mac, said so | CANFAR storage (or the Mac, by choice) | CANFAR storage (or the Mac, by choice) |
| Collecting SED photometry (VizieR catalogues: public) | yes | yes | yes |

**Option 1 or option 2 (D14).** The person asked which of these fits, and chose option 2.

- **Option 1: a second tile, locked until sign-in.** For example *Spec Analysis*, beside an open *Spec
  Viewer*.
  - It says clearly what needs an account, as Portal, Storage and Remote Compute already do.
  - But it splits one task in two places. A person looking at a line who wants a better measurement has to
    leave the screen they are on.
  - It also duplicates navigation, state and the tool map.
- **Option 2 (chosen): one tile, open to everyone, with CANFAR analyses hidden until they can run.**
  - This is how the FITS and Cube viewers already work: open to all, with only the account's own screens
    locked (plan 49 took the same line on iOS).
  - The task stays in one place. Signing in widens the Analyses list where the person already is, and their
    project, marks and native results carry on.
  - The account's compute still has its own locked tile, Remote Compute, which is where its sessions and
    runs are managed.

Within option 2, "hide" is taken literally for the person:
- **The person** sees no locked rows, only the one quiet line at the end of the Analyses list (D15, chosen:
  option a).
- **An assistant** still sees every analysis, with `available: false` and the reason (`signIn`,
  `computeNotSetUp`, `environment`). It can tell the person what signing in would let them do; hiding them
  would leave it guessing (G7).

## Thinking as the astronomer: the six questions

| # | The question | Without an account (native) | Signed in (CANFAR) |
|---|---|---|---|
| Q1 | "What is this galaxy's or QSO's redshift?" | *Find lines*, then *Redshift from lines*: z ± σ, the matched lines as marks, and alternatives with their scores. A z slider to check by eye | *Template redshift*: cross-correlation against a template library, giving z ± σ and the correlation peak |
| Q2 | "What is the EW of Li 6708? The flux of Hα?" | Drag a band. *Line measures* show flux, EW, centroid, FWHM and S/N **live while dragging**. *Gaussian fit* (1 component) gives values ± σ from the covariance | *Fit line profile*: 1–3 Gaussian or Voigt components with Monte Carlo σ, χ²ᵣ and residuals; it starts from the native fit |
| Q3 | "Does this star's RV change?" | — (needs barycentric correction and many epochs) | *Radial velocity*: CCF against a template or epoch 1 with barycentric correction, then the RV-against-time chart; *Periodogram* is native |
| Q4 | "Is this star variable?" | *Aperture photometry* on one image (exact overlap, annulus background, CCD-equation σ). *Periodogram* of a light curve the person brings | *Light curve from images*: WCS-aligned, ensemble-differential photometry over a series, next to the data; then the native *Periodogram* and phase fold |
| Q5 | "What is this source's SED?" | *Collect photometry* (VizieR catalogues: Gaia, 2MASS, AllWISE, GALEX, Pan-STARRS, SDSS), plotted as νFν; *Blackbody fit* (1 component) | *Fit SED*: two components, a modified blackbody, a power law plus blackbody, with Monte Carlo σ |
| Q6 | "What is the spectrum of this region of my cube?" | *Send spectrum to Spec Viewer* (sum or mean over a box or circle mark), then the native line measures | *Fit line profile* on it |

Each question is a guide-rail task and a workflow (tier 4). The steps that need CANFAR say so and offer
signing in.

## The design

### The place

```
┌ Project ▾ │ + Source │ λ Å▾  F Fλ▾ │ z 0.02340 ◀━━●━━▶ │ Lines ▾ │ Guide ◐ │ CANFAR ● verified │ Export ▾ ┐
├──────────────┬──────────────────────────────────────────────────────┬───────────────────────────────┤
│ SOURCES      │  Main plot: spectrum, ±σ band, orders, mask,         │ ANALYSES                      │
│ ▾ HD 12345   │  continuum/model, line list at (1+z), marks          │  On this Mac                  │
│   2019-03-01 │                                                      │   Line measures      ← live   │
│   2021-07-12 │  ─────────────────────────────────────────────────── │   Gaussian fit                │
│ ▸ Images (12)│  Residuals (after a fit), linked x                   │   Quick continuum             │
│ ▸ Photometry │  ─────────────────────────────────────────────────── │   Find lines · Redshift       │
│              │  Overview strip: whole range, brush to zoom          │  On CANFAR                    │
│ SUGGESTIONS  │                                                      │   Fit line profile    ▸       │
│ • Normalize  │  cursor: 6563.12 Å · 1.82e-15 · S/N 41 · −12 km/s Hα │   Radial velocity · …         │
│              │                                                      │ PARAMETERS · RESULT ± σ       │
├──────────────┴──────────────────────────────────────────────────────┴───────────────────────────────┤
│ RUNS: analysis · engine · source · value ± σ · when · who (you/assistant) · status · products ↗     │
└─────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

- **One area, three modes chosen by the source:** *Spectrum*; *Photometry* (the image pane with
  apertures, and the light curve); *SED*. One plot engine draws every kind of series.
- **Every control is `.pointable("spec.…")`,** so `point_at_ui`, `show_ui_hints`, tours and the AX tests all
  reach it.
- **The CANFAR chip** shows the state of the compute session and of the environment check: *sign in*,
  *choose an image*, *not verified*, *starting*, *verified*, *needs attention*. It opens the environment
  report. Opening Spec Viewer never starts a session (D13).

### The plot engine (dynamic charts)

- **The renderer.**
  - A SwiftUI `Canvas`, not Swift Charts. Each series builds a min/max pyramid once. Each redraw takes the
    min and max of each pixel column's visible stretch, so extrema and narrow lines survive at every zoom.
  - The same renderer draws the screen and figures (`ImageRenderer` for PNG and PDF).
  - Spike 0.4 proves it at 10⁶ points.
- **Interactions:**
  - scroll or pinch zooms x, ⌥ zooms y, drag pans, a box zooms;
  - double-click fits, ⌘0 resets;
  - dragging along the x axis selects a *band*, which offers *Line measures* (live), *Gaussian fit*,
    *Continuum window*, *Exclude*, *Add mark*, *Zoom*, and, when signed in, *Fit line profile on CANFAR*;
  - a crosshair reads λ, flux, local S/N, and the velocity from the nearest listed line.
- **Live measures.**
  - While a band is dragged, the native line measures recompute on each frame, debounced to the frame
    (feedback: debounce heavy ops). The result card follows the band.
  - Letting go records a run.
  - Each measure is a few O(n) passes over the band, so it costs nothing at frame rate.
- **Linked panels:** the overview strip with its brush, the main plot, residuals after a fit, and the CCF, RV
  and phase charts. Their x ranges and selections are linked. Selecting a run highlights its window
  (VPGBBE).
- **Overlays:** the ±σ band (with the plan 21 D4 note), the mask, echelle orders, continuum, model and
  residuals, the line list at (1+z) with labels that never overlap, and other epochs overlaid or stacked.
- **Units are a display choice and never change the data:**
  - x in Å, nm, µm, Hz, GHz, cm⁻¹, or velocity (radio, optical or relativistic), in air or vacuum;
  - y in Fλ, Fν, νFν, Jy or AB mag.
- **Light curves:** time as MJD, BJD_TDB or calendar dates, with the magnitude axis inverted; error bars,
  colour by band, and a live phase-fold slider.
- **SED:** log-log axes, points by catalogue, upper limits as arrows, and model curves.
- **Accessibility:** an `AXChartDescriptor` (audio graph), a VoiceOver summary, keyboard moves between lines
  and points, and a palette safe for colour-blind people, in both themes.

### Analyses: one catalogue, two engines

**One descriptor.** `AnalysisDescriptor` is one Swift value per analysis, with:
- `id`, `version`, title and summary;
- `engine: .native | .canfar`;
- inputs and typed parameters (with units, ranges and defaults);
- outputs (values with unit and σ, series, products);
- what it needs (for CANFAR: packages and minimum versions);
- its usual time;
- for a native analysis, the library function it ports (`basedOn: "specutils.analysis.equivalent_width"`).

**From that one value come:**
- the Inspector's form;
- the MCP tool's name, schema and description;
- the dispatch (a Swift function, or a Python recipe name);
- the provenance record;
- the manual's table of analyses, generated and held by a test.

A new analysis is one value plus its function or its recipe. No `switch` is edited (open/closed).

**One engine per analysis: nothing is implemented twice.** When a quick and a full method both exist, they
are two analyses with different names and methods. Native *Gaussian fit* (1 component, covariance σ) and
CANFAR *Fit line profile* (1–3 Gaussian or Voigt components, Monte Carlo σ) are separate, and the second
can start from the first's result. Every run records its engine and method, so two numbers never pass for
the same measurement.

**`AnalysisRunner` is the one front.** It dispatches by the descriptor's engine:
- **`NativeEngine`:** VerbinalKit functions, run off the main actor, with no network.
- **`CanfarEngine`:** recipes through `RemoteComputeService.submit`, the one compute channel.
- **`FixtureEngine`:** for tests.

The viewer only knows `AnalysisRunner` (orthogonality). Results, the runs table, marks and provenance are
the same whichever engine ran.

#### Native analyses (Swift, in VerbinalKit, on this Mac, for everyone)

The code lives in `shared/VerbinalKit/Sources/VerbinalKit/SpecAnalysis/`: pure functions on arrays, using
Accelerate (vDSP and LAPACK least squares). They are tested in VerbinalKit without an app host.

| Native analysis | Ports (BSD-3-Clause) | Gives |
|---|---|---|
| Smooth: box, Gaussian, median | `specutils.manipulation` `box_smooth`, `gaussian_smooth`, `median_smooth` | a smoothed spectrum (previewed live; a product when kept) |
| Resample: flux-conserving, linear | `specutils.manipulation` `FluxConservingResampler`, `LinearInterpolatedResampler` | spectra on a common grid |
| Line measures in a band: flux, EW, centroid, FWHM, Gaussian σ width, S/N, DER_SNR | `specutils.analysis` `line_flux`, `equivalent_width`, `centroid`, `fwhm`, `gaussian_sigma_width`, `snr`, `snr_derived` | each value with its propagated σ, **live** |
| Gaussian fit, 1 component, on a local linear continuum | `astropy.modeling` `Gaussian1D` with a Levenberg–Marquardt fitter | centre, σ, amplitude, flux ± σ (covariance), residuals |
| Quick continuum: polynomial or Chebyshev with iterative σ-clipping | `astropy.stats.sigma_clip` and `astropy.modeling` fitting | continuum, normalized spectrum |
| Find lines: threshold | `specutils.fitting.find_lines_threshold` | candidates (emission and absorption) |
| Redshift from lines | our own scoring of candidates against the line list over a z grid | z ± σ, matched lines, alternatives |
| σ-clipped statistics | `astropy.stats.sigma_clipped_stats` | used by the rest |
| Aperture photometry: circular aperture plus annulus, exact overlap | `photutils.aperture` (`CircularAperture`, `CircularAnnulus`, `aperture_photometry` `method="exact"`, `ApertureStats`) | sum, background, net, σ from the CCD equation (`GAIN` and `RDNOISE` from the header), flags |
| Centroid: centre of mass, 2D Gaussian | `photutils.centroids` `centroid_com`, `centroid_2dg` | snaps an aperture to its star |
| Radial profile and FWHM | `photutils.profiles.RadialProfile` | suggests aperture radii |
| Periodogram: Lomb–Scargle, Baluev false-alarm probability | `astropy.timeseries.LombScargle` (standard method) | power and best periods; the phase fold is live |
| Blackbody fit, 1 component | `astropy.modeling.physical_models.BlackBody` | T and scale ± σ |
| Cube region spectrum: sum or mean in a mark | — (the data is in memory) | a spectrum, axis from `CubeWCS` |

**Held to the libraries by golden tests.**
- `scripts/spec-golden/make_golden.py` runs the real Python functions, at pinned versions, on fixed inputs
  (synthetic, plus small real fixtures from 0.1). It writes their outputs as JSON to
  `shared/VerbinalKit/Tests/VerbinalKitTests/Fixtures/SpecGolden/`.
- The Swift tests must match within a stated tolerance: 1e-9 relative for integrals, 1e-4 for fits.
- The CI Python job regenerates the fixtures and fails when a library release changes an answer (D9). The
  person learns of library drift instead of shipping it.
- **Copy as Python** for a native run gives the equivalent library call with the same parameters. The
  golden tests are what make that equivalence true.

**Licence.**
- Each ported file names its source function and the library's copyright.
- Legal gains *Acknowledgements* with the BSD-3-Clause notices of astropy, specutils and photutils, and the
  manual says the same.

#### CANFAR analyses (Python recipes on Remote Compute)

| Analysis (tool) | What it does | Returns | From the posters |
|---|---|---|---|
| Normalize continuum (`spec_normalize_continuum`) | Iterative σ-clipped spline or running median; leaves out found lines and the person's bands; merges echelle orders | continuum, normalized spectrum (FITS) | QWVPDJ, HTF7EV |
| Template redshift (`spec_template_redshift`) | Cross-correlation against a template library kept on CANFAR | z ± σ, peak, alternatives | H3RAWD |
| Fit line profile (`spec_fit_line_profile`) | 1–3 Gaussian or Voigt components, Monte Carlo σ | parameters ± σ, χ²ᵣ, residuals | UULBVK |
| Radial velocity (`spec_radial_velocity`) | CCF against a template or epoch, with barycentric correction (astropy `radial_velocity_correction`) | RV ± σ for each epoch, CCFs | — |
| Stack epochs (`spec_stack_epochs`) | Common grid, combine or compare many files | stack, residuals | — |
| Detect sources (`phot_detect_sources`) | `DAOStarFinder` or segmentation on full images | sources, FWHM | — |
| Light curve from images (`phot_light_curve`) | WCS-aligned, ensemble-differential aperture photometry over a series, next to the data; a job when the series is long | light curve (ECSV), quality, check-star rms | D3GNAM |
| Calibrate zero point (`phot_calibrate`) | Cross-match with a reference catalogue (D6) | ZP ± σ, matched stars | — |
| Fit SED (`sed_fit`) | Two blackbodies, a modified blackbody, power law plus blackbody, Monte Carlo σ | parameters ± σ, model | WXZLEG |
| Check the environment (`verify_compute_env`) | See "Verifying the compute environment" | the report | — |

**The Python package `verbinal_analysis`.**
- It ships as a folder resource. Its `requirements.json` is the one list of packages and minimum versions,
  read by both the app and the session (DRY).
- Each recipe is `run(inputs, workdir) -> envelope`:

  ```json
  { "analysis": "spec_fit_line_profile", "version": "1.0.0", "status": "ok",
    "values": { "flux": { "value": 3.1e-15, "sigma": 0.2e-15, "unit": "erg / (s cm2)" } },
    "series": { "model": { "x": [], "y": [] } },
    "products": ["products/HD12345_2019-03-01_Halpha_profile.ecsv"],
    "warnings": [ { "code": "noErrorColumn", "text": "…" } ],
    "env": { "python": "3.12.4", "numpy": "2.1.0", "astropy": "7.1", "specutils": "2.0", "photutils": "2.2" },
    "timing": { "seconds": 1.8 } }
  ```

- A recipe checks its inputs and answers `invalidInput`, saying which input and why. The person never reads
  a traceback; the full log is behind **Details**.

**A run on CANFAR:**
1. **Ready?** The person is signed in, a compute image is chosen, the session is ready or starting, and the
   environment check holds for this analysis (next section).
2. **The package.**
   - It is deployed at `~/.verbinal/analysis/<version>/`, once per version.
   - At import, the package checks its own files against its manifest. A mismatch (someone edited a file in
     their home) answers `packageChanged`, and the app redeploys. It is never used silently.
3. **Inputs, without moving data:**
   - a `vos:` source is read in place;
   - a `caom:` source is fetched by the session into the project's `cache/`, content-addressed;
   - a source in a project on the Mac is staged for the run (D4).
4. **The request.** `runs/<runId>/run.json` goes into the project folder. The code sent is a three-line stub
   that calls the package.
5. **The result.**
   - The envelope comes back on stdout (≤ 1 MB, so series are binned).
   - Products are written into `products/` on `/arc` atomically: written beside, then renamed on the same
     filesystem.
   - Runs are append-only, so a session reaped in the middle and a request run twice are both harmless
     (the compute image spec warns that both can happen).
6. **Cache.** The key is a hash of the analysis id, version, parameters and input checksums. The same key
   gives the earlier result at once. **Run again** forces a new run.

**`RemoteComputeService` keeps its role:**
- `ComputeRun` gains `purpose: .analysis(id, project, runId)`, so Remote Compute's list names the analysis,
  not code.
- Adaptive polling (1 s for 30 s, then 5 s) while someone waits on an analysis, once spike 0.4 has measured
  the cost.

**Permissions use the kinds that exist; no new `ChangeKind`:**
- A CANFAR analysis by an assistant is `allocationSessions` + `addToStorage`. As a job, it is
  `allocationBatch` + `addToStorage`, and is started only when the person directs it.
- A native analysis's run record is `notesAndSaved` (project on the Mac) or `addToStorage` (project in
  storage).
- Installing missing packages adds files only to Verbinal's own folder (see "Getting ready for
  analyses"), so it is `addToStorage`. An assistant's install applies only when the person has ticked
  *Install what's missing*; otherwise it waits for them.
- Removing runs or products is `removeAssistantMade` or `removeFromStorage`.
- D12 offers a separate kind for analyses instead.

**Cost is stated.** "Starts your compute session (image X, 2 cores, 4 GB) — about 1–2 min" is said before a
run that needs a session. Every run shows its time.

### Verifying the compute environment

What the CANFAR analyses need is known in one place, `requirements.json`. The check proves the person's
environment meets it **and computes correctly**, in three layers, from cheapest to most certain.

1. **The image manifest (on the Mac, no session).**
   - Image Discovery's cached manifest of the chosen image gives `python3`'s version and packages. These are
     compared with the requirements.
   - It answers early, before any session starts: "This image has no photutils."
   - It is stale when the manifest is, and blind to the account's `~/.local`.
2. **The live check (`env.check`, on the session).** It reports, for `python3` *as the watcher runs it*:
   - the interpreter's path and version;
   - for each requirement: whether it imports, its version (`importlib.metadata`), and **where it came
     from**: the image, Verbinal's package folder, or the account's `~/.local`. A user-site package that
     shadows the image's is called out;
   - whether numpy's linear algebra works (a small solve);
   - whether the project folder and `cache/` can be written;
   - whether CADC files can be fetched (proxy certificate present, a `HEAD` on a known data URL);
   - scratch space, and cores and RAM against the request;
   - the deployed package's checksum.
3. **The known-answer test (on the session).** Each recipe runs on a tiny bundled input and must give the
   expected values.
   - These are the golden fixtures that hold the native ports: one set of truths for both engines (DRY).
   - It catches what imports cannot, such as a numpy-2 ABI break in an old scipy that only fails when called.

**The report.** `ComputeEnvReport` has:
- `verifiedAt`;
- the image and its content hash;
- fingerprints of the account's user site and of Verbinal's package folder for the image (the modification
  times of `~/.local/lib/python3.*/site-packages` and `~/.verbinal/analysis/packages/<image>/`, read from
  the Mac through VOSpace, with no session needed);
- the recipe package version;
- the requirements, each `ok`, `missing`, `tooOld`, `broken` or `shadowed`, with what was found;
- the analyses ready, and those blocked with why.

It is kept on the Mac: a device-only store, declared in the guardrail.

**When it runs:**
- The first CANFAR analysis on a session that has no valid report runs the live check and the known-answer
  test first, in the same request. There is no extra cold start: the person asked for an analysis and gets
  its check with it.
- **Verify now**, in Settings ▸ AI Compute, on the CANFAR chip, and as `verify_compute_env`.
- **It is marked stale, never silently trusted,** when:
  - the image changes;
  - Verbinal updates the recipe package;
  - the user-site fingerprint changes;
  - a run fails with an import or ABI error.

**What the person sees:**
- **In Settings ▸ AI Compute, an *Analyses* row:**
  - "✓ Ready for Spec Viewer analyses — verified 10:42 on image X";
  - or "⚠ 2 analyses blocked: photutils is missing".
- **In Spec Viewer:**
  - the CANFAR chip shows the same state;
  - a blocked analysis says what it needs, in one line.
- **Every fix goes through one workflow,** *Get Ready for Analyses* (next section). A shadowing package in
  `~/.local` is explained there, with the existing `clear_user_site` offered (destructive; it waits).

**For assistants:** `verify_compute_env` (it runs the check) and `get_compute_env` (it reads the last
report). `get_compute_state` gains `analyses: ready | blocked(why) | unverified`.

### Getting ready for analyses (D16, decided 2026-11-04)

One sheet, **Get Ready for Analyses**. It opens from:
- the CANFAR chip;
- a blocked analysis's *What's needed*;
- Settings ▸ AI Compute ▸ Analyses.

It has three numbered steps, all on one page, so the person sees the whole path at once:

```
┌ Get Ready for Analyses ───────────────────────────────────────────────────────────┐
│ 1  IMAGE                                                                          │
│    ● astro-analysis:2026.10      Recommended · has everything                     │
│    ○ scipy-notebook:1.8          missing photutils                                │
│    ○ myimage:dev (yours, now)    missing specutils, photutils · astropy too old   │
│    ○ survey-tools:3.2            not looked inside yet — Look inside (~2 min)     │
│      Choose another image…                                                        │
│                                                                                   │
│ 2  READINESS · myimage:dev                       from the image's package list    │
│    numpy 2.1 ✓   scipy 1.14 ✓   astropy 6.0 ⚠ needs ≥ 6.1                         │
│    specutils ✗   photutils ✗                                                      │
│    Analyses: 3 of 9 ready. Fit line profile, Template redshift, Normalize          │
│    continuum need specutils; Detect sources, Light curve need photutils           │
│    The analyses on this Mac need none of this.                                    │
│                                                                                   │
│    ☐ Install what's missing, for Verbinal's analyses only                         │
│        astropy>=6.1  specutils>=2.0  photutils>=2.0 · keeps the image's own       │
│        numpy and scipy · into ~/.verbinal/analysis/packages/… · Show command      │
│                                                                                   │
│ 3  [ Get Ready ]   Starts your compute session (myimage:dev, 2 cores, 4 GB)       │
│    ✓ Session ready   ✓ Installed 3 packages   ✓ Checked   ✓ Tested 9 of 9         │
│    Ready — verified 10:42                                                         │
└───────────────────────────────────────────────────────────────────────────────────┘
```

**Step 1 — Verbinal suggests; the person chooses.**
- **Candidates** come from Image Discovery: images whose cached package lists meet `requirements.json`
  (the same logic as `find_images_with_packages`). They are ranked as follows:
  - everything present;
  - then the fewest missing;
  - then newer versions of what is needed;
  - then the images the person has used.

  The first is marked *Recommended*.
- **The person's current image is always listed**, labelled *yours, now*, ready or not. Their choice is
  respected, and the sheet shows what that choice means.
- **Choose another image…** opens the existing image picker.
- **The choice is the same setting as in Settings ▸ AI Compute.** The sheet is a second face of it, not a
  copy (DRY).
- **An image never looked inside** says *Look inside (~2 min)*. That is Image Discovery's probe, a batch job
  (`allocationBatch`), started by the person.
- **The image is the person's decision** (AGENTS.md). An assistant can read the suggestions and point at
  them, and its proposal of an image waits for the person.

**Step 2 — readiness, before anything runs.**
- **Before the check:**
  - each requirement shows ✓ present, ✗ missing or ⚠ too old, with versions;
  - each analysis is ready, or blocked by the package it names;
  - the source is labelled honestly: "from the image's package list" until a check confirms it.
- **After a check:**
  - the label becomes "checked on the session, 10:42";
  - each package shows where it came from (the image, Verbinal's packages, or `~/.local`), with shadowing
    called out.
- **The native analyses** are said to need none of this, so a person who never gets ready loses nothing on
  the Mac.

**The install option: off until the person ticks it.**
- **Where it installs.** Not into `~/.local`, but into Verbinal's own folder for that image,
  `~/.verbinal/analysis/packages/<image content hash>/`:

  ```
  python3 -m pip install --target <folder> -c <the image's pip freeze> <what is missing>
  ```

  - The constraints keep the image's own packages (numpy, scipy…) exactly as they are.
  - The recipes put that folder first on `sys.path`. Nothing else uses it.
- **Why not `--user`.** It would change every session the person starts with any image of that Python,
  their own work included. That is the breakage `clear_user_site` exists for. Verbinal's folder changes only
  Verbinal's analyses, and removing it undoes the install completely.
- **When the constraints cannot be met** (a package needs a newer numpy than the image has), the sheet says
  so, names the package, and points to the recommended image. It never upgrades the image's own packages.
- **Show command** shows the exact command before it runs. Its output is behind *Details*.
- **The tick is remembered** for that image ("Install what's missing" in Settings ▸ AI Compute ▸ Analyses).
  When it is ticked, an assistant's `install_analysis_packages` applies. When it is not, the install waits
  for the person.
- **Remove Verbinal's packages** is in the readiness view.
  - It removes that folder.
  - It is `removeAssistantMade` when an assistant installed them, otherwise the person's own action.

**Step 3 — Get Ready: one button, a visible checklist.**
- **The steps,** each with its state and time:
  - start or reuse the session;
  - install, when ticked;
  - check the environment (layer 2);
  - test the analyses (layer 3, the known answers);
  - then *Ready*, or exactly what is still missing.
- **One request.** Once the session is up, install, check and test go as a single compute request, with no
  extra round trips. Cancel stops between steps.
- **What a pass leaves.** The result is the `ComputeEnvReport`. The CANFAR chip turns *verified*, and the
  blocked analyses unlock where the person is.
- **Failures say what and why**, with what to do:
  - the session cannot reach PyPI;
  - a package has no wheel for the image's Python;
  - a known answer is wrong (the report names the analysis and the value).

**The same path from an analysis.** Running a CANFAR analysis on an image that is not ready never sends
it. The Inspector says "Needs photutils — Get Ready…", which opens the sheet at step 2.

### Guidance: suggestions, the guide rail, workflows

- **`SpecAdvisor`** is a set of pure rules over the project's state, plus the account and environment
  state. They give suggestions with why, how sure, and an action (an analysis with parameters filled in, or
  a view change). A suggestion can be dismissed for the project. The advisor only reads.
- **Examples, each a table-tested rule:**
  - *No error column.* "σ will be estimated from the continuum's scatter."
  - *A band is selected on a flux that is not normalized.* "Line measures use a local continuum from the
    band's edges; or normalize first."
  - *z is unknown and there are three or more strong lines.* "Redshift from lines."
  - *A saturated absorption goes below zero.* "The zero level may be wrong" (QWVPDJ).
  - *The target's peak is above `SATURATE`.* A warning.
  - *Fewer than three comparison stars.* "Add 5–10 of similar brightness."
  - *Sampling gaps near 1 day.* An aliasing note.
  - *Bands are far apart, or apertures differ.* A caution (UULBVK).
  - *Signed in, and a native Gaussian fit has a χ²ᵣ well above 1.* "Fit line profile on CANFAR (more
    components, Monte Carlo σ)." Suggestions say when a native result is not enough. Without an account
    they never advertise CANFAR, apart from the one quiet line (D15).
- **The guide rail.**
  - **Guide** shows the chosen task's steps (Q1–Q6), ticked from the state, each pointing at its control
    with the plan 27 hints.
  - The tasks *are* workflows. Each step's completion is an advisor predicate named by the step's id.
  - Steps that need CANFAR show "Sign in" when the person is signed out.
- **Workflows.** Rewrite `dao-espadons-spectroscopy` and `variable-star-photometry` to use the new
  analyses, not `run_code`. Add *Measure a spectral line*, *Redshift of a galaxy*, *Light curve of a
  variable*, *Build an SED* and *A line in a cube region*.
- **Assistants.** `get_spec_suggestions` returns the very list the person sees.

### Marks on spectra (annotation)

- **A new space.** `Mark.Anchor.Space.spectral` puts x in the canonical SI unit of its axis and y in the
  source's flux unit. A mark is converted when drawn, so it stays on its feature in every unit.
- **Two new kinds:** `band` (an x range, full height) and `line` (a vertical line with a label). `callout`
  and `text` work as they are.
- **Lines from analyses.** Accepted lines from *Find lines*, *Redshift from lines* or *Template redshift*
  become `line` marks ("Hα 6562.8 → z 0.0234"), with an assistant's in its own ink (CXU8Q3).
- **Bands are also measurement windows.** A run records the extents of the marks it used, so editing a mark
  later never rewrites a past result.
- **One owner of marks, two places.** `MarkStore` keeps owning marks; `MarkPlace` decides where a `MarkSet`
  is kept: the device file (as today, with `MarkSync`) or the project folder.
- **No parallel tool set.** The existing mark tools take `space: "spectral"` and the new kinds.
- **Apertures** are their own model in the project: an anchor in the sky or in pixels, r, r_in, r_out, and
  a role (target, comparison or check). They are drawn with `MarkGeometry` and `MarkProjection`. A mark
  annotates; an aperture measures.

### Where the work is kept: CANFAR storage first

- **A project is a folder.** By default it is `Verbinal-Analysis/<Project name>/` in the person's home (D3).

  ```
  Verbinal-Analysis/HD 12345 RV/
    project.json     sources (identity + checksum), units, z, line list, apertures, settings, revision
    marks/           one MarkSet per source
    runs/<runId>/    run.json (analysis, engine, version, parameters, inputs) · result.json · log.txt
    products/        normalized spectra (FITS), tables (ECSV/FITS), figures (PDF/PNG)
    cache/           inputs fetched for compute (caom:), content-addressed — safe to remove
  ```

- **The Mac keeps a cache** for offline viewing, with offline edits sent up by plan 45's revision and
  field-merge primitives. The engine is shared; the project is not a sync collection. The store guardrail
  gains a third answer: *kept in the person's storage*.
- **Native analyses follow the project's place.** Their runs and products are written into the project
  folder, in storage when the project is in storage.
- **"Keep on this Mac" is the person's choice,** when they create a project or later.
  - CANFAR runs then stage their inputs in `.verbinal/exec/scratch/<runId>/`, removed after (D4).
  - Products come back through `ResultDestination` (a new `analysis` area).
- **Without an account,** projects are kept on the Mac, and the viewer says so once. After signing in, the
  project's menu offers *Move to CANFAR storage…*, never automatically.
- **Moving a project is the person's confirmed, reversible action.** An assistant may propose it; the part
  that removes the old copy always waits.

### Entry points

- **Home:** the *Spec Viewer* tile after Cube Viewer, never locked: "Spectra, photometry & SEDs",
  `chart.xyaxis.line` (D1). Its `navigate_to` key is `specViewer`.
- **FITS viewer:** a table spectrum gets *Open in Spec Viewer*; an image gets *Measure photometry…*, with its
  circle marks offered as apertures.
- **Cube Viewer:** *Send spectrum to Spec Viewer*, for the spaxel or a box or circle mark.
- **Research, Storage and Search results:** *Open in Spec Viewer* for products whose `dataProductType` is
  `spectrum`, and for files.
- **Routing:** `AppState+ViewerRouting` and `choose_viewer` learn `spec`.

### For assistants (100% parity)

The catalogue gets a new category, `spectra`. Its tools live in `Verbinal/SpecViewer/MCP/`.

| Need | Tool | Kind |
|---|---|---|
| Projects and their places | `list_spec_projects` | read |
| What the viewer shows | `get_spec_view` | read |
| A spectrum's values, binned, over a range, in any units | `get_spectrum` | read |
| The plot as shown | `get_spec_image` | read |
| Every analysis, its engine, its schema, and whether it can run now (and why not) | `list_analyses` | read |
| A run, or the runs | `get_analysis_run`, `list_analysis_runs` | read |
| The suggestions the person sees | `get_spec_suggestions` | read |
| Photometry, light curve, SED tables | `get_photometry`, `get_light_curve`, `get_sed` | read |
| The compute environment's report / check it now | `get_compute_env` / `verify_compute_env` | read / write (`allocationSessions`) |
| Open a file, observation, storage path or cube region | `open_spectrum` | live |
| Range, units, z, line list, overlays, panels, guide | `set_spec_view` | live |
| Select a source or run | `select_spec_source` | live |
| Create or change a project; sources; apertures | `create_spec_project`, `update_spec_project` | write |
| Move a project between places | `move_spec_project` | write (the removal waits) |
| Each native analysis | `spec_line_measures`, `spec_gaussian_fit`, `spec_smooth`, `spec_resample`, `spec_quick_continuum`, `spec_find_lines`, `spec_redshift_from_lines`, `phot_apertures`, `phot_centroid`, `phot_radial_profile`, `ts_periodogram`, `sed_blackbody`, `cube_region_spectrum`, generated | write (the run record) |
| Each CANFAR analysis | `spec_normalize_continuum`, `spec_template_redshift`, `spec_fit_line_profile`, `spec_radial_velocity`, `spec_stack_epochs`, `phot_detect_sources`, `phot_light_curve`, `phot_calibrate`, `sed_fit`, generated | write (`allocationSessions`, or `allocationBatch` as a job, + `addToStorage`) |
| Images ranked for analyses, with what each lacks | `suggest_analysis_images` | read |
| Install what is missing into Verbinal's package folder for the image | `install_analysis_packages` | write (`addToStorage`; applies only when the person ticked the option, else waits) |
| Remove Verbinal's packages for an image | `remove_analysis_packages` | write (`removeAssistantMade` when an assistant installed them) |
| Collect SED photometry | `sed_collect` | write (`notesAndSaved`) |
| Marks on spectra | the existing mark tools, `space: "spectral"` | as today |
| Figure, table | `export_spec_figure`, `export_analysis_table` | write |
| Guided tasks | `use_workflow` | as today |

- CANFAR analysis tools take `wait` (as `run_code` does). Native ones answer at once.
- Every analysis tool is generated from its descriptor, so a descriptor without a tool cannot exist.
  `AgentToolCatalogParityTests`, `ToolMapTests` and the parity doc hold it.
- Typed tools beat `run_code` for an assistant: fewer tokens, fewer errors, the same result each time
  (FPG39R, U3X8EN).

## How it is built (Pragmatic principles, applied)

- **DRY. One of each:**
  - one descriptor for the form, the tool, the dispatch, the provenance and the manual;
  - one `requirements.json` for the manifest check, the live check and the install fix;
  - one set of golden truths for the native tests, the recipe tests and the session's known-answer test;
  - one unit model, one spectrum model, one mark store, one renderer;
  - one compute channel, and one revision primitive.
- **Orthogonality:**
  - The viewer does not know engines (`AnalysisRunner`).
  - Engines do not know the UI.
  - The place is a strategy (`ProjectPlace`).
  - Display transforms never change data.
  - The advisor only reads.
  - Account state reaches the area as one value (`SpecAccess`), not as checks scattered through the views.
- **SOLID:**
  - *S:* readers, store, runner, engines, environment checker, advisor and renderer each have one job.
  - *O:* registries of descriptors, readers and line lists.
  - *L:* every engine honours the run contract, and every `SpectrumReading` the reader contract, held by
    shared conformance suites.
  - *I:* `SpectrumReading`, `AnalysisEngine`, `ProjectPlace`, `PlotSeries`, `EnvironmentProbe`.
  - *D:* protocols injected by `AppState`, which grows only through `SpecViewer/MCP/AppState+SpecTools.swift`.
- **One engine per analysis.** The same algorithm is never written twice. A port is pinned to its library
  by golden tests, so it is a faithful copy, not a second version of the truth.
- **Design by contract.** Parameters are checked against their descriptor before a run. Recipes check again,
  and so does the environment report: a blocked analysis is never sent.
- **Tracer bullet through the riskiest path.**
  - Tier 2 ends with: open an `_x1d`, run the environment check, run *Fit line profile* on CANFAR, and see
    the mark, the result and the run record in the project in VOSpace, by hand and through MCP.
  - The native analyses come after it.
- **Prototypes to learn, thrown away.** Spike 0.4: the renderer at 10⁶ points, the compute round trip, a
  `caom:` fetch, and `env.check` on two real images.
- **Don't program by coincidence.** Synthetic truths and calibrated σ (68% within 1σ over 200 draws), plus
  golden parity with the libraries.
- **Reversible.** Append-only runs, explicit removal, movable projects, a removable cache, and installs
  undone with `clear_user_site`.
- **No broken windows.** The 600-line budget, tools in their area, and stores declared.
- **Honest about time and state.** The environment is never assumed: "verified 10:42" or "not verified",
  never a silent pass.

## Steps

**Tier 0 — groundwork (no UI change)**
- 0.1 **Real products.** Fixtures from DAO, ESPaDOnS (CADC), HST `_x1d`, JWST `x1d`, SDSS, a CADC cube, a
  1D-image spectrum and an image of rows.
- 0.2 **Units.** Move `SpectralUnit` and its kin to VerbinalKit, and add `FluxUnit`, air↔vacuum and velocity
  conventions. Switch Search and `CubeWCS` to use them.
- 0.3 **`Spectrum1D` and its readers**, with a conformance suite. The FITS viewer's table plot runs through
  it.
- 0.4 **Spikes**, each with numbers written into this plan:
  - the renderer at 10⁶ points;
  - the round-trip latency at 5 s and 1 s polls;
  - a `vos:` read in place and a `caom:` fetch from the session;
  - an `env.check` prototype on two real CANFAR images, to see what is really in them, user site included.

**Tier 0 — where it stands (2026-11-04)**

- **0.1 Real products (partly done).** Read with the new readers:
  - *HST STIS `_x1d`* (`oezt010e0`): a table, 1,024 points over 5,259–10,250 Å, Fλ, vacuum.
  - *CFHT ESPaDOnS* (`1525350i`, `1573200i`, Upena 1.0 / Libre-ESpRIT 2.12): an **image of rows**, 12
    rows × 213,578 points.
    - `COL1`–`COL12` name the rows, and each card's comment names the variant: normalized or not, each with
      or without the automatic wavelength correction. That makes 4 choices of (wavelength, intensity,
      error).
    - The wavelength is in **nm**, though the file never says so. The 37 echelle orders are concatenated,
      overlapping where the wavelength steps back.
    - The **heliocentric correction is already applied** ("Heliocentric velocity of observer towards
      star : −24.324 km/s"). A radial velocity measured on it must not be corrected again; the reader keeps
      it as `frameCorrection`.
    - **Air or vacuum: the data says air** (checked on screen through `get_spectrum`, 2026-11-04).
      - Betelgeuse's saturated Na D2 core bottoms out at 589.017 nm in both overlapping orders.
      - At the star's +21.9 km/s, D2 would sit at 589.038 nm in air, or at 589.201 nm in vacuum.
      - The 10 km/s left over is the circumstellar shell's slower gas, which forms these cores.
      - The reader keeps saying "not said" until CFHT's Upena documentation confirms it: a wrong medium
        shifts every line identification by about 1.6 Å near 6000 Å.
  - *A JWST MIRI cube, an OMM image, a CFHT image:* correctly no spectrum. Cube regions come in 1.5.
  - **DAO is still to find.** A TAP query for DAO calibrated spectra took longer than 11 minutes on
    `argus`. Find one through Search in the app, or the person names one.
- **0.2 Units (done).** The app builds. Its formatter, unit-switching and guardrail tests pass (98), and
  the kit builds for the iOS simulator.
  - `VerbinalKit/Spectral/`: `PhysicalUnit` (FITS/VO unit strings by their dimensions), `SpectralUnit`
    (+ wavenumber), `PhysicalConstants` (`.codata2018`, `.ccda`), `FluxUnit` (Fλ, Fν, νFν, photons, AB, with
    uncertainties), `Doppler` (radio, optical, relativistic), `AirVacuum` (Morton 2000 / VALD).
  - Search keeps only its formatter, with `.ccda`.
  - `CubeWCS` reads its units through the kit; its readouts are unchanged, held by their tests.
- **0.3 `Spectrum1D` and readers (done in VerbinalKit).**
  - Readers: FITS table (over `FITSSpectrum`), image of rows, 1D image WCS (linear, log, `WAVE-LOG`, IRAF
    `WAT1`), and text (CSV, ECSV, columns).
  - Every reader passes one conformance suite. Real products are tested when `VERBINAL_REAL_SPECTRA` names
    a folder (skipped in CI).
  - The FITS viewer's table plot moves onto `Spectrum1D` in 1.2, drawn by the new renderer, so that one
    plot draws both viewers.
- **0.4a Renderer (passed).**
  - The prototype: a min/max pyramid with a `Canvas` envelope over 10⁶ points, release build.
  - Building the pyramid takes 4.2 ms (+7.8 MB).
  - An envelope over 2,000 columns takes 0.49 ms at full view, 0.05 ms at 10% zoom and 0.01 ms at raw
    points.
  - All 300 three-point lines and the one-point spike are kept.
  - Drawing takes 1.4 ms per frame at @2x, against 17.5 ms for all 10⁶ points as one path.
- **0.4b Round trip (measured 2026-11-04,** warm session on `verbinal-execution:0.0.2`, 4 cores, 8 GB).
  - Submit: 1.2 s (one sessions call plus one storage PUT). The first run of an app launch takes 3.9 s,
    because the folder tree is checked first.
  - Pickup by the watcher: under 1 s.
  - A trivial `print`: 1.8 s, which is Python start with the user site on `/arc`.
  - The result is readable about 2 s after it is written.
  - **A trivial run takes about 4–6 s end to end with 1 s polls.** Importing astropy, specutils and
    photutils adds about 3 s, so a real analysis takes 5–10 s.
  - This confirms the split: anything that follows the mouse is native, and CANFAR batches its steps (Get
    Ready's install, check and test go as one request). Adaptive polling is worth it, since each poll is one
    storage GET of about 0.5 s and a 404 until the result exists.
- **0.4c Data without moving it (passed).**
  - A FITS file in the person's storage was read in place on the session (a WFC3 `_drz`, 6 HDUs, header in
    0.42 s).
  - CADC DataLink was asked from the session (2.1 s), and the ESPaDOnS product fetched with the person's
    proxy certificate: 10.3 MB in 0.78 s (13 MB/s) from `cadc-west-01…/raven/files/cadc:CFHT/1525350i.fits`.
    Its header matches what the Swift reader found.
  - So a `caom:` source never passes through the Mac.
- **0.4d `env.check` prototype on `verbinal-execution:0.0.2` (passed).**
  - Python 3.11.15 in `/opt/venv`: numpy 2.4.6, scipy 1.17.1, astropy 8.0.1, **specutils 2.4.0**,
    **photutils 3.0.0**, matplotlib 3.11.1, astroquery 0.4.11 and pyvo 1.9.1, all loaded from the image.
    lmfit and emcee are absent, so the recipes must not need them.
  - The known answers came out right: EW 2.5066, centroid 6563.000, aperture sum 25132.6, Lomb–Scargle
    period 2.5, and 1 Jy at 5500 Å = 9.9105e-13 erg s⁻¹ cm⁻² Å⁻¹. That last value is the one the Swift
    `FluxUnit` test asserts: native and CANFAR already agree.
  - The proxy certificate is present on the session.
  - The account has user sites for `python3.11`, `python3.12` and `python3.6` in `~/.local/lib`. This is
    the shadowing risk the live check exists to catch, and why D16 installs into Verbinal's own folder.
  - **specutils 2 deprecates `Spectrum1D` for `Spectrum`;** the recipes use `Spectrum`.
  - A second image is still to check, chosen by the person: probes are headless jobs, which the person's
    rule reserves for them to direct.
- **Blocker, resolved the same day.** Xcode 27.2 needs its Metal Toolchain downloaded (`xcodebuild
  -downloadComponent metaltoolchain`) before the app builds at all. The person downloaded it, and the Debug
  build is back where the `verbinal-canfar` MCP config points.

**Tier 1 — the viewer**
- 1.1 `AppMode.specViewer`, the tile (never locked), `navigate_to`, routing, `describe_app`, `list_apps`.
- 1.2 `SpecViewerModel` and its views: sources, plot, overview, cursor, units, z, line lists (D7), error
  band, orders, mask.
  - Done 2026-11-05: z and line lists (four curated lists in the kit, vacuum wavelengths checked against the
    quoted air ones; drawn in the spectrum's air or vacuum; the cursor's velocity from the nearest line; a
    listed line kept as a mark; on figures; `list_line_lists` and `set_spec_view`). The mask moves to 2.6,
    with the analyses that honour it: until then it would show and do nothing.
- 1.3 Projects: the model and `SpecProjectStore` with `ProjectPlace`; the cache with revision; the third
  store answer; `SpecAccess` (account, compute and environment states into one value).
  - Built 2026-11-08: `SpecProject` and `project.json` (revision and device, plan 45's field merge with
    sources merged by id); `ProjectPlace` with `StorageProjectPlace` (`Verbinal-Analysis/<name>/`, through
    the storage sync's remote) and `MacProjectPlace`. `SpecProjectStore`:
    - storage first; this Mac when signed out, without storage or by choice, said once;
    - the storage project cached here, opened offline, edits sent with the next save;
    - saved 0.8 s after the edits settle.
  - Each source is found where it is (`vos:` from storage, `caom:` from Research, the person's own file by
    its bookmark). One this Mac lacks stays in the project as *Not on this Mac*.
  - The project bar, the menu (also on the empty viewer, which before offered no way to a project), New
    Project…, and **Copy to CANFAR Storage…** with **Remove the Copy on This Mac…**: the design's move, as
    two confirmed steps, the removal only of a copy storage has.
  - Tools: `list_spec_projects`, `open_spec_project`, `close_spec_project` (live); `create_spec_project`
    (its kind by its place), `copy_spec_project_to_storage`, `remove_spec_project_from_mac` (proposals).
  - The store guardrail's third answer: `keptInPlace` (`project.json`).
  - **Changed from the design, and why:**
    - Marks are not copied into a `marks/` folder. They stay with each file in `MarkStore`, by the identity
      every device shares: one owner of marks, so a file shows the same marks in every project and in none.
    - A source's checksum joins with the runs' provenance (2.3), where it is first used.
    - `SpecAccess`: its storage part is `SpecProjectStore.Storage`. Compute and the environment join it in
      2.4, where they are first needed.
  - Live check left: a project in the person's storage needs their word before Verbinal writes there.
- 1.4 Marks on spectra and `MarkPlace`.
- 1.5 Entry points.
  - Built 2026-11-08: Storage (Open, Open In, Open in Spec Viewer), and Search's Open in Spec Viewer, which
    finds the spectrum among a plane's files by their headers, read at CADC by ranges. Also
    `open_spectrum` `file`, `open_vospace_file` `viewer`, and `find_spectrum_files`. See "Tier 1.5: opening
    spectra from Storage and Search".
  - Built 2026-11-08: a cube's circle or box sends its region's mean spectrum (NaN-aware, the cube's unit,
    DS9's and CARTA's default), from its menu and `open_spectrum` `mark`. It reads cubes held in memory
    only, as the probe does. A sum or a flux with the beam is the `cube_region_spectrum` analysis's.
- 1.6 MCP read and live tools, `get_spec_image`, AX targets, parity rows.
  - `get_spec_image` built 2026-11-08: the plot as shown, drawn by the figures' own `SpecFigure` (one drawing)
    in the person's figure style on an opaque page, with its legend and marks, and a caption of the source,
    units, range, z, line lists, band and marks.

**Tier 2 — CANFAR analyses and the environment check (the tracer bullet)**
- 2.1 `AnalysisDescriptor`, its registry and `AnalysisRunner`; schema and manual generation; `FixtureEngine`.
  - Built 2026-11-09 in `VerbinalKit/SpecAnalysis/`, with 22 tests:
    - **The descriptor.** Its engine is typed with what each engine needs: `.native(basedOn:)` or
      `.canfar(needs:runs:)`. So a native analysis without its ported function, or a CANFAR one without
      its packages, cannot be written.
    - **Inputs and outputs.** Inputs are the data kind, how many sources, and whether a band is needed.
      Outputs are values (unit said in terms of the input, ± σ), series and products, and can repeat
      once per component (`centre_1`, `centre_2`…).
    - **`AnalysisCatalog`** checks every descriptor as it is made, and refuses a malformed one at launch:
      - the id's area prefix and snake case;
      - the version;
      - a summary that is a sentence;
      - parameter names in lower camel case that do not take a tool's own names (`source`, `band`,
        `wait`, `rerun`, `why`);
      - defaults inside their ranges and among their options.
    - **`AnalysisSchema`** generates the tool's input schema and description, and the manual's table
      (between markers, every text through the person's language).
      - The table goes into chapter 17 with the tools in 2.7. Until then, the manual would list an
        analysis the app cannot run.
    - **`AnalysisRunner`, in order:**
      - It checks the request: sources, band and every parameter, with defaults filled. A refusal names
        the input.
      - It asks the engine; a blocked analysis is never sent.
      - It reuses an earlier run only when every input has a checksum. Without one, the same name may
        hold other data by now.
      - It holds the answer to the contract (`AnalysisEnvelope.problems(for:)`), and a broken result is
        never kept.
      - The engine contract (L of SOLID) is the runner itself, so every engine is held to it by every
        test that runs through it.
    - **`FixtureEngine`** records the calls it gets and answers an envelope that holds to the
      descriptor.
    - **`spec_fit_line_profile`** is the first descriptor, the tracer bullet's.
  - **Changed from the design:**
    - The envelope's `products` are keyed by output name (`{"profile": "products/…ecsv"}`), not a list,
      so the contract can check each product declared. Only paths inside `products/` are accepted.
    - A parameter's problem is typed (`missing`, `outOfRange`…), so the form can say it in the person's
      language. Tools get the English.
    - The band carries its unit.
    - The descriptors' texts are looked up as keys, which string extraction cannot see. A kit test reads
      `Localizable.xcstrings` and fails on any text without its French.
- 2.2 `verbinal_analysis`: the envelope, `requirements.json`, the self-checksum, `env.check`, the
  known-answer test, and pytest (D9).
  - Built 2026-11-09 in `Verbinal/SpecViewer/Analyses/Resources/verbinal_analysis/`. It ships whole as a
    folder resource of the Mac app; its `tests/` do not ship. See that folder's README.
    - **`runner.main(request)`.** One request in, one JSON document out on stdout:
      - `run` gives an analysis's envelope;
      - `check` gives the environment's report (layer 2) and the known answers (layer 3) in one answer,
        which is Get Ready's single request.
      - A recipe's own prints go to stderr. Its exceptions become sentences, with the traceback in
        stderr, the log behind Details.
      - An unknown analysis, or a version other than the descriptor's, is never run.
    - **Recipes are found by file name** (`recipes/<id>.py`, with `ANALYSIS`, `VERSION`, `NEEDS` and
      `run`), so a recipe is one file and no list is edited.
    - **The self-check.** It compares the files with the `manifest.json` the app writes when it deploys:
      changed, missing, or extra. An extra file counts because a stray `numpy.py` beside the package
      would be imported in numpy's place. Any of these answers `packageChanged`, and nothing runs.
    - **`environment.check`** reports, for each requirement: `ok`, `missing`, `tooOld`, `broken` (with
      what import raised; its own missing dependency is not it missing), or `shadowed`.
      - `shadowed` means the account's `~/.local` hides the image's copy or Verbinal's. Verbinal's own
        folder is the intended source, never a shadow.
      - It also checks numpy's solve, the project and `cache/` writable, the proxy certificate, a `HEAD`
        on a data URL the app names from its registry, the session's scratch disk (never the person's
        storage), and the container's cgroup cores and memory.
    - **The known answers** are one exact case per required package:
      - numpy's solve;
      - scipy's least squares;
      - astropy's 1 Jy at 5500 Å, the value the Swift `FluxUnit` test asserts;
      - specutils' equivalent width and centroid of synthetic Gaussians;
      - photutils' exact aperture, π r².
      - Recipes add their own. A case whose package is missing is skipped, saying which.
    - **The envelope.** A series drops non-finite points (JSON has no NaN) and keeps each bin's highest
      and lowest point, so a narrow line is never binned away. An answer over 1 MB is binned until it
      fits, or says `tooLarge`; it is never cut.
  - **Tests.** 31 standard-library tests (`python3 -I -B -m unittest`, which pytest also runs) cover the
    fake environments (missing, too old, shadowed, broken import), the self-check, the envelope and the
    runner. An app test holds the bundle to the source alone, with no `__pycache__`.
  - **Left:** the known answers that need numpy, scipy, astropy, specutils and photutils run on the compute
    image, through Verbinal's `run_code`, with the person's word, since it is their allocation.
  - **Changed from the design:** the manifest is not committed. The app writes it from its bundle when it
    deploys (2.3), so it can never drift from the files.
- 2.3 `CanfarEngine`:
  - deploy and redeploy;
  - inputs (`vos:`, `caom:`, staged);
  - submit, then adaptive polling;
  - the envelope, cache, atomic products and provenance;
  - `ComputeRun.purpose`.
  - Built 2026-11-09 (first part), in `Verbinal/SpecViewer/Analyses/`, with 10 tests. They run against a fake
    `/arc` home that answers as the session's watcher, through the real `RemoteComputeService`:
    - **The package.** `AnalysisPackage` is read from the bundle, with its manifest made from the files.
      `AnalysisDeployer` deploys once per version and only when the person's home lacks this exact
      manifest. The manifest goes last, so a deploy cut short is never taken for a whole one. On
      `packageChanged` it deploys again, and the run is sent once more, once.
    - **`CanfarEngine`.**
      - It is ready once the package is bundled, the person is signed in and a compute image is chosen.
      - Each source is sent as ECSV of the spectrum the viewer reads, cut to the band.
      - The band is converted to the spectrum's unit and kept a hair wider, so a point on its edge is
        not lost to rounding (655 nm came out as 6550.000000000001 Å).
      - `runs/<id>/request.json` goes in the run's folder: the open project's in storage, else Verbinal's
        scratch (D4).
      - The stub goes through `RemoteComputeService.submit`, waited on: polled every second for 30 s,
        then every 5 s.
      - The envelope is read from the output, or from `runs/<id>/result.json` when the output was cut
        short (the session caps it at 256 KB).
      - stderr becomes the failure's Details. A timeout and no result are each said as such.
    - **`ComputeRun.purpose`.** Remote Compute's list names the analysis ("You · Fit line profile · ok")
      and its run folder. `list_compute_runs` gives `analysis`. Run Again is off for an analysis, since
      Spec Viewer keeps each run.
    - **`AppState.analysisRunner`** holds the CANFAR engine. Its spectra are the viewer's sources,
      matched by identity.
  - **Changed from the design: a source travels as the spectrum the viewer reads, not read in place.**
    - One reader, so what is fitted is what the person sees: the same variant, units and medium.
    - The viewer reads that spectrum on the Mac anyway, and the band is small.
    - Reading in place (`vos:`, `caom:`) stays for the jobs over many files (2.8, 5.3).
  - Built 2026-11-09 (second part), with 6 more tests:
    - **The run record.** A finished run, whichever engine ran it, goes into the open project:
      - its record, `runs/<id>/run.json`, holds its provenance and what it gave, with dates to the
        millisecond;
      - its line in the runs table goes in `project.json`.
      - The runner keeps every run. The cache key only decides reuse.
    - **The cache is the project's** (`ProjectRunLog`). An earlier run with the same key is read from its
      record, also by another app run. With no project open, a run is remembered until the app quits,
      and a project is never given a run it does not keep.
    - **Across devices.** Runs merge by id, like sources, so two devices' runs are both kept, in the order
      they finished. A project written before runs existed still reads. The viewer's own saves carry the
      runs it did not make.
    - **A project on this Mac (D4).** Its run gets a scratch folder of its own,
      `.verbinal/exec/scratch/<id>/`, which is removed after the run. Its products come back into the
      project's folder first. A product that cannot come back fails the run, saying where it still is, and
      its scratch stays: a product is never lost.
  - **Left:** the live check, with the person's word: a deploy to their home and a run on their session.
- 2.4 Environment verification:
  - the manifest layer;
  - the live layer and the report store;
  - the stale triggers (image, package version, user-site fingerprint, import errors);
  - the Settings ▸ AI Compute *Analyses* row and the CANFAR chip;
  - the *Get Ready for Analyses* sheet:
    - suggested images, ranked, with the person's own always listed;
    - readiness before and after the check;
    - the install option into Verbinal's package folder, constrained to the image, remembered per image;
    - the Get Ready checklist as one request;
    - Remove Verbinal's packages;
  - `verify_compute_env`, `get_compute_env`, `suggest_analysis_images`, `install_analysis_packages`,
    `remove_analysis_packages`.
  - **Live, 2026-11-08: the package's first run on CANFAR passed.**
    - Version 1.0.0 was put in the person's `~/.verbinal/analysis/1.0.0/` with Verbinal's own tools
      (`create_vospace_folder`, `upload_text_to_vospace`, manifest last). Its `check` ran once through
      `run_code` on `verbinal-execution:0.0.2` (4 cores, 8 GB), with the person's word.
    - The package found itself intact: the manifest hash `918005…` is the one this build's
      `AnalysisPackage` makes from the bundle, so the app will not deploy over it.
    - Python 3.11.15 (`/opt/venv`), with numpy 2.4.6, scipy 1.17.1, astropy 8.0.1, specutils 2.4.0 and
      photutils 3.0.0, all `ok` and all from the image. The account has a user site for 3.11, and it hides
      none of them.
    - numpy's solve works; the folders are writable; the proxy certificate is there; a `HEAD` on the
      ESPaDOnS file (`raven`) answered 200; the cgroup gives 4 cores and 8 GiB.
    - **The known answers: 5 of 5 right**, specutils' equivalent width and centroid and photutils' exact
      aperture among them.
    - The check took 3.7 s on the session (5.4 s for the run), with a cold start of about 40 s. Its scratch
      folders were removed in the same run.
  - Built 2026-11-08 (first part), with 13 more tests:
    - **`ComputeEnvReport`** is read from the package's answer. A test holds it to the live answer, with
      the username replaced.
    - **`ComputeEnvironment`** keeps the reports on this Mac by image (`compute_env_reports.json`,
      device-only), and never trusts one silently. A report is stale once the package it checked is not
      the one the app deploys, or once a run fails importing a package. Another image is unverified.
    - **The check rides with the first analysis.** On an image not yet checked, or whose report is stale,
      the run asks for the check in its own request (`"check": true`). The report goes to
      `runs/<id>/check.json`, and a recipe whose packages are unusable is not run (`needsPackages`).
    - **A report that holds blocks** the analyses it finds lacking. They are never sent.
    - **Verify now** runs layers 2 and 3 on their own, in a scratch folder of their own that is removed
      after. The CADC file it asks for is the ESPaDOnS product, found through DataLink with the app's own
      TAP client, so its URL is the registry's.
    - **Settings ▸ AI Compute ▸ Analyses** shows ready (verified when), blocked by what, stale and why,
      or not checked yet. Packages lists each one's version and where it came from, with the known
      answers. Verify Now says it starts the session.
    - **Tools:** `get_compute_env` (read) and `verify_compute_env` (a proposal, `allocationSessions`).
  - Built 2026-11-08 (second part), with 5 more tests, and seen off screen in light and dark:
    - **Layer 1, before any session.** An image's cached package list (Image Discovery) is read against
      `requirements.json` as a report labelled "from the image's package list". `AnalysisRequirements`
      compares versions by the same rule as the session's check, held by the same cases as the
      package's own tests.
    - **The images ranked** (`AnalysisImageSuggestion`):
      - everything present first, then the fewest missing, then newer versions of what is needed, then
        the images the person has used;
      - the first is *Recommended* when it has everything;
      - the person's current image is always listed, never-looked-inside included.
      - `suggest_analysis_images` says the same to assistants.
    - **Get Ready for Analyses**, the three steps on one page:
      - **1 Image:** the list. Choosing a row sets Settings ▸ AI Compute's image, the same setting. An
        image the session has checked says so ("Checked on the session · has everything").
      - **2 Readiness:** each package, labelled honestly as from the package list or checked on the
        session when; how many analyses are ready; what each blocked one needs; and that the analyses
        on this Mac need none of this.
      - **3 Get Ready:** one button, saying what it uses (image, cores, GB, about 1–2 min), then the
        result: packages checked, known answers tested, Ready verified when, or what is still missing.
    - **The CANFAR chip** sits at the top of Spec Viewer's detail pane: ready, needs X, not checked,
      check again, or choose an image. A click opens the sheet. Signed out, it is not there (D15). Settings ▸
      Analyses opens the sheet too (Get Ready for Analyses…), in the main window.
    - The sheet is registered as an openable (`open_ui`). "Verify" joined the change log's verbs, which
      `verify_compute_env` needed.
  - **Changed 2026-11-09, from the person's look at it:**
    - **The sheet no longer grows with the images.** The person's current image is pinned above the
      others, which scroll in a list of at most four rows ("Suggested: N images, those with everything
      first"). Steps 2 and 3 always show; the sheet itself does not scroll.
    - **Step 3 says what is next.** Ready, it offers **Go to Analyses** (the first ready analysis chosen,
      the Analyses face shown) and Check Again, and says the next step from what is open: open a
      spectrum; select a band around a line; or run *Fit line profile* on the band selected
      (`GetReadySheet.nextStep`, 3 tests).
  - **Seen live, 2026-11-08** (build `adc81f8f+`): Settings ▸ AI Compute ▸ Analyses says "Not checked
    yet: the first analysis checks it, or Verify Now". That is honest: the hand check above went around
    the app, so the app keeps no report of it.
  - **Left in 2.4:**
    - the install option and Remove Verbinal's packages (`install_analysis_packages`,
      `remove_analysis_packages`), with the tick remembered per image;
    - Verify Now pressed in the app, by the person, live.
  - **Built 2026-11-09:**
    - **The user-site fingerprint as a stale trigger:** a check keeps where Python's user site is (as the
      check found it) and when it last changed, read through storage; before each run, and when Settings
      shows the Analyses row, a change since makes the report stale (`userSiteChanged`): "the packages
      in your ~/.local changed since". A read that fails concludes nothing.
    - **`get_compute_state.analyses`:** ready; blocked, with what each analysis needs; unverified, and why;
      or checking. Mac only: Remote Compute's tool takes it from the analyses where there are some.
- 2.5 First recipe: `spec_fit_line_profile`. Then `spec_normalize_continuum` and `spec_template_redshift`.
  - `spec_fit_line_profile` built 2026-11-08, and **its tests passed on the person's compute image**
    (`verbinal-execution:0.0.2`, 10 of 10 in 7 s, run through `run_code` from a scratch copy that was then
    removed):
    - **The science is one function on arrays** (`fit_profile`); `run` only reads the source and writes the
      answer and product.
    - **The fit** is astropy.modeling `Gaussian1D` or `Voigt1D` components on a `Const1D`, `Linear1D` or no
      continuum, by `TRFLSQFitter`.
    - **It is scaled**, as the person's guide requires: the axis in half-widths from the band's centre, the
      flux by its largest value. A 5e-21 line at 5 μm fits.
    - **σ comes from the error column.**
      - Without one, it comes from the scatter, and the answer says so (`noErrorColumn`, χ²ᵣ 1 by
        construction).
      - An error column that is mostly empty counts as none, rather than dropping its points.
    - **Each σ** is the spread of Monte Carlo refits, seeded by the run so a run gives the same σ again.
      With no draws, it comes from values drawn from the fit's covariance.
      - A test holds σ to the truth: over 30 noisy spectra, the centre fell within 1σ in the 13–27 the test
        allows.
    - **What it gives:** centre, FWHM (Olivero & Longbothum's for a Voigt), peak and line flux per
      component, each with σ and its unit; a line flux's unit is the flux unit times the axis's, so
      erg s⁻¹ cm⁻² Å⁻¹ × Å is erg s⁻¹ cm⁻². It also gives χ²ᵣ, the model and residuals, and a component
      narrower than 2.5 channels is said to be possibly unresolved.
    - **The product** is `products/<run>_profile.ecsv`, written beside its place and renamed there. It holds
      the axis under its own name, the flux, σ, model, continuum, each component and the residual, with
      the parameters in its meta.
    - **What it cannot fit, it refuses, naming the input:** too few points in the band, or a starting centre
      outside it.
    - **Its known answer** is a noiseless Gaussian on a slope, given back to 1e-5. The check runs every
      recipe's known answer now (`recipes.load_all`).
  - **Changed from the design:** the recipe needs numpy, scipy and astropy, not specutils. Its descriptor
    says so, and a kit test holds each CANFAR descriptor to its recipe file: there is one, and its
    `ANALYSIS`, `VERSION` and `NEEDS` are the descriptor's.
- 2.6 The Inspector: the analyses list grouped by engine, the form, run and cancel, the result, residuals,
  the runs table, *Show code*, *Copy as Python*.
  - Built 2026-11-09, with 5 tests, and seen off screen in light and dark (the first drawing put the
    charts' x axis at 0; they now span the band):
    - **The side pane has two faces,** Spectrum and Analyses (`set_spec_view` `panel`). The Analyses face
      has the CANFAR chip at its top.
    - **The list is grouped by where analyses run:** On This Mac (shown when there are any), On CANFAR.
      Each row has its summary, and a blocked one says why in a line. Signed out, CANFAR is one quiet
      line, "More analyses run on CANFAR. Sign In", and nothing else (D15).
    - **The form is the descriptor's,** with the right control per parameter: a stepper within a whole
      number's range, a picker for a choice, a switch for a flag, a field for numbers with the unit shown.
      - Each field has its help under it, and what is wrong is said there (constraints, not errors after
        the fact).
      - The spectrum is the one selected and the band the one selected, with Select Band to arm the tool.
    - **Run** is off until nothing is missing, and says what is: a spectrum, the band, a value. It says
      what it costs (the image, the usual seconds, about 1–2 min more for a cold start). Cancel stops
      waiting; the session's run is its own folder, so nothing is left half-written. A blocked analysis
      offers Get Ready…. Pressed, **Run always runs** (changed 2026-11-10 by the person's word: it showed an
      earlier result and looked as if nothing happened; Run Again is gone, the runs table shows earlier
      runs). An assistant's call may reuse a run, unless it asks `rerun`; reuse also compares the code —
      the package's manifest — so a result from other code is never offered.
      The list's rows look like what they are (the person, 2026-11-10: they read as plain text): the round
      mark of one-among-several, as Get Ready's images have, an edge at rest, a fill under the pointer, and
      a line saying what choosing does until one is chosen. The CANFAR chip reads the session itself and
      says "checking…" until it knows which image readiness is about.
    - **The result** shows each value with its σ and unit (a component's numbered when there are several),
      the data with the fitted model, the residuals beneath on the same axis, the warnings and the
      products.
    - **The runs** of the open project are listed newest first, and one picked shows its result. With no
      project, it says where runs go, with New Project….
    - **Your Run is an assistant's tool call:** the same request (`prepareAnalysis`), the same runner.
  - Fixed on the way: a refusal read "band The band holds 3 points.." (the input named twice, two full
    stops) in assistants' answers too. `AnalysisFailure.english` is now the sentence, held by a test.
  - **Starting centres follow the band (2026-11-09, the person's idea).** A parameter's descriptor can say
    how it is suggested (`AnalysisParameter.suggested`, `.bandPeaks(countFrom: "components")` for the
    centres); the catalogue checks the count names one of its parameters.
    - Selecting a band fills the centres with its strongest peaks, as many as the components, in the unit
      shown, by the recipe's own rule ported to the kit (`Spectrum1D.strongestDepartures`: a baseline from
      the band's edges, the largest departures, absorption included, the next at least a tenth of the band
      over the count away; 4 tests). The suggested starts are the ones the fit would take anyway, now seen.
    - The field says so ("From the band's strongest peaks: type others to start elsewhere."), and follows
      a new band or count. What the person types is theirs and stays (a test).
    - Seen off screen at 320 pt: the unit after the field was cut off; the number fields now narrow first.
  - **Fixed on the way: values in the band's unit reach the recipe in the data's.** The centres are typed
    in the unit shown (nm, say), but the recipe compares them with the data's axis (Å): a centre of 656.3
    was outside a 6550–6575 band. The engine now converts spectral-unit parameters to the data's unit for
    the recipe (`CanfarEngine.inDataUnit`); the run's record keeps them as given, with the band's unit
    (a test).
  - **Left:** *Show code* and *Copy as Python*, with the native analyses (tier 3), where a port's library
    call is the code to show.
- 2.7 Generated MCP analysis tools; proposals; session-log entries.
  - Built 2026-11-09 (before 2.6, so the tracer bullet can run through MCP), with 6 tests:
    - **One tool per analysis, made from its descriptor** (`AnalysisTool`): its name is the id; its schema
      is the descriptor's band and parameters, plus `source` and `rerun`; its description is the
      descriptor's with how it runs. Its kind (`allocationSessions` for a CANFAR one) and its guide
      category come from the catalogue too, so no list is kept by hand.
    - **A call is resolved when it is made:**
      - the source given, else the one selected, with its file's SHA-256 (so a run with the same data is
        reused);
      - the band given in the unit Spec Viewer shows, else the band selected;
      - the parameters as given.
      - It is checked against the descriptor, and refused by name. An analysis that cannot run now
        (signed out, no image, packages lacking) is refused at the call and never queued.
    - **One applier for every analysis** (`run_analysis`: "Run Fit line profile on x1d.fits over
      6550–6575 Angstrom"). It runs through the runner and answers with the run's id and each value with
      its σ and unit, its warnings and products. A long run goes on as a job (`get_job_status`).
    - **The read tools:**
      - `list_analyses`: every analysis, its engine and method, what it needs, and ready or blocked with
        why; and where runs are kept now.
      - `list_analysis_runs`: the open project's runs table.
      - `get_analysis_run`: a run whole, its series as counts unless asked for.
    - The project tools lost their warnings about capturing `self` across actors (Swift 6 errors to be).

- **2026-11-09, the person: CANFAR and Remote Compute only for now.** "I want to put aside local compute
  and focus only on the canfar / remote only at the moment… I have something else for local that might
  affect the implementation", then "just add those analysis types that we planned". So:
  - **On hold:** the native analyses (Swift, on this Mac), their golden tests, and Show code / Copy as
    Python for them (tier 3) — until the person's plans for local compute are known.
  - **Next, the planned CANFAR analyses, as recipes with their descriptors**, spectra first (they take
    what Spec Viewer has now): `spec_normalize_continuum`, `spec_radial_velocity`, `spec_stack_epochs`,
    `spec_template_redshift` (it needs a template library kept on CANFAR: which one is the person's
    choice); then images (`phot_detect_sources`, `phot_calibrate`, `phot_light_curve`, a job when long,
    2.8) and SEDs (`sed_fit`), whose inputs Spec Viewer does not take yet.
  - Each recipe's tests run on the person's compute image through `run_code`, as `spec_fit_line_profile`'s
    did: the package and the recipe's tests go to `.verbinal/dev-checks/` as one bundle, and the code sent
    unpacks them in a temporary folder on the session, runs them and removes them.
  - **`spec_normalize_continuum`, built 2026-11-09; its 9 tests passed on `verbinal-execution:0.0.2`.**
    - A cubic smoothing spline (knots every `spacing` points of the spectrum, a knot with too few
      continuum points beside it dropped) or a running median, through the continuum points: found first
      against a running median, which narrow lines barely move, then by asymmetric σ-clipping (`low` below,
      `high` above) until none change. σ is the larger of a point's error and the continuum points'
      scatter, so a fit's own small misses are not taken for lines — the first draft clipped against the
      error alone and wandered 13 % off a clean continuum; the tests caught it on the image.
    - Band optional: with none, the whole spectrum. Gives the scatter about 1, the S/N, the share taken as
      continuum; the flux, continuum and normalized spectrum as series; `products/<run>_normalized.ecsv`
      (flux, σ, continuum, normalized and its σ, which points are continuum).
    - The Inspector's chart and the figure draw any run's line over its data and what is left beneath:
      a fit's model and residuals about 0, or a continuum and the normalized spectrum about 1.
    - **The package is 1.1.0:** a version's files never change once runs ran with them, so a recipe added
      is a new version, deployed beside 1.0.0 (Settings offers the older one for removal).
    - Echelle orders merged before normalizing: not yet.
- **2.10 Inputs: several spectra, images, photometry (the person, 2026-11-09: "we need samples to ship
  along", "update missed input for sed and photometry as well").** The planned CANFAR analyses need
  inputs Spec Viewer did not take. They come in as the place's design has them — one area, its sources in
  three kinds — before the recipes that use them:
  - **Kinds.** A descriptor's input is `spectrum`, `image` or `photometry` (a table of flux points), with
    how many it takes (`count`). Stack epochs and Radial velocity take several spectra; Detect sources and
    Calibrate zero point an image; Light curve a series of images; Fit SED photometry.
  - **Sources in Spec Viewer, by kind** (spectra as today; *Images*; *Photometry*), each kept in the project
    by its identity:
    - **an image** — from FITS Viewer's tabs, Research, Storage or a file — with its header's facts
      (filter, time, exposure, WCS); drawn in the image pane of photometry mode later (5.1), listed with
      its facts until then;
    - **photometry** — a CSV, ECSV or VOTable of points: wavelength or frequency, flux density (or AB
      magnitude), σ, band — from a file now, from VizieR and NED with `sed_collect` (6.2); drawn as points
      on log axes (SED mode).
  - **Choosing several:** the Inspector lists the open sources of the analysis's kind, ticked up to its
    count; the analysis tools take `sources`.
  - **Sent without moving data** (the design's "inputs"): an image in the person's storage is read in
    place; one in CADC's archive is fetched by the session into the project's `cache/` (DataLink, with
    the proxy certificate the check verifies); one only on this Mac is uploaded with the run; photometry
    goes as ECSV, as a spectrum does. The package reads each kind (`inputs.spectrum`, `inputs.image`,
    `inputs.photometry`).
  - **Reference data comes in through Verbinal, never fetched by a recipe on its own:** a zero point's
    catalogue (Gaia DR3 synthetic photometry, D6) through the VizieR client, sent as photometry; template
    redshift's templates **ship with the package as samples** (small public sets: galaxies, quasars,
    stars), so it works with no download.
  - **Order:** the kit's kinds and photometry table; the package's readers; the sources in Spec Viewer
    (images and photometry, projects, tools); choosing several; the engine sending each kind; then the
    recipes — stack epochs, radial velocity, template redshift, detect sources, calibrate, light curve
    (a job when long, 2.8), fit SED.
  - **Built 2026-11-10 (the inputs, before the recipes):**
    - Opening a file in Spec Viewer opens what it holds: a table laid out as photometry (a band column,
      or magnitudes) is photometry; else its spectra; else a FITS file's image (`FITSImageFacts`: size,
      object, filter, time, exposure, instrument, centre, pixel scale). The list has *Spectra*,
      *Images*, *Photometry*; one selection over the three. Photometry draws as an SED (points with σ,
      log axes, each band named; a point at or below zero counted, not drawn); an image shows its facts
      and **Open in FITS Viewer** until photometry mode draws it (5.1). The side pane's first face is
      *Source*. **Open…** opens any of them.
    - A project keeps each source with its kind (none for a spectrum, as every project before has it)
      and opens them again.
    - Assistants: `open_spectrum` opens any kind; `get_spec_view` lists `images` (their facts) and
      `photometry` (their points), `selected` and `selectedKind`; `set_spec_view` and `close_spectrum`
      take any kind by id, title or file. `list_analyses` says what each analysis takes (`inputs`: kind,
      count); an analysis tool takes `source` (one spectrum) or `sources` (images, photometry, several).
    - The Inspector, for an analysis of images, photometry or several spectra: the open sources of its
      kind with ticks, the first ones ticked until the person ticks others, "Takes 2 to 50". One path
      with the tools (`prepareAnalysis`).
    - The engine sends each kind: a spectrum or photometry as ECSV; an image in the person's storage by
      its path, read there; one in CADC's archive by its file URL (DataLink, Verbinal's client), which
      the session fetches once into `cache/`; one only on this Mac with the run (up to 2 GB; larger:
      put it in storage).
  - **Built 2026-11-10: Radial velocity (`spec_radial_velocity`, package 1.2.0).** Two or more spectra of
    one object, each measured against the first, whose velocity is 0 by definition.
    - Each spectrum goes on one log-wavelength grid (oversampled twice), its continuum taken off with a
      moving mean, the telluric bands masked by default; the cross-correlation is weighted by the errors and
      its peak found by a parabola through the points around it.
    - **σ says what the data allows.** From the errors: Monte Carlo draws where the spectrum has errors,
      Zucker's shape formula where it has none. Then the velocity is measured again on separate stretches of
      the spectrum: when their scatter is more than three times the errors' σ, σ is that scatter and the
      warning `scatterAcrossSpectrum` says so. Found live: the errors alone gave ±0.0007 km/s on two
      ESPaDOnS epochs of Betelgeuse, whose stretches differ by 480 m/s.
    - **Barycentric correction** from the header's time and site (`Spectrum1D.Observation` reads the site;
      the descriptor's `inputs.observations` is what sends it), with astropy and its bundled IERS tables, no
      download. A spectrum already corrected by its pipeline is not corrected again.
    - A peak at the edge of the reach, or a weak one with a better match beyond it, warns to widen the reach.
    - **Checked on the session's image:** the recipe's known answer (12.34 km/s); the two Betelgeuse epochs
      **+2.94 ± 0.12 km/s**; the telluric O₂ band alone gives 53.15 km/s against 53.04 from the headers, so
      the correction is right; nine separate stretches all positive, +2.4 to +3.8; telluric bands left in
      gives 4.54 with a peak of 0.68. **As Python** matched its run to the last digit.
  - **Built 2026-11-10: Template redshift (`spec_template_redshift`, package 1.3.0).** The library is the
    person's choice: "pick from CADC data". 13 real spectra, the Hubble Advanced Spectral Products in CADC's
    archive, each at rest on a 150 km/s grid and citing its product in `templates/index.json`: 2 quasars and
    broad-line AGN, 6 galaxies (narrow-line, LINER, old stars, elliptical, starburst, young cluster), 5 stars
    (O, B, A, G, M; no F or K: only HST's coadded products were searched, not CADC's other collections or
    HST's single products, see "CADC's collections, used properly" below; 1.4.0 adds F, K and a red galaxy).
    About 600 KB, shipped in the package, no download.
    - At each shift the template's best amplitude is fitted, weighted by σ; the shift explaining most of the
      spectrum wins, a negative amplitude never does. Continuum off with a 15000 km/s moving mean, so broad
      lines stay. Strong lines are kept and softened, not clipped (`logspectrum.prepared(spike=None)`).
    - Stars only near rest, galaxies to z 1.5, quasars as far as asked. Too little shared is refused.
    - **Checked on real spectra outside the library: 14 of 14 right**, 3C 48 at z 0.367 to 3C 273 moved to
      z 0.9; rms error 230 km/s, while the fit alone claimed about 40. So σ adds the library's own 250 km/s.
    - The template named is the closest in shape, not a classification (Mrk 110 matched the starburst and
      still gave the right z): it is said "Closest template".
    - A result in words is a new output kind (`.text`, the envelope's `texts`).
    - A redshift is said to the digits its σ holds, as `-0.00006 ± 0.00084`; the next-best redshifts are one line
      in words below the values; the chart's template line stops at the bands left out.
    - The correlating code Radial velocity had moved to `verbinal_analysis/logspectrum.py`, unchanged in
      behaviour; its tests still pass.
  - **An assistant's run shows in the panel (the person, 2026-11-10: "the panel app should provide the
    feedback").** Every analysis tool comes through one applier, which runs through the Inspector's model:
    the analysis is chosen, a banner stays in sight above the scrolling form ("An assistant is running …",
    a spinner, Cancel, which really stops it), the pane switches to Analyses when Follow agent activity is on,
    and the result says "Run by an assistant". With the person's run going, theirs stays on show and the
    assistant's goes on beside it. When any run finishes, the panel scrolls to its result, which lands below
    the form. Running analyses is allowed by default (`allocationSessions`), each new one by the catalogue.
  - **CADC's collections, used properly (the person, 2026-11-10: "why you do not use cadc collections
    properly for all our astronomy artefact needs? do we need to improve search app and mcp tools there?").**
    Looked at on 2026-11-11, through Verbinal only (the person's session rule: no connection outside it).
    - **CADC catalogues some collections whose files it does not keep.** One science file of each of Search's
      44 collections, asked for at `/data/pub` with the person's certificate: `cadc:` collections, `gemini:`,
      `mast:HST`, `mast:JWST`, `esa:` (Euclid), `casda:` (RACS), `nrao:` (VLASS) answered 200; SDSS (`sdss:`,
      files at sdss.org), TESS (`mast:TESS`, at MAST), NOAO (at NOIRLab), LSST DP1 answered 404, CHANDRA 400
      and has no DataLink. APASS, HSTHLA, SDSS, SUBARU, UKIRT and XMM did not answer a collection-only query
      in 90 s. SDSS's records have no file sizes. The person then amended the session rule (2026-11-11): a
      file's link from CADC's DataLink may be followed wherever it leads, and the recommended VizieR and
      Sesame mirrors may be used. Verbinal's built-in session instructions and the manual say so.
    - **Fixed: `get_data_links` gave a CADC link for every file**, built from the URI by taking its scheme
      off (`APIEndpoints.dataPubURL`), so an SDSS file's link answered 404 and an assistant held to CADC was
      sent off it unknowingly. Now kit `ArtifactStore`: a CADC link only for the URIs measured to work; else
      DataLink's address for the same name, else none. Each file says `atCADC`, and `note` says where the
      files are. A download of a file CADC does not keep says so, not "has no file named".
    - **The template library's gap (no F or K star) came from searching one product kind**, HST's coadds.
      CADC keeps HST STIS observations (G230LB, G430L, G750L, 0.2–1 µm) of 185+ stars of the Next Generation
      Spectral Library (programmes 9786, 10222, 10713), every type, but only as 2-D images (`_flt`, `_raw`):
      NGSL's 1-D spectra are its team's own extraction, a MAST high-level product, not at CADC. Types from
      Skiff's B/mk through the CfA VizieR mirror: HD 160922 F4V/F5V, HD 148513 K4III, HD 164058 K5III,
      HD 222404 K0III, HD 124425 F6IV–F7V (CADC's records give a class for two only).
    - **Tested against SDSS's own redshifts, 2026-11-11** (package 1.3.0 on the person's image): 72 SDSS
      spectra found in CADC's records in six fields, fetched where DataLink sends them (dr14.sdss.org),
      `templates="all"`, `zmax=4`. Of the 62 that SDSS itself is sure of (`ZWARNING` 0):
      - **Stars 15 of 15** within 1000 km/s, rms 68 km/s. **Quasars 9 of 10** (z 0.33 to 3.21; the miss is
        1593 km/s off at z 2.73), rms of the right ones 454 km/s. **Galaxies 22 of 37**, rms 58 km/s:
        19 of 20 below z 0.4, but **3 of 17 luminous red galaxies at z 0.44–0.64** (BOSS, low S/N, little
        but the 4000 Å break and Ca H&K to go by).
      - **Every wrong answer carried `weakMatch`, and all 32 answers without it were right.** The warning is
        what to trust; it is also on 15 right answers.
      - σ is about 250 km/s, the library's own, against 58–68 km/s found for galaxies and stars: honest,
        cautious. For quasars, 454 km/s found is beyond it.
      - F stars came out closest to the G star or the O star, K stars to the G or the M star: the library has
        no F or K star, as known.
      - The person chose (2026-11-11): F and K templates from CFHT ESPaDOnS, since CADC has no 1-D optical
        HST spectrum of a bright F or K star (they saturate STIS's CCD); and, for the z 0.5 red galaxies,
        "both": a red-galaxy template and a lighter continuum removal for galaxies.
  - **Built 2026-11-11: package 1.4.0, 17 templates.**
    - **F5 Procyon, K2 ε Eri, K5 61 Cyg A**, each from one ESPaDOnS product (S/N 145–243). Their types are
      Skiff's and the Bright Star Catalogue's, through the CfA mirror. Each is shifted to rest by its
      catalogue velocity (Upena's files are heliocentric already). Telluric bands are left out at either
      sign of the correction.
    - **ESPaDOnS writes air wavelengths, measured:** Hα, Na D2 and Na D1 of the three and of β Vir, at their
      catalogue velocities, sat 0 to 4 km/s from their air wavelengths and 82 from the vacuum ones. The
      templates are in vacuum. The kit now reads ESPaDOnS products as air and says that was measured, not
      read (`SpectrumHeader.measuredMedia`); it said "unknown", 83 km/s of doubt in every redshift from
      them. NARVAL shares the pipeline but was not measured.
    - **A red galaxy, SDSS composite:** the inverse-variance mean of 99 SDSS galaxies without emission
      lines that SDSS is sure of, z 0.05–0.79, from ten fields that are not the test's. Each is put at rest
      by SDSS's own redshift and scaled at 4150–4750 Å. Its index entry cites all 99 products.
    - **The lighter continuum removal was tried, and turned down by the numbers.** On the same 62 SDSS
      spectra:

      | Variant | Galaxies at z ≥ 0.4 | Galaxies | Wrong answers with "weak match" | Right answers without it |
      |---|---|---|---|---|
      | 1.3.0 | 3 of 17 | 22 of 37 | 16 of 16 | 32 of 32 |
      | the new templates | 16 of 17 | 36 of 37 | 2 of 2 | 45 of 45 |
      | and galaxies at 40000 km/s | 14 of 17 | 34 of 37 | 2 of 4 | 48 of 50 |
      | and galaxies at 80000 km/s | 10 of 17 | 29 of 37 | 3 of 10 | 45 of 52 |

      A wider window loses galaxies and lets wrong answers through without the warning. Scoring each
      kind's fit as a fraction of its own preparation, needed for windows by kind, changed nothing, so
      neither was kept: 15000 km/s for all, as before.
    - **1.4.0 as shipped:** its 112 tests pass on the person's image, none skipped. On the SDSS set:
      - Stars 15 of 15, rms 56 km/s; quasars 9 of 10, rms 454; galaxies 36 of 37, rms 38.
      - Both wrong answers carry "weak match", and every one without it is right.
      - F5 stars pick Procyon, K1 and K3 ε Eri, K5 61 Cyg A; F9 picks the G star. One F3/F5V star still
        picks the O star.
    - Caution: the red galaxy is SDSS's own, tested on SDSS (other fields, the same instrument), so the
      test favours it.
    - **Live, after the rebuild:**
      - The app deployed 1.4.0 to the person's session and ran it on Betelgeuse (ESPaDOnS, now read as
        air): z 0.000027 ± 0.00083 (+8 km/s), peak 0.75, closest template the late K star.
      - With the medium unknown it had given −18 km/s. The catalogue says +22.
      - Spec Viewer lists the assumption "air — what ESPaDOnS products were measured to be in".
    - **Proposed, not built** (each needs the person's word, and a Search screen to match, for parity):
      a collections guide from the data train already cached (which collections hold spectra, in which
      bands, by which instruments, and whether CADC keeps their files); `get_search_constraints` by column,
      its filter list is over 600 names; a word in the ADQL tools that a query filtered by collection alone,
      with no position, may scan for minutes.
  - **Stack epochs (`spec_stack_epochs`, package 1.1.0), built 2026-11-10:** 2 to 50 spectra, each put
    in the first's units (astropy), resampled conserving flux onto the coarsest one's points over the
    stretch all share, optionally scaled to the first by the median ratio, combined by the
    inverse-variance weighted mean or the median. Outputs: epochs, from, to, median S/N; the stack as a
    series and an ECSV product with each epoch's column. Its known answer: one line on three grids keeps
    its peak and area. As Python writes the several spectra's script.
  - **Live check, 2026-11-10** (the SED sample, M101 J from OMM, two ESPaDOnS epochs of Betelgeuse):
    - The SED's log axes made Swift Charts trap (`EXC_BREAKPOINT`) laying out the bands' names, and the
      app looked hung under Xcode. Both domains are now given; the axes read at 1, 2 and 5 of each
      decade; a band's name goes below its point when above would cover another name or point.
    - Two epochs of one star read "Betelgeuse · Normalized" twice, in the list and in the ticks: each
      now says when it was observed, and its file on hover.
    - Get Ready names next only an analysis that what is open can feed.
    - A menu's separator was listed as a target, named by the words of the list beside the menu; it is
      not a target now.
    - `open_ui` brings Verbinal in front, active, before opening a menu: the menu hung over the
      terminal, apart from its window (the person: "ok").
    - Stack epochs ran on CANFAR on the two epochs, the whole spectrum: 2 epochs, 369.936–1047.95 nm,
      median S/N 486.6, the stack drawn and kept; the image's check passed in the same run.
  - **From the live check, done 2026-11-10:**
    - A recipe's warnings were shown in its English. A warning now carries its numbers (`args`) beside
      its English, and the app says it by analysis and code — `noErrorColumn` means another thing in
      each recipe — in the person's language; tools give the English, which in English is the app's
      word for word (a test holds them together). One the app does not know is the recipe's English.
    - `partialOverlap` warned for ends 0.3 nm apart in 678 nm: it is said only when a spectrum loses
      more than 1 % of itself, with how much. Package 1.1.0, not yet released, changed in place; its
      69 tests passed on the compute image, and the run again gave the same stack, without it.
    - Spec Viewer's empty screen says it opens images and photometry too.
  - **Recent compute images (the person, 2026-11-10: "a small history of the images used in the app"):**
    - Decided (option a): the image the person enters in Settings ▸ AI Compute is the default, listed first;
      a new person's stays empty — `verbinal-execution` is in a private registry, no default for everyone.
    - `ComputeImageHistory`: the images sessions ran code on, newest first, at most five, each with when it
      was last used; recorded where a run goes to a session; filled from the runs the first time. Its own
      record on this Mac: the runs keep only their last fifty.
    - Settings ▸ AI Compute: **Recent** beside the image — the default, then the others, each with when it
      was used and "running now" for the session's; choosing one makes it the default. Under the image,
      when the session runs another: it keeps it until stopped, and the next one starts on this image.
    - Get Ready lists the images used before under the person's own, looked inside or not (they were
      last among 276 suggestions); `get_compute_config` gives `recentImages`.
  - **The image analyses run on now (found with the history, 2026-11-10):** a check asked the session up
    — verbinal-execution:0.0.2 — but was kept as the image Settings named, openscience:latest: "Ready"
    for an image nothing had run on. One rule now: the analyses run on the live session's image while
    one runs, else on the one chosen. A check is kept as the image its run went to; readiness — Settings
    ▸ Analyses, Get Ready, the CANFAR chip, availability, `get_compute_env`, `get_compute_state` — is said
    about that image, and where it is not the chosen one, so: the session keeps its image until stopped,
    the next starts on the chosen one. A report kept before this cannot say which image it was of: it is
    stale (`imageUnsure`, "it may have been of another image") and the next analysis checks again. Until
    the session is read, readiness says "Looking at your compute session…" rather than show the chosen
    image's for a moment. Get Ready's steps scroll: a grown step cut its last line short.
    - The run's project went to this Mac: the projects waited on the storage sync's answer, which came
      at the sync's end, minutes on. The sync now says it at its first request, and a run's project
      waits for it a little (seen live: `hasStorage` known while the sync still ran).
- 2.8 `JobEngine`: an analysis as a headless job.
  - `runs:` on the descriptor; the launch reuses Batch Jobs.
  - The result is collected from `runs/<id>/result.json`, with progress from `progress.json`, and watched
    again after a restart.
  - Get Ready checks the headless image.
  - The first job-sized recipe is `phot_light_curve`, in 5.3.
- 2.9 Results and code, on CANFAR first (the person's review, 2026-11-09: "should not we have a way to
  export/save results? also, the analysis code? how we can see and manage it, not obvious from the side
  panel"). D18–D20. In this order, each its own commit, tested and seen on screen:
  1. **A run is never lost (D18).**
     - Found in the review: with no project open, a CANFAR run's product had nowhere to go, so the run
       failed at its end ("No project is open to keep it in") and its values were dropped. The Inspector
       even said runs were kept "until Verbinal quits".
     - Now a run on CANFAR with no project open first makes one, named after the spectrum's target (its
       file's name without extensions when it names none), of what is open, in storage when it can be
       reached, and opens it. A name in use gets a number: an existing project is never written over, nor
       opened under the person's spectra. The result says "Kept in the new project “…”, in your CANFAR
       storage", and an assistant's answer says the same.
     - One path for both (`Analyses.run`): the Inspector's Run and the analysis tools' applier.
     - **Found in the live check (2026-11-09): storage cannot take the name.** The first run with no
       project open, on "NGC 6720 North", failed: making `Verbinal-Analysis/NGC 6720 North` was refused
       (400, "invalid node uri"), and asked again, storage answered 500 ("BUG: VOSURI syntax"), three
       times. Asked (harmless reads of names that are not there), CANFAR storage answers any name with a
       space, "[" or "]" 500 — even the folder `Untitled Folder` a Jupyter session made, which no
       client can read back — one with a letter outside ASCII 400 ("unmappable characters"), and cuts a
       path at ";". "-", "_", ".", "(", ")", "+", "#", "&", "=", "@", "!", "$", "*", "~", "," it takes.
       No storage project had been made before: tier 1's live check was left for the person's word.
       - Fixed (D21): Verbinal's storage client refuses such a name before asking, saying which and why
         (`StorageName.problem`; no 500, no asking again), in its two writers (a folder, an upload); a
         folder's URI in its request is encoded as its URL is.
       - A project's name is kept as storage takes it, here and in storage alike (`StorageName.safe`):
         "NGC 6720 North" is `NGC_6720_North`, "Nébuleuse de l'Anneau" `Nebuleuse_de_l_Anneau`. New
         Project… says "Kept as “…”" under the name; a run's project is named so (a number as `_2`);
         Copy to CANFAR Storage… copies one named before under its kept name. The project tools find a
         project by the name as asked or as kept.
     - **Then, with the fix (2026-11-09):** the run made `Verbinal-Analysis/NGC_6720_North/` and was kept
       there ("Kept in the new project “NGC_6720_North”, in your CANFAR storage"), its values those of the
       same fit the day before. Two more found:
       - **A project made apart was offered as a copy.** The bar said "A copy is on this Mac too. Remove
         It…" of the person's older "NGC 6720 North" on the Mac, with its runs: a copy was told by its
         name alone. Now a copy is the same project, made at the same moment (`created`, kept by a copy);
         Remove the Copy on This Mac checks it again and removes the copy by its own name; and a new
         project takes a name in neither place (one name, one project), so a run's is `NGC_6720_North_2`.
       - **What a run wrote was public.** `result.json` and `products/` (written by the recipe on the
         session) were readable by anyone; the request and the record (written through storage) were
         not. A session writes what others may read unless told; the stub now starts with
         `os.umask(0o077)`, for runs and the environment check alike.
  2. **Show Code**, beside the analysis's title and on each result: a read-only sheet with Recipe (the
     file that runs, its version, where it is in the person's home, unchanged against the manifest), This
     run (the request as sent, the stub, the environment) and As Python (a script that reads the run's
     own input and calls the recipe's function with the same values; Copy, and Open in Remote Compute,
     which puts it in the editor without running it — D20).
     - Built 2026-11-09 and seen off screen:
       - **The descriptor names its recipe's function on arrays** (`.canfar(needs:runs:calls:)`), and each
         recipe names what it found (`measured(found, source)`), which its own run now uses too: one
         mapping. A kit test holds the recipe file to both: the function's keywords are the descriptor's
         parameters.
       - **The script** is the kit's (`AnalysisPython`): the package the run ran with on the path, the run's
         own `runs/<id>/inputs/0.ecsv` (or, for a project on the Mac, a file the person exports), the
         function with every value written out, a spectral one converted from the band's unit by astropy
         (`u.spectral()`), the run's seed, then each value by name. A Python test holds it to the run's
         values exactly; it runs on the compute image.
       - **The sheet** (`AnalysisCodeSheet`): Recipe has a file picker over the whole package (recipe
         first), with each file's place in the home and SHA-256; This Run has where its record is, what it
         ran with, the stub that started it and `run.json`; As Python has the script. Copy, Show in Storage
         (the recipe's folder, or the run's), Open in Remote Compute (D20).
       - Assistants: `get_analysis_code` (`run`, `file`), read-only, from the same `AnalysisCode`; `open_ui`
         "Analysis Code" shows the sheet for the analysis chosen.
     - **Live check, 2026-11-09: passed.** The run `20261109-084620-dbea` in `NGC_6720_North`, its As
       Python opened in Remote Compute and run by the person on the session: every value and σ the run's,
       to the last digit (centre 12.812639845640424 ± 3.252103518625604e-07 um, χ²ᵣ 17945.47), in 3 s.
       This Run showed the stub with its `umask`, what it ran with, and `run.json`. Found and fixed:
       - the script's comments had a typographic dash ("–", "—"), which Remote Compute's editor flags:
         the script is plain ASCII now, and a test holds it to the editor's own check (`PastedCode`);
       - the Inspector said a run goes to the image in Settings ("openscience:latest") while the session
         ran another (`verbinal-execution:0.0.2`, started before): it names the session's own image
         while one runs;
       - a hint's bubble on an open menu's item hid the submenu it was about (the person): the hint
         layout keeps bubbles off an open menu and where its submenus open (`UIHintLayout.menuZones`, a
         hard rule), the ring stays on the item;
       - Copy to CANFAR Storage… greyed out said nothing of why: it says storage has a project of that
         name.
       - After a relaunch, Open Project listed this Mac's projects alone: the list was read while the
         account's storage was still being checked, and not again when the answer came (tier 1, shown
         now). The store watches the storage sync's answer from sign-in and lists the projects again
         when it changes.
  3. **The result's actions:** Copy Values; Export… (figure of data, model and residuals with its
     provenance, PNG or PDF; values as ECSV or CSV; to the project in storage, or the Mac by choice); Open
     Product (the profile as a source); Show in Storage. The runs list gets them per row, Export All Runs…
     and Delete Run… (confirmed).
     - 3a, built 2026-11-09 and seen off screen: **Copy Values** (tab-separated with a header, the run's
       own names: `centre_1`…); **Show in Storage**, or **Show in Finder** for a project on the Mac (the
       run's folder); each product with **Save a Copy…** and Show. The kit's `AnalysisResultTable` writes
       one run's values (TSV, CSV, ECSV with the run's provenance as meta) and many runs side by side
       (for 3c); the result's rows read their order from it.
     - **Changed: no Open Product.** Spec Viewer draws one spectrum at a time and its text reader takes
       the flux column only, so the profile opened as a spectrum shows the data without the fit. The
       figure in Export… shows data, model and residuals together. Drawing the fit over the plot is the
       person's to decide.
     - 3b, built 2026-11-09 and seen off screen: **Export…** on a result (`AnalysisExportView`). A
       **figure** (`AnalysisFigure`) on every viewer's plate: the data as points, the model, the residuals
       beneath, axes titled by what the unit measures ("Wavelength (Å)", "Flux (erg s⁻¹ cm⁻² Å⁻¹)"), and a
       legend of what made it (analysis and version, run, band, each value it ran with, choices by their
       titles) and what it found (the result's own labels, each value ± σ with its unit), and what it ran
       with; PNG 2×, 4× or PDF, in its own figure style (`analysisExport`). **Values**: ECSV with the run's
       provenance in its header, or CSV, previewed. **Save to** the run's project (`products/<run>_figure.png`,
       `_values.ecsv`; in storage first), or a place on this Mac.
       - The Inspector's chart and the figure's are one view (`AnalysisFitChart`), in the screen's colours
         or the figure's ink.
       - `export_analysis_run` for assistants, from the same code; a proposal whose kind is where it
         writes (`addToStorage` into a project in storage, `filesOnMac` otherwise), as `create_spec_project`.
     - 3c, built 2026-11-09 and seen off screen: **the runs list**. Each run has its actions in sight
       behind a ⋯ menu (not a context menu, which hides them): Show Result, Show Code, Copy Values,
       Export…, Show in Storage or Finder, Delete Run…. **Export All Runs…**: one analysis's runs, a row
       each (`AnalysisResultTable.runs`), ECSV or CSV, previewed, into the project or Downloads.
       **Delete Run…** says in full what goes before the person confirms — the line, `runs/<id>/` and
       its products (`products/<id>_*`, the recipe's and those exported) — and removes the files first,
       so a file that cannot go leaves the run listed. In storage it goes through Verbinal's VOSpace
       client, logged as `delete_vospace_node`.
       - Assistants: `export_analysis_table` (kind by where it writes) and `delete_analysis_run`
         (destructive; `removeFromStorage` or `removeFilesOnMac` by where the project is: it waits unless
         the person allows that kind).
  4. **Verbinal's analysis code in Settings ▸ AI Compute ▸ Analyses:** version, where, unchanged or not
     deployed, Show in Storage, Remove… (asks; deployed again at the next run), older versions to remove.
     - Built 2026-11-09 and seen off screen (`AnalysisPackageRows`): the version this Verbinal runs, its
       folder, and what the home holds at it — this Verbinal's as deployed (by its manifest; each run
       checks every file), a different copy (the next analysis puts this one back) or none yet — and older
       versions left by earlier Verbinals. Show in Storage, Show Code… (Spec Viewer's sheet), Remove…,
       Remove Older Versions… (each confirmed, saying what goes), Check Again.
     - The deployer surveys and removes (`AnalysisDeployer.survey`, `remove`, a version's folder only); it
       lists the versions through a new `ComputeFolderListing`, so the existing fakes are unchanged.
     - Assistants: `get_analysis_package` (read; reads the person's storage) and `remove_analysis_package`
       (destructive, `removeFromStorage`: waits unless allowed).
  5. **Parity:** `get_analysis_code`, `export_analysis_run`, `export_analysis_table`,
     `remove_analysis_package`; the Show Code sheet openable. — Done with each step, plus
     `delete_analysis_run` and `get_analysis_package`; each in the catalogue, the change kinds, the parity
     document and its tests.

**Tier 3 — native analyses (everyone)**
- 3.1 `scripts/spec-golden/make_golden.py` and its fixtures; a golden test harness in VerbinalKit.
- 3.2 Spectrum ports: smooth, resample, line measures (live), Gaussian fit, quick continuum, find lines,
  redshift from lines, σ-clipped statistics.
- 3.3 Photometry ports: apertures with exact overlap, centroids, radial profile.
- 3.4 Periodogram, blackbody fit, cube region spectrum.
- 3.5 The no-account experience:
  - CANFAR analyses hidden behind one line (D15);
  - projects on the Mac;
  - *Move to CANFAR storage…* after sign-in;
  - the AX and `capture_view` checks of both states.
- 3.6 Acknowledgements in Legal and in the manual (BSD-3-Clause notices).

**Tier 4 — guidance**
- 4.1 `SpecAdvisor`, the suggestions list and `get_spec_suggestions`.
- 4.2 The guide rail from workflows, with hint pointing.
- 4.3 The two workflows rewritten and five new ones.

**Tier 5 — photometry**
- 5.1 Photometry mode: the image pane (reusing `FITSRenderEngine`), an image series by time and filter.
- 5.2 Apertures: the model, drawing and editing, circle marks offered as apertures, MCP.
- 5.3 CANFAR `phot_detect_sources`, `phot_light_curve`, `phot_calibrate`; the light-curve chart; the
  native periodogram on it.

**Tier 6 — radial velocities and SEDs**
- 6.1 CANFAR `spec_radial_velocity` and `spec_stack_epochs`; the RV chart.
- 6.2 `NEDClient` and `ned_photometry` in the Search area (D17), and the proposal to update the person's
  `cds_vizier_queries` guide. Then `sed_collect`, through the VizieR and NED clients (cached, few
  queries); the SED chart;
  native `sed_blackbody`; CANFAR `sed_fit`.

**Tier 7 — finishing**
- 7.1 Figures and tables.
- 7.2 Documentation: the manual chapter in English and French, the glossary, shortcuts, ARCHITECTURE.md,
  the area README, AGENTS.md if the tool-count wording changes, README, CHANGELOG.
- 7.3 QA handout 56. It covers:
  - Q1–Q6 signed out and signed in;
  - an unverified environment, a missing package, a shadowed package and a broken ABI;
  - both places, a cold session, offline;
  - an assistant doing each question alone.
- 7.4 Release 1.4.3, with one tag.

## Tests

- **VerbinalKit:**
  - units;
  - readers;
  - decimation keeps extrema;
  - `Spectrum1D`;
  - the cube region sum;
  - **golden parity of every native analysis**;
  - live measures within the frame budget (generous in CI).
- **Python:**
  - recipes against synthetic truth with calibrated σ;
  - edge cases;
  - the envelope schema;
  - `env.check` against fake environments: missing, too old, shadowed, broken import;
  - the self-checksum;
  - the CI job regenerates the golden fixtures and fails on drift.
- **Runner and engines:**
  - the same recipe as a session run and as a job gives the same envelope;
  - a job is collected after an app restart, and a failed job's log tail becomes the run's details;
  - cache keys and typed failures;
  - a reaped session and a request run twice (append-only, atomic products);
  - staging cleaned up;
  - a blocked analysis never sent.
- **Environment:**
  - the report from each layer;
  - the stale triggers;
  - the *Analyses* row and the chip for every state;
  - the image ranking (everything present, fewest missing, newer, used);
  - the install builds `--target` with the image's constraints, and never touches `~/.local` or the
    image's own versions;
  - an unmeetable constraint names the package and points to the recommended image;
  - an assistant's install applies only with the person's tick, otherwise it waits;
  - removing Verbinal's packages undoes an install completely.
- **Access:** `SpecAccess` for each account state, against what the Inspector shows (the one quiet line) and
  what `list_analyses` says (all, with reasons).
- **Advisor:** state → suggestions, as tables, including signed out (no CANFAR advertising).
- **MCP:**
  - catalogue parity and the tool map;
  - each schema equal to its descriptor;
  - the proposals' kinds.
- **UI:**
  - an XCUITest tour of Q2 signed out (live measures) and signed in (CANFAR fit);
  - `capture_view` checks;
  - the minimum window size.

## What the person's own guides require (third pass, 2026-11-04)

The person keeps standing rules for every assistant in Verbinal: their guide tools, read in full at the
start of each session. Six bear on this plan. What each changes:

- **`spectral_line_measurement_pitfalls`** (from a JWST NIRSpec replication). These become requirements of
  the analyses, native and CANFAR alike, each with a test:
  1. **σ comes from the per-channel error array**, never from the spectrum's scatter, whenever the file
     has one.
     - The scatter is used only when there is no error array, and the result says so.
     - **The advisor flags an inflated error array** (σ well above its local median inside the band): a
       ~9× inflation turned a "10σ line" into S/N 1.2.
     - Looking at data generates hypotheses; the errors adjudicate them.
  2. **Fits run on scaled parameters.** The flux is normalized (e.g. ×10²¹) and the wavelength fitted as an
     offset from the band's centre. Unscaled, a Gaussian fit mixes amplitudes near 1e-21 with wavelengths
     near 5, and diverged. A golden test fits a 1e-21 line.
  3. **The instrumental width is shown.** From the resolving power (`R`, from the header or the person), the
     instrumental FWHM is drawn at the cursor. A line narrower than it is "unresolved", never dismissed or
     accepted for narrowness alone.
  4. **The method is reported with the S/N.** A free-σ Gaussian gives a lower S/N than a matched narrow-band
     measure on the same line (2.9 against 6.2). The result card shows both, and error bars use the
     conservative one.
  5. **RA offsets wrap:** ((a − b + 180) mod 360) − 180. This is a kit function, used by apertures, cube
     regions and every offset in the sky; a test uses CRVAL1 −170.894 against RA 189.106.
  6. **Photometry checks for a pedestal.**
     - The background is always an annulus median, and is never left out.
     - Neighbours are rejected with the product's segmentation map when it has one (`segm.fits`, through
       DataLink).
     - The advisor warns when the background is a large share of the aperture sum. A mosaic's 21.5 nJy/pixel
       made a 0.91 nJy source read as 131 nJy.
- **`canfar_storage_and_network_facts`.**
  - On the session, `urllib` works where `curl` and `wget` are absent. Products are fetched straight to
    `/arc`, at about 45 MB/s for large files (13 MB/s measured for a 10 MB one, 0.4c).
  - Never staged through the Mac.
  - Storage room is read from `get_storage_quota`, never `disk_usage`, which reports the cluster's capacity.
    Quoted as 200 GB decimal.
- **`verbinal_three_tier_data_model`.**
  - The viewers cannot read CANFAR storage. A project kept in storage is shown from the Mac's cache, filled
    by the app's own storage client.
  - A source too large for the Mac is cut on CANFAR (the subcube bridge: a spectral window, or a region's
    spectrum), and only the cut travels.
  - A large cube in Q6 is extracted on CANFAR.
- **`storage_rules`.** Work goes to the person's storage, in a folder named for the work. This is D3, with
  the folder named from the project's title.
- **`headless_jobs_rules`.**
  - No headless job unless the person directs it; `run_code` always. The analyses use `run_code`'s channel
    only.
  - An Image Discovery probe is a headless job, so *Look inside* in Get Ready is the person's own click.
    An assistant never starts a probe unless the person asks.
- **`cds_vizier_queries`.**
  - CDS is reached only through `vizier_cone_search`, and only Verbinal's tools and CADC or VizieR mirrors
    may use the network. **SED collection is therefore VizieR catalogues only:** Gaia DR3, 2MASS, AllWISE,
    GALEX, Pan-STARRS and SDSS, cone-searched by the existing client, with every point's catalogue cited.
  - NED's new API (XWZK7V) waits on the person (D17).
  - Zero points (D6) come from Gaia DR3 through the same tool.

## Everything through Verbinal, and jobs for pipelines (fourth pass, 2026-11-04)

**Verbinal encloses every outside call.**
- CADC, CANFAR, VizieR and NED are each reached by a Verbinal client, which has a Verbinal tool.
  - An assistant never calls an outside service itself.
  - Recipes are Verbinal's own code, shipped with it: when one fetches from CADC on the session, Verbinal
    is the one fetching.
- **D17: NED comes in as a Verbinal client and tool.**
  - `NEDClient`, in the Search area, which owns the archive and catalogue clients, speaks NED's new API
    (XWZK7V).
  - Its tool is `ned_photometry`: a name or a position gives photometry rows, each with its band, its
    frequency or wavelength, its flux or limit, and its reference.
  - Spec Viewer's `sed_collect` uses it through a protocol, beside the VizieR client.
  - It is cached, and asks NED as little as it can (LFJZE3's lesson holds for NED too).
- The person's guide `cds_vizier_queries` says only CADC and VizieR may use the network. When NED lands,
  propose an update to that guide naming NED; such a change always waits for the person.

**Development tests through the app.**
- An outside service is reached during development the same way the product reaches it: through the
  running Verbinal's tools. For example, finding a DAO product is `search_observations`, not `curl`.
- The CANFAR spikes in 0.4 were run this way.

**Two ways to run on CANFAR, one recipe.** A recipe's code is the same either way (DRY); only how it gets
there differs.

| | Session run (`run_code`'s channel) | Job (a headless job) |
|---|---|---|
| For | one source, seconds to minutes (≤ 900 s) | many files, many sources, or long work |
| Example analyses | fit a line profile, template redshift, normalize a continuum, detect sources in one image | a light curve from 200 images, stacking 50 epochs, a variability search over a field, SED fits for a catalogue |
| Starts | at once, on the warm session | queued; minutes to hours (1 core, 1 GB starts fastest) |
| Lasts | while the person waits | across app quits and sign-outs; collected when Verbinal is back |
| Results | the envelope on stdout, products on `/arc` | the same envelope, written to `runs/<id>/result.json`; products on `/arc` |
| Kind | `allocationSessions` | `allocationBatch` |

- **`JobEngine`.** It sits beside `CanfarEngine` behind `AnalysisEngine`.
  - It launches the recipe stub as a headless job, using the existing Batch Jobs launch (`script`, ids,
    replicas for a sharded run).
  - It records the job with the run, and follows its phase.
  - On completion it **collects the result** from `runs/<id>/result.json` and the job's log.
  - A failed job gives its events and log tail as the run's *Details*.
- **What runs as a job.** A descriptor says `runs: .session`, `.job`, or `.either(above: N inputs or T
  seconds)`. The Inspector says which, and why: "200 images: runs as a job, about 20 min, results come back
  here".
- **Progress.** A job's recipe writes `runs/<id>/progress.json` ("117 of 200 images"). Verbinal reads it, and
  the activity bar shows it.
- **Who starts a job.**
  - The person, by pressing Run.
  - An assistant only when the person directs it (the person's `headless_jobs_rules`), and it says so in its
    `why`.
- **Get Ready covers jobs too.** A job needs an image launchable as headless. The check finds one with the
  requirements (`find_images_with_packages` with `type: headless`), or checks the analysis image is.
  Readiness says, for each analysis, whether it can run as a session run, as a job, or both.
- **Collecting is durable.** Unfinished jobs are watched again after a restart, as Remote Compute's runs
  already are (plan 30 K). A run never stays "running" for days.

**D9, re-read in this light: the science is tested through Verbinal.**
- The golden fixtures are made by the recipe package itself (`verbinal_analysis.golden`), run by
  Verbinal's `run_code` on the compute image: the same libraries and versions the analyses use.
- The JSON is committed. CI checks the Swift ports against it, with no Python in CI.
- The recipes' own tests run the same way during development, and as Get Ready's known-answer test in the
  product.

## Working the viewer (fifth pass, 2026-11-04)

The person's review, with the viewer on screen: "marks are not visible in the bottom widget… window in the
bottom widget? search and filtering by marks/labels? all the UI targets? MCP tools? translations?", then
"zoom in/out buttons alongside the Fit button? any other functionality visible and obvious for users?",
"use Norman principles for ux/ui — nngroup.com", "the export feature as cube and fits viewers have, the
whole and partial (selection)", and, of the first exports, "axis are missing".

**The design rules** (Don Norman, *The Design of Everyday Things*; Jakob Nielsen, *10 Usability Heuristics
for User Interface Design*, nngroup.com/articles/ten-usability-heuristics/), as this viewer applies them:

| Rule | In Spec Viewer |
|---|---|
| Visibility, discoverability | Every gesture has a control in sight: the drag tool (Move · Select Band · Mark Line), zoom −/+, Fit, Export, **?** |
| Signifiers, affordances | The overview's window has grips; the pointer turns to resize, hand or crosshair; the plot's pointer is a crosshair while a tool is armed |
| Feedback, status | "2 of 7" found; the mark picked out is heavier on the plot, in the strip and in the list, which scrolls to it; the export sheet previews the figure or the table and counts its points |
| Mapping | The list runs along the spectrum as the plot draws it (in GHz, the other way); ‹ › step left and right; the strip is the axis |
| Constraints, error prevention | Buttons are disabled where they cannot act; regions the sheet cannot export are not offered; the tools refuse with the reason |
| Consistency, standards | ⌘+ ⌘− ⌥⌘0 as in the FITS viewer; "Filter marks…" as in the image viewers; the FITS viewer's figure style and sheet, with Spec Viewer's own choices of it; Esc clears, then goes back to Move |
| User control, freedom | ⌘Z and ⇧⌘Z for marks added, renamed and removed (the person's; an assistant's are not on their undo stack) |
| Recognition rather than recall | **?** lists every gesture; search finds "Hα" from "Ha", "H alpha", or the place "656" |
| Flexibility, efficiency | Gestures and keys for the practised; tools and buttons for everyone |
| Minimalist design | The toolbar fits one line where it can — short tool names before it wraps; it wraps rather than cut a control |
| Recover from errors | "No marks here match." with Clear Filter; an export's problem said in the sheet |

**What was built:**
- The overview: marks (bands shaded, lines as ticks, labels at the top), the band, the window with grips;
  drag it, resize an edge, draw a new one, click to centre, double-click for all (`OverviewBrush`).
- The plot: labels in rows so none covers another (`MarkLabelLayout`); the marks not looked for faint;
  the drag tool; zoom buttons; **?**; the toolbar wraps on a narrow pane (`FlowLayout`, shared with Image
  Discovery's chips).
- The Marks list: the place in the unit shown; in order along the axis; search by words, kind and whose
  (`SpecMarkFilter`, its matching shared with the image viewers' filter: Greek letters by name, every word);
  ‹ ›; **In other sources**; ⌘Z (`SpecMarkActions`, one place for the view and the tools).
- Export: figure (PNG 2×, 4×, PDF) or data (ECSV for astropy, CSV), of the whole spectrum, the view, the
  band, around a mark, or a stretch (tools). The figure draws its axes in the theme's ink — drawn off
  screen, the window's "secondary" came out near white, the person's first exports had no axes — and
  serif is STIX Two, which has the superscripts the system serif lacks. Spectra keep their own choices
  (`specExport.*`): sharing the FITS viewer's, its transparent background made a dark-theme spectrum
  white on white, and the sheet's dark preview box hid it; a transparent figure is now previewed over a
  checkerboard, with a line on which ink suits which page. The table writer is in the kit
  (`SpectrumTable`) and reads back.
- One plate for every viewer's figure (`FigurePlate`; the person: "consistent form and attributes… missed
  app name? export context"): the title and what it is, with the file and when it was made at the top;
  the figure; labelled values — for a spectrum, what of it was exported (region, range); and "Exported from Verbinal" and its version. The FITS image, FITS table, Cube and Spec figures all use it, and serif is
  STIX Two on each.
- For assistants: `set_spec_view` `zoom`, `tool`, `markFilter`, `clearMarkFilter`, `stepMark`;
  `list_spectrum_annotations` `query`, `kind`, `author`, `allSources`; `get_spec_view` reports the tool, the
  filter and the marks' count; `export_spectrum` (proposal, `filesOnMac`). UI targets for every new control.
- French for every new string.

## Tier 1.5: opening spectra from Storage and Search (2026-11-08)

What is there:
- Research opens each file of a record in its viewer (plan 57).
- The FITS and Cube viewers send spectra. The router (plan 56) sends a FITS spectrum to Spec Viewer.

What is missing:
1. **Storage** offers *Open in FITS Viewer* on FITS files only. Two things are wrong with it:
   - Its name says the wrong thing for an `_x1d`, which the router sends to Spec Viewer.
   - An ECSV or CSV spectrum in storage cannot be opened at all.
2. **Search**: a spectrum product has no way to Spec Viewer.
   - The file that is the spectrum is not always the main one. TOI-1235's CALIBRATED plane (read through
     Verbinal, 2026-11-08) holds three science FITS files, `_flt`, `_x1d` and `_x2d`. Their `productType`
     is the same, and only the `_x1d` is a spectrum.
   - A rule by file name would be a guess, true for HST only.
3. **Assistants:**
   - `open_spectrum` opens a record's main file only, so the `_x1d` of TOI-1235 cannot be reached.
     The person reaches it by Research's Open In.
   - `open_vospace_file` cannot choose Spec Viewer.

The design:
- **A file is known by its headers, read where it is.**
  - `FITSContent.of(source:)` in the kit reads the headers of any byte source: a file on this Mac, or one at
    CADC over HTTP ranges (`RemoteCubeDataSource` and `getRange`, as iOS reads storage).
  - `PlaneSpectra.find` reads the headers of a plane's science FITS files, at most 8 at once, and answers
    which hold a spectrum. That is a few KB per file, never the files themselves.
  - The router's `fitsContent(url)` uses the same function: one reading.
- **Search's detail:** for a product whose `dataProductType` is `spectrum`, an **Open in Spec Viewer**
  button.
  - It is found as the detail opens ("Finding its spectrum…").
  - With one spectrum file, it is a button; with several, a menu naming each.
  - With none, it is disabled, and its help says why.
  - Pressing it keeps the file in Research, as the Files tab's download does: the observation joins
    Research if it is not there. Then the file opens in Spec Viewer, and the detail says what it is doing.
- **Storage's file menu:**
  - **Open**: by the router, in the viewer the file's content is for. It is named so: Verbinal cannot know
    the content before reading the file.
  - **Open In ▸ FITS Viewer, Cube Viewer, Spec Viewer** for a FITS file.
  - **Open in Spec Viewer** for a table Spec Viewer reads.
  - `onOpenFile` carries the viewer, as Research's does.
- **Tools:**
  - `open_spectrum` gains `file`: any file of the record kept on this Mac, as Research's Open In.
  - `open_vospace_file` gains `viewer` (`fits`, `cube`, `spec`) and opens a spectrum table in Spec Viewer.
  - A new read tool, `find_spectrum_files` (`publisher_id` or `row`): the plane's files, each with whether it
    holds a spectrum, from its headers, and whether Research keeps it. Then `download_observation` `file`
    and `open_spectrum` `file`, the person's steps.
- **Not in this slice:**
  - A cube's box or circle region as one spectrum (the next step of 1.5, with the Cube Viewer's marks).
  - The local file browser panel, which the plan's entry points do not name.

Steps:
1. Tests that fail today:
   - `open_spectrum` with `file`;
   - `PlaneSpectra` over a fake plane (spectrum, image, table, no headers);
   - Storage's open choices by kind.
2. The kit: `FITSContent.of(source:)` and `PlaneSpectra`; the router reads through it.
3. Search: `SpectrumFinder` (the network side), the detail's button, its states and help.
4. Storage: Open, Open In, Open in Spec Viewer, and `onOpenFile` with the viewer.
5. The tools; ChangeCatalog; AIGuideCatalog; the parity rows.
6. French; the manual (Search, Storage, Spec Viewer; en and fr); a look test; the guardrails; the iOS build;
   then commit.
7. Live, after the person rebuilds: TOI-1235 in Search ▸ Open in Spec Viewer opens its `_x1d`.

Checked against CADC through Verbinal's own client (a throwaway test, 2026-11-08): TOI-1235's four science
FITS files read in 1.8 s. CADC honoured the ranges (206), and no file was fetched whole. Only the `_x1d`
is a spectrum; the `_flt`, `_x2d` and `_raw` are images.

## Review of this plan (second pass, 2026-11-04)

What changed, and why:

1. **A file drop cannot follow the mouse.** Five-second polls, `/arc` propagation and cold starts make a
   live measurement impossible through CANFAR. → Native analyses do the live, interactive work for
   everyone. CANFAR does the heavy, authoritative and batch work.
2. **Two engines for one measurement would give two truths.** → One engine per analysis. A quick method
   and a full method are two analyses with two names. Ports are pinned to their libraries by golden tests,
   and runs record their engine.
3. **The no-account path was "view only",** too thin for students, outreach and a first look. → Native
   analyses: line measures, a Gaussian fit, aperture photometry, a periodogram, a blackbody, from the
   libraries astronomers already trust.
4. **Option 1 or 2.** → Option 2, chosen by the person: one open tile (D14), with the one quiet line for a
   signed-out person (D15).
5. **The plan trusted the image manifest for packages.** But it cannot see `~/.local`, which shadows the
   image (the reason `clear_user_site` exists), and an import that works can still compute wrongly. → Three
   layers of verification, a report, stale triggers, and fixes that are the person's.
6. **The first verification would cost a cold start of its own.** → It rides along with the first analysis
   that needs it.
7. **Recipe files in the person's home can be edited.** → The package checks its own files at import, and
   the app redeploys on a mismatch.
8. **A session can be reaped mid-run, and a request may run twice.** → Append-only runs and atomic products.
9. **Ports of BSD code need their notices.** → Acknowledgements in Legal and in the manual.
10. **The first pass mentioned the Notebook add-on.** → Removed. This plan depends only on Verbinal and
    Remote Compute.
11. **The tracer bullet stays on the riskiest path,** CANFAR, before the native tier.
12. **An assistant would see nothing of what is hidden from the person.** → `list_analyses` lists every
    analysis with its availability and reason.
13. **iOS, later.** The native analyses live in VerbinalKit, so a later iOS Spec Viewer gets them without
    a port. That is not a goal for 1.4.3.
14. **(D16) Installing with `--user` would change the person's own work too.** → Verbinal's packages go into
    its own folder for each image, constrained to the image's versions, and can be removed whole. The
    person's chosen image is always shown with what it lacks, beside the suggested ones.

## Decisions

D1–D13 were accepted as recommended on 2026-11-04. D14–D16 were the person's own choices. D18–D20 were
recommended and accepted on 2026-11-09, and D21, from the live check that day.

- **D1. Name and tile.**
  - **Recommended:** *Spec Viewer*, never locked, "Spectra, photometry & SEDs".
- **D2. Which analyses are native.**
  - **Recommended:** the list in "Native analyses": the cheap, well-defined, interactive functions of
    specutils, photutils and astropy.
  - Everything iterative, batch, data-heavy, or needing ephemerides or templates is CANFAR.
- **D3. Where projects go in storage.**
  - **Recommended:** `Verbinal-Analysis/<project>/` at the top of the home folder; another folder can be
    chosen for any project.
  - *Alternative:* inside `Verbinal-Results/analysis/`.
- **D4. A project on the Mac, and CANFAR analyses.**
  - **Recommended:** inputs are staged in `.verbinal/exec/scratch/<run>/` for the run and removed after it,
    said before the first run.
  - *Alternative:* CANFAR analyses only for projects in storage.
- **D5. What the recipes need.**
  - **Recommended:** numpy, scipy, astropy, specutils and photutils, at minimum versions in
    `requirements.json`, verified as above, and fixed through *Get Ready for Analyses* (D16).
  - *Alternative:* a Verbinal analysis image, which needs compute-image spec work.
- **D6. The reference catalogue for zero points.**
  - **Recommended:** Gaia DR3 synthetic photometry, then Pan-STARRS or APASS by band.
- **D7. Line lists.**
  - **Recommended:** curated lists in the repository, with sources cited; Splatalogue and NIST later.
- **D8. Collecting SED photometry.**
  - **Recommended:** in the app, through the Search area's clients, so it works without an account.
  - Narrowed on 2026-11-04 by the person's `cds_vizier_queries` rule: VizieR catalogues only.
- **D17. NED as a source of SED photometry — decided 2026-11-04.**
  - Every outside call goes through Verbinal's own client and tool. NED comes in as `NEDClient` and
    `ned_photometry`, beside VizieR.
  - See the fourth-pass section.
- **D9. CI for the science.** Re-read on 2026-11-04 (fourth pass): the golden fixtures are made through
  Verbinal on the compute image, and CI checks Swift against them. The first recommendation was:
  - **Recommended:** a GitHub Actions job (Ubuntu, pinned pip packages) that runs the recipe tests and
    regenerates the golden fixtures, failing on drift.
  - Reference data: synthetic, plus 2–3 public CADC spectra with published values. The person names the
    stars.
- **D10. iOS.**
  - **Recommended:** not in 1.4.3.
- **D11. The guide's default.**
  - **Recommended:** on for a person's first project, then as they leave it.
- **D12. Permission kinds for analyses.**
  - **Recommended:** the existing kinds.
  - *Alternative:* a new kind, "Run Verbinal's analyses", so the person can allow vetted recipes but ask
    for `run_code`.
- **D13. Warming compute.**
  - **Recommended:** opening Spec Viewer never starts a session. The first run says what it starts.
- **D14. One tile or two — decided 2026-11-04: one tile.** Spec Viewer is open to everyone, and the CANFAR
  analyses appear on the same screen once they can run.
- **D15. What a signed-out person sees of the CANFAR analyses — decided 2026-11-04: option (a).** One quiet
  line at the end of the Analyses list, "More analyses run on CANFAR — Sign in", with nothing else listed.
  An assistant still sees every analysis, with why it cannot run.
- **D16. Images and installing — decided 2026-11-04.**
  - Suggest the images that are ready, and let the person choose their own.
  - Show what is missing and what is ready for analysis.
  - Install what is missing when the person ticks the option.
  - All of it in one clear workflow: *Get Ready for Analyses*.
  - The plan installs into Verbinal's own folder for the image, constrained to the image's versions, not
    into `~/.local`.

- **D18. Where a run goes with no project open — decided 2026-11-09.** A run on CANFAR makes a project
  named after the spectrum's target, of what is open, and opens it; later runs go there too. (Not chosen:
  Run asking for a project first; one shared "Unsorted" project.)
- **D19. Changing Verbinal's own recipes — decided 2026-11-09: not in 1.4.3.** An edited copy in the
  person's home is found and deployed again, which keeps every number reproducible. To change one, the
  person takes it As Python and runs their copy in Remote Compute. Their own recipes as analyses: later.
- **D20. As Python opens in Remote Compute — decided 2026-11-09: yes,** beside Copy: in the editor, not
  run.
- **D21. Names in CANFAR storage — recommended 2026-11-09, in the live check; accepted the same day.**
  A name Verbinal writes keeps to what CANFAR storage can take: a project's name is its folder's, here
  and there alike, with "_" for a space and accents dropped ("NGC_6720_North"). (Not chosen: a pretty
  name in `project.json` over a different folder — two names for one thing, and a listing that reads
  every project to show them; "-" for a space — it runs together with a designation's own, "BD-17 63".)

## References: ADASS XXXVI posters (Perth, November 2026)

These are kept for later reference, as the person asked. The source is the poster browser at
`~/Downloads/spoters_adass26` (repository `szautkin/adass_26_posters`):
- abstracts are in `src/data/posters.json` (from Pretalx);
- the board photos' OCR is in `raw/ocr/` (`src/data/photo-map.json` maps photo → code).

Each poster's page is `https://pretalx.adass.org/adass2026/talk/<CODE>/`.

| Code | Poster | Authors | What we take | Where |
|---|---|---|---|---|
| VPGBBE | Exploring Roman Space Telescope Data in the Cloud: Integrating ipyaladin and Jdaviz in the Roman Research Nexus | T. Donaldson et al. (STScI) | Connected views (image ↔ spectrum ↔ table, selections synced); "any mix of point-and-click and scripting via a Python API" is our UI ↔ MCP parity; Jdaviz (Specviz, Cubeviz) is the closest reference tool | linked panels, entry points, parity |
| HTF7EV | grex: A Python Pipeline for SOFIA/GREAT Spectral Data Reduction | J. L. Verbena, C. Buchbender (Köln) | "One row, one spectrum": what is derived (masks, weights, metrics) travels with the spectrum; windows declared in physical units (velocity) and converted through each spectrum's own WCS; baselines guarded by automatic line detection; configuration only, stages rebuilt only when changed | `Spectrum1D`, bands in SI, continuum recipe, run cache |
| QWVPDJ | Modeling the sky in VLT/ESPRESSO spectra | S. Di Stefano, G. Lacopo | Running-median continuum/sky model; the zero-level problem in saturated absorption | continuum recipe, advisor rule |
| H3RAWD | The ALMA spectral line search is now online | F. Stoehr et al. (ESO, JAO, NAOJ, NRAO) | Detected lines made searchable, with honest caveats (wrong z guesses, incompleteness): "use your own scientific judgement" | redshift analyses return alternatives and confidence; accepting lines is the person's. (DER_SNR, a native measure, is Stoehr et al. 2008) |
| UULBVK | A reproducible workflow for multi-frequency radio continuum spectral mapping | C. Murugeshan, J. Collier (AusSRC) | Sanity checks that *warn*; uncertainty and goodness-of-fit products always; reproducible | advisor cautions, χ²ᵣ and σ on every fit, Copy as Python |
| WXZLEG | Disentangling AGN and stellar contributions to the Cosmic SED (GAMA, SWAG-X, EMU, eFEDS) | Kavin Kumar N R et al. (ICRAR) | SED from X-ray to radio in one view; "no single band or technique identifies all AGN" | SED mode, `sed_fit` |
| D3GNAM | A Configurable and Reusable Batch-Processing Pipeline for Time-Domain Astronomical Data | Linying Mi | Modular steps with defined inputs, outputs, parameters and quality metrics; provenance per step; rerun one stage | run model, runs table, Run again |
| XWZK7V | NED's new API | Xiuqin Wu (IPAC) | Use NED's new API: the old one is deprecated and misses data since Jan 2026 | `sed_collect` |
| LFJZE3 | VizieR versus increasing bot scraping | G. Landais, G. Mantelet, P. Fernique (CDS) | Be a good client: cache, few queries | `sed_collect`, `phot_calibrate` |
| CXU8Q3 | Astellum: A Morphological Feature Annotation Tool for Astronomy Outreach | Amy Tang, Junsheng He | Annotations kept in ICRS and reprojected; AI-assisted readings, *human-reviewed*; outreach users without accounts | marks, an assistant's marks reviewed, the native no-account path |
| U3X8EN | Beyond XMMGPT: Agentic AI for Science Operations Centres | A. Ibarra et al. (ESA) | The LLM orchestrates trusted scientific tools rather than reproducing them; schema validation, human oversight, provenance | typed analysis tools, not `run_code` |
| FPG39R | MANNA: an MCP Architecture for NOIRLab, NRAO, and additional Archives | Dan Gause | Structured MCP access improved efficiency for every model tested | tool design |
| QSYMQC | Bring Your Own Model: Treating AI as a Replaceable Part of the Science Platform | Serhii Zautkin | The data should not move; the model is a replaceable part | CANFAR next to the data in VOSpace; agent-agnostic MCP |
| CDFZ9G | How Should We Build the Next Generation of Science Platforms? | J. Ballester Arenas (ESA) | Bring the code to the data | CANFAR storage first |
| ZRC3FQ | The NEOCC Observations Analysis Tool | D. Oliviero, E. Alonso Peleato, F. Gianotto (ESA) | Interactive residual plots with filtering and statistics | residual panel under every fit |
| GHWH8H | A new CARTA controller for scalable deployment across regional centres | Angus Comrie | CARTA's spectral profiler as a reference for region spectra | Q6 |
| VTTC3P | VROOM-SBI: Amortized Bayesian QU-Fitting | P. Jagannathan, Arpan | Calibrated uncertainties, model comparison | σ calibration tests; later: polarization |
| SHQ98B | The FIFI-LS Pipeline at the SOFIA Data Center | Aaron Bryant | Science-ready products generated automatically | products; later: telluric |
| MNGQUJ | ATRAN_SDC — Modelling Atmospheric Transmission Spectra | Aaron Bryant | Telluric transmission models | later: a telluric overlay |
| L8WEQ3 | RAIL: Photometric Redshifts for LSST and Beyond | J. Scora et al. | Plug-in wrappers so algorithms fit one workflow; answers as PDFs | the descriptor (open/closed); later: photo-z |
| 8FYXLW | AstroPhot | Connor Stone | Forward-model photometry | later |
| 9ZAVQS | Visualizing Multiband Data in HSV Colour Space | Hansen Jiang et al. | Multiband display of spectral differences | later: photometry mode |
| XZAGQJ | ThumP! | Lukas Steinwender | Fast grids for inspecting many objects | later: light-curve triage |
