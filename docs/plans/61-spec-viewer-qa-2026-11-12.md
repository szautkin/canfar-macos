# Plan 61 — Spec Viewer: investigate the 2026-11-12 QA findings

**Date:** 2026-11-12 · **Build:** Verbinal 1.4.2, `84e4af51+` · **Session:** `3AB18AA8`

A live pass through Spec Viewer on the debug app. Five things looked wrong. Each task below is an investigation: say what the code is doing, whether that is what the viewer promised, and the smallest change that would make them agree. No fix in this plan until that is written down.

What already agreed, and is not a task: wavelength and flux conversion (SDSS nm/mJy against the file's Å and 10⁻¹⁷ erg s⁻¹ cm⁻² Å⁻¹; MIRI Jy to mJy by 1,000), line lists at z = 0 and z = 0.05, marks kept with the file, export of a CSV in the file's units, `find_spectrum_files` separating an HST `_flt` / `_x2d` from the `_x1d`, a missing file and an unknown flux unit refused, and zoom. `Betelgeuse_3` was closed for the extra files and opened again; its three sources and the two user marks were still there.

## T1 — Full-range echelle plot drops to the axis

**Seen.** Betelgeuse, CFHT ESPaDOnS `1525350i.fits`, Normalized, 37 orders, 369–1,048 nm, drawn across the whole range. The trace repeatedly falls to about 0. A 650–665 nm zoom still looks jagged because two orders occupy the same wavelengths.

**Look.** `RowsImageSpectrumReader.ascendingRuns` splits an order where the wavelength steps back. `SpecPlotFrame` asks `SeriesEnvelope.rendering` for each segment. `SpectrumPlotLayer.line` draws a column as a stroke from that column's lowest value to its highest, then joins the previous column's last point to this column's first (`SpectrumPlotView.swift`). On a full echelle range one pixel column holds a large stretch of an order.

**Decide.**

- Are the drops the column envelope (min to max), joins across a gap, or orders that `ascendingRuns` left in one segment?
- On the 650–665 nm zoom, are the two colours the alternating order colours (`segmentColours`, plan 59 U8), and is the jaggedness two orders drawn on top of each other?
- The live toolbar shows an "Orders" key only when there is more than one segment (`SpecPlotToolbar.ordersKey`). The publication figure (`SpecFigure`) has no such key. Say whether a figure of an echelle spectrum must carry it.

**Close when** a short note names the drawing that produces the drops, with one full-range and one single-order picture of `1525350i.fits`, and says whether the figure should explain the two colours.

## T2 — A result stays on the plot after the Spectrum pane is selected

**Seen.** With the radial-velocity result on show for Betelgeuse 2012-02-14, `set_spec_view` `panel: "spectrum"` left the plot labelled "Radial velocity, its band tinted", with a second trace. The plate footer named one spectrum and one date. Selecting the SDSS spectrum cleared it.

**Look.** `AppState.resultOverlay` follows `analyses.inspector.shown` and the selected source (`SpecResultOverlay.swift`). It does not follow `display.panel`. `SpectrumPlotLayer` draws that overlay and its key whenever `result` is set. `get_spec_image` copies `resultOverlay` onto the figure after `SpecFigure.make` (`SpecImageTool.swift`).

**Decide.** Is a result meant to stay on the plot until another result is shown, or only while the Result pane is showing? The key names the analysis; the footer does not say which trace is the other epoch. Say what the person and `get_spec_image` should see in each pane.

**Close when** the note says which pane owns the overlay, and whether the footer must name every trace on the plate.

## T3 — The selected band is in the caption and missing from the figure

**Seen.** HD 220057, `ocmv53020_sx1.fits`, view 640–670 nm, band 655–658 nm. `get_spec_view` and the image caption both reported the band. The picture had the Hα mark and no tint over 655–658 nm.

**Look.** The live plot fills `display.band` (`SpectrumPlotView`, before the segments). `SpecFigure.make` then sets `display.band = nil` before building the plate (`SpecFigure.swift`). `get_spec_image` still puts `display.band` in the caption, and its description says the picture includes "the band selected".

**Decide.** Whether clearing the band is deliberate (a mark's band is drawn, a selection is not) or the figure dropped a promise. If it is deliberate, the tool text and the caption should stop saying the band is drawn.

**Close when** the note quotes the line that clears the band and says whether the figure, the tool text, or both change.

## T4 — SPIRou `e` and a JCMT reduced file open as images

**Seen.** `open_spectrum` on Research files:

| File | What Spec Viewer made |
|---|---|
| `2362486e.fits` (CFHT SPIRou, Gl 251) | Image source, HDU `FluxAB`, 4,088 × 49 |
| `jcmth20260506_00030_01_reduced001_obs_000.fits` (JCMT ACSIS, 16293-2422) | Image source, 1 × 1, HDU 0 |

Neither became a plotted spectrum. An HST WFC3 `_flt` (128 × 128) becoming an image source is the path that already exists for a file with no spectrum; these two are the question.

**Look.** Readers, in order: `RowsImageSpectrumReader` (ESPaDOnS `COLn` wavelength rows), `TableSpectrumReader`, `WCSImageSpectrumReader` (`SpectrumFile.readers`). A file none of them reads is opened as an image from its header. `get_fits_header` on these two Research ids returned `observationNotFound` even though `open_spectrum` had the files; check whether that tool only sees a record's main file.

**Decide.** For each file, list the HDUs and say which reader should take a spectrum out of it, or that the file truly has none and the open should say why instead of a 1 × 1 image.

**Close when** each file has a one-paragraph verdict and, if a reader should take it, the header cards that reader would key on. No new reader in this task.

## T5 — `get_spectrum` returns more bins than `maxPoints` on an echelle spectrum

**Seen.** `get_spectrum` `maxPoints: 16` on the full Betelgeuse spectrum returned about one bin per order, ~36. The same call with `maxPoints: 8` on the SDSS coadd and `maxPoints: 6` on the MIRI spectrum returned exactly that many bins.

**Look.** `Spectrum1D.binned` (`Spectrum1D+Binning.swift`) shares `maxPoints` across segments by size, then `max(1, share)` so every non-empty segment gets a bin. Thirty-seven orders therefore exceed 16. The comment on `binned` says "at most `maxPoints`". `get_spectrum`'s description says the same (`SpecViewerTools.swift`).

**Decide.** The contract is either a global cap, or at least one bin per order with the tool text changed to say the answer can be longer. Say which, and what a caller who asked for 16 should receive on `1525350i.fits`.

**Close when** the note states the contract in one sentence and points at the `max(1, share)` line if that is what breaks the cap.

## Notes (2026-11-12, investigating; no fix yet)

### T3 — the band is cleared on purpose, for the wrong tool

`SpecFigure.make` (`SpecFigure.swift:66`):

```swift
var display = model.display
display.band = nil
```

Deliberate for the export plate: a selection is working state, not content, and the "Selected band" region already
is the band. But `get_spec_image` builds its picture with the same `make` (`SpecImageTool.swift:39`) — while its
description promises "the band selected" and its caption reports `band`. The figure dropped a promise only for
`get_spec_image`, which is meant to show what the person sees.

**Smallest change:** `SpecFigure.make(…, keepsBand: Bool = false)`; `get_spec_image` passes `true`, so its picture
tints the band as the screen does. Export, the export tool and the sheet stay as they are; the tool text and the
caption then hold.

### T5 — the cap is broken by one line

`Spectrum1D.binned` (`Spectrum1D+Binning.swift:35`):

```swift
let share = max(1, Int(Double(maxPoints) * Double(n) / Double(total)))
```

Every non-empty segment gets at least one bin, so 37 orders give at least 37 bins whatever `maxPoints` says; the
doc comment ("At most `maxPoints` bins") and `get_spectrum`'s description ("binned to at most `maxPoints`") both
promise a cap.

**Contract, proposed:** a global cap — at most `maxPoints` bins, always. While `maxPoints` is at least the number of
segments in range, bins stay segment by segment, the shares summing to `maxPoints` at most; below it, the segments
are binned together along the axis, as one list, and the answer says so (`merged: true`, "16 is fewer than the 37
orders: binned across them"). A caller who asks for 16 on `1525350i.fits` receives 16 bins of about 42 nm each,
every point of every order inside its bin — not 37, and no order left out.

### T4 — both files hold a spectrum no reader knows how to take

**`2362486e.fits` (CFHT SPIRou, Gl 251).** Thirteen HDUs: an empty primary, then four fibres (AB, A, B, C) of three
images each, all 4088 × 49 — `FluxAB`/`FluxA`/`FluxB`/`FluxC`, `WaveAB`…`WaveC`, `BlazeAB`…`BlazeC`. Each of the 49
rows is an order of 4088 pixels; its wavelengths are the same row of the matching `Wave*` image, not a WCS. No reader
pairs a flux image with a wavelength image: `RowsImageSpectrumReader` wants ESPaDOnS's `COLn` rows, the WCS reader a
spectral `CTYPE1`. So it opens as an image of `FluxAB`. **It holds a spectrum:** 49 orders, four fibres (AB, the
science fibre, first). A reader would key on `INSTRUME = 'SPIRou'` and, for each fibre X, an image `EXTNAME = 'FluxX'`
with an image `EXTNAME = 'WaveX'` of the same `NAXIS1` × `NAXIS2`; `BlazeX` divides out the blaze when a flat
continuum is wanted. Each row an order, as ESPaDOnS's: one segment per row.

**`jcmth20260506_00030_01_reduced001_obs_000.fits` (JCMT ACSIS, 16293-2422).** Seven HDUs. The primary is a cube of
1 × 1 × 7742: `CTYPE1 = 'RA---TAN'`, `CTYPE2 = 'DEC--TAN'`, `CTYPE3 = 'FREQ'`, `CUNIT3 = 'GHz'`, `CRVAL3 =
230.542881183586`, `CRPIX3 = 3871`, `SPECSYS = 'BARYCENT'`, `RESTFRQ = 230538000000` (CO J=2–1), `BUNIT = 'K'`; HDU 1,
`EXTNAME = 'VARIANCE'` (`HDUCLAS2 = 'VARIANCE'`), the same shape in K². The rest are provenance and per-pixel times.
`WCSImageSpectrumReader` takes only an image of one or two axes whose first is spectral, so the cube falls through to
the image path, which draws its first two axes: 1 × 1. **It holds a spectrum:** one pointing, 7742 channels along
axis 3. The WCS reader would take an image whose every axis but one has length 1, that one's `CTYPEn` spectral
(`FREQ`, `VRAD`, `VOPT`, `WAVE`…), with `CRVALn`/`CDELTn`/`CRPIXn`/`CUNITn`; σ as √ of a same-shaped
`HDUCLAS2 = 'VARIANCE'` extension; `RESTFRQ` and `SPECSYS` kept as facts (a velocity axis, the frame). Its
`SPECSYS = 'BARYCENT'` is a frame already applied — plan 59's facts read it as such.

Neither should open as an image: a 1 × 1 "image" says nothing true. Until a reader takes them, the open should say
which reader-shaped thing it found and could not use ("a SPIRou extracted spectrum: flux and wavelength in separate
images, which Spec Viewer does not read yet"; "a one-pointing cube along FREQ") rather than show an image.

### T1 — the drops are the data's own low points, drawn as each column's envelope

**The drawing.** `SpectrumPlotLayer.line` (`SpectrumPlotView.swift:374–384`): for `.columns`, each pixel column is a
stroke from its lowest value to its highest (`column.low`…`column.high`), joined to the previous column's last value;
a column with no points (`nil`) breaks the line. Each segment — each order, as `ascendingRuns` split them — is drawn
on its own, so nothing is ever joined across two orders. At full range, 369–1048 nm over ~750 columns, a column
holds ~280 points of an order, and its stroke reaches that stretch's lowest point.

**Which points.** In `1525350i.fits` (Normalized), 3,571 points lie below 0.1; 3,302 of them are inside orders, only
269 in an order's first or last 5 %. They are the spectrum's: the bluest orders, which are noise (order 0 alone has
1,274, down to −6.1); deep stellar lines (Sr II 407.8 nm, Na D); the atmosphere's bands (O₂ A at 760 nm, water near
931 nm). So the drops are neither joins across a gap nor orders left in one segment: each is a column whose stretch
holds a deep point, drawn as it is — a min–max envelope hides nothing. Since the flux range now comes from where the
spectrum has signal (plan 59 3.3), the noise orders no longer set the axis, and the drops read as what they are.

**650–665 nm.** Orders 26 (633.5–658.3 nm) and 27 (651.8–677.9 nm) both cover 651.8–658.3 nm; they are the two
alternating colours (`segmentColours`), drawn one over the other, and their slightly different normalizations and
noise make the overlap look jagged. True to the file.

**The figure.** The live plot keys the colours ("Orders", `SpecPlotToolbar.ordersKey`); `SpecFigure` does not, so a
reader of an exported echelle figure sees two colours and no word of what they are — two spectra, they might think.
**Proposed:** a figure of a spectrum with more than one segment says so in its legend ("Orders: alternate colours,
N orders").

**Pictures** (`get_spec_image`, build `84e4af51+`, 2026-11-12): [full range](61-pictures/t1-full-range.png) — the drops at
the bluest orders, Na D near 589 nm, the O₂ A band near 760 nm and water near 930 nm, nothing below the deep
lines' own values elsewhere; [one order](61-pictures/t1-single-order.png), 720–738 nm, order 30 (and a stub of 29
below 720.5 nm): every line drawn, the lowest point a real line near 0.37. Both carry the plate's legend and no word
of the colours.

**`get_fits_header` and `observationNotFound`.** Both records keep no main file (`mainFile: false`, empty
`localPath`): each has its one file as a file fetched by name (`files[]`). `get_fits_header` resolves a record to
its main file only (`AppState+FITSTools.resolveFITS` → `resolveAccessibleFileURL(for:)`, the record's bookmark or
`localPath`) and takes no `file` argument, so it answers `observationNotFound`. `open_spectrum` opened them because it
takes `file`, "any of its files on this Mac by name" (`AppState+SpecTools.specFileURL`); without `file` it would
have failed the same way. **Smallest change:** `get_fits_header` — and `get_fits_wcs` and `get_fits_spectrum`,
which share `resolveFITS` — take `file` as `open_spectrum` does, through one resolver of "a record's file by name,
else its main file", taken out of `specFileURL`.

### T2 — the overlay follows the run on show, not the pane

**The code.** `AppState.resultOverlay` (`SpecResultOverlay.swift:63–68`) is made from `analyses.inspector.shown` and
`specViewer.selected` alone; nothing in it reads `display.panel` or `analysesPart`. `SpectrumPlotLayer` draws it,
with its key, whenever it is set (`SpecViewerRootView.swift:113`), and `get_spec_image` puts it on the plate
(`SpecImageTool.swift:43`). Reproduced: `panel: "spectrum"` after a radial-velocity result, and the picture still
says "Radial velocity, its band tinted" with the 600–620 nm tint. And with the view at 720–738 nm, the key still says
so while its band is nowhere in sight. (Radial velocity draws no series — its overlay is its band and key; a second
trace comes from a fit's model, a continuum or a stack.)

**Which pane owns it — proposed: the Analyses pane.** A result is drawn while the Analyses pane is showing, in any of
its parts — the form (to see what Change and Run Again would change), the result, the runs (the one picked out) —
and not while the Source pane is: there the person is looking at the source and its marks, and a result they cannot
see the panel of should not be on its plot. `get_spec_image` draws what the screen draws, so it follows the same
rule. The key names the overlay only when something of it is in view.

**The footer.** It names the selected spectrum (Spectrum, Observed, Source) and nothing of the overlay. When a result
is drawn, the legend should say what it is, so that a reader of the figure can tell each trace: a "Result" entry —
the analysis, its sources by title and date ("Stack epochs · Betelgeuse 2012-02-14, 2012-09-26"), and its run id.

## Fixes (2026-11-13, the person: "so work on it" — every proposal as written)

Each fix began with a test of the finding. With the fix undone, each test failed for the finding's reason,
and each passes with the fix.

- **T5 — the cap.** `BinLayout` (kit) is the one rule for sharing bins.
  - When there are at least as many bins as segments, each segment with points gets one bin, and the rest
    go by size, largest remainder first, so the shares add up to `maxPoints`.
  - When there are fewer, the segments are binned together, along the axis, in equal stretches.
  - `Spectrum1D.binned` returns `Binned` (`segments`, `merged`). `get_spectrum` says `merged`, and so does
    `get_fits_spectrum`: `FITSSpectrum.binned` had the same `max(1, share)`. Its errors were still
    mean(σ)/√n, so they are now √Σσ²/n, as plan 59 S8 made Spec Viewer's.
  - The descriptions say "never more".
  - Tests: `SpectrumBinningTests` (16 asked of 37 orders give 16; overlapping orders merge by place on the
    axis; one large and five small segments asked for 10 give 10, not 14); `FITSSpectrumTests`.
- **T3 — the band.** `SpecFigure.make(…, keepsBand:)`: `get_spec_image` passes `true` and tints the band
  selected, as the screen does. Export still leaves it out. Test:
  `SpecExportTests.testTheViewersPictureKeepsTheBandAndNamesTheResult`.
- **T2 — the overlay.**
  - `AppState.resultOverlay` is drawn only while the Analyses pane shows, in any part.
  - Its key is drawn only while some of it is in view (`SpecResultOverlay.isInView`).
  - A figure with a result has a "Result" line in its legend: the analysis, its sources by name, its run.
    `get_spec_image` passes the overlay through `make`.
  - Tests: `AnalysisRunLoadingTests.testAResultIsOnThePlotOnlyWhileTheAnalysesPaneShows`, and the T3 test.
- **T1 — the colours.** A figure that shows more than one order says so in its legend ("Orders: 3, in
  alternating colours"), counting the orders in the stretch shown. Test:
  `SpecExportTests.testAnEchelleFigureSaysWhatItsColoursAre`.
- **T4 — the two files.**
  - `get_fits_header`, `get_fits_wcs` and `get_fits_spectrum` take `file`. One resolver,
    `AppState.withRecordFile` (a record's file by name, else its main file), serves them and shares its
    message with `open_spectrum`.
  - Without `file`, a record with no main file says which files it has.
  - Neither a SPIRou `e` file nor a JCMT one-pointing cube opens as an image any more. Spec Viewer says
    which shape it found (`SpectrumFile.shapeNotRead`: separate flux and wavelength images of one size;
    a cube with every axis but one of length 1, that one spectral). New readers for them are a decision
    still to make.
  - Tests: `SpectrumShapesNotReadTests` (kit);
    `SpecEntryPointsTests.testTheFITSToolsReachARecordsFileByNameAsOpenSpectrumDoes` and
    `testAOnePointingCubeIsSaidNotOpenedAsAnImage`.
- **Manual** chapter 17, in English and French: the result over the plot follows the Analyses pane, and
  a figure says its orders.

Results on 2026-11-13:
- the app suite: 2668 tests, 0 failures, 1 skipped (`ProbeScriptRunTests`, plan 63 D3);
- the kit: 541 tests, 1 skipped;
- the iOS build succeeds;
- no warnings, and the string catalogue is unchanged by the builds.

The file guardrail stopped `AppState+FITSTools.swift` at its ceiling, so the resolver lives in
`AppState+RecordFile.swift`.

### Live pass (2026-11-13, build of 19:01, the same calls as the QA report)

- **T5 — pass.** `get_spectrum` `maxPoints: 16` on `1525350i.fits` gives 16 bins, `merged: true`, about
  42 nm each, and their points add up to all 213,578.
- **T3 — pass.** View 650–665 nm, band 655–658 nm: `get_spec_image` tints the band (the HD 220057 file
  was not open; Betelgeuse stood in).
- **T1 — pass.** The same picture's legend says "Orders: 2, in alternating colours" (orders 26 and 27).
- **T2 — pass.**
  - The fit `20261112-133245-1add` on show, with Analyses open: the plot has its band and its key, and
    the picture's legend says "Result: Fit line profile · 1525350i.fits · run 20261112-133245-1add".
  - Source pane chosen: no overlay, key, legend line or caption entry.
  - Analyses open at 720–738 nm: no key.
- **T4 — pass.** `open_spectrum` on the JCMT file answers "It holds a spectrum as a cube of one
  pointing, 7,742 channels along FREQ on axis 3: Spec Viewer does not read that shape yet". On
  `2362486e.fits` it answers "…as separate images, its flux in FluxAB and its wavelengths in WaveAB, 49
  orders each…". The window shows the same in its problem banner.
  - The FITS tools' `file` argument was not called live: this assistant client still holds the tool
    list from before the rebuild, so it needs a reconnect. `SpecEntryPointsTests` covers it.

## Readers (2026-11-13, the person: "we want readers!!! yeas!!")

Two readers join `SpectrumFile.readers` (kit). Each is one new file, and nothing else changes.

- **`SeparateImagesSpectrumReader`: CFHT SPIRou `e` files.**
  - It reads a `Flux<fibre>` image with the `Wave<fibre>` image of its size, a row an order.
  - Each fibre gives two choices: "divided by its blaze" (the blaze scaled to its median over the image,
    so the orders keep their levels), which is the default, and "as extracted". AB comes first.
  - The observation's facts come from the primary and the flux image. The wavelength images carry their
    calibration's header ("Engineering", ALIGN).
  - nm comes from the instrument (as before, `SpectralUnitGuess`).
  - Vacuum is taken from the pipeline's documentation: `SpectrumHeader.documentedMedia`, said as
    "vacuum — what SPIRou's pipeline, APERO, writes by its documentation". It is not measured, as
    ESPaDOnS's air was. `takenMedium` serves both lists.
  - The frame is taken as observed, with the BERV said: "as observed — its BERV, 7.690 km/s, is not
    applied".
- **`OnePointingCubeSpectrumReader`: JCMT ACSIS reduced spectra.**
  - It reads an image of three or more axes, every axis but one of length 1, that one spectral.
  - It goes through `Spectrum1D.fromCube`, the Cube Viewer's own path, which now also takes the reader,
    the HDU and σ. `SpectralWCS.fromHeader` now takes any axis.
  - σ is √VARIANCE, from a same-shaped image (`HDUCLAS2` or `EXTNAME`), which is not listed as a
    spectrum.
  - `SPECSYS` BARYCENT or HELIOCEN, with `VELOSYS`, is the frame already applied.
- **A frequency, wavenumber or velocity cube's medium** is vacuum (c/ν), no longer "not said".
  `SpectrumFile.readerVersion` is now 3: reuse keys move, so earlier runs are not reused for data now
  read otherwise.
- **The refusal** (`shapeNotRead`) stays for a pair or cube its reader cannot read: wavelengths that are
  none, or a velocity axis with no rest frequency.
- **Fixtures**, cut from the real files, with real values and headers trimmed to the cards read:
  `spirou-2362486e-cut.fits` (107 KB: rows 1, 25 and 49, every 32nd column, all 12 images) and
  `jcmt-acsis-co21-cut.fits` (17 KB: channels 3300–4299 with the VARIANCE). The expected values were
  worked out from the original files, outside the code under test.
- **Tests:** `SeparateImagesAndCubeReaderTests`, the updated `SpectrumShapesNotReadTests`, and
  `SpecEntryPointsTests.testAOnePointingCubeOpensAsItsSpectrum` (it now opens). Each failed with the
  readers taken out of the list.
- **`open_spectrum`'s description and the manual** (chapter 17, English and French) list the two new
  formats.

### Readers: tests and on screen (2026-11-13)

- **Tests.** The kit passes: 545 tests, the one opt-in test skipped. The app suite passes: 2668 tests, 0
  failures. It ran overnight with the screen locked, so 67 on-screen tests skipped; their 23 classes
  were run again with the screen on, and all 103 tests passed with none skipped. The iOS build succeeds.
  The only skip left is `ProbeScriptRunTests` (plan 63 D3).
- **SPIRou `2362486e.fits`, on the rebuilt app.**
  - It opens as Gl251: 49 orders, 955.80–2515.79 nm, 200,312 points, eight choices with "AB, divided
    by its blaze" first.
  - Its facts are vacuum (APERO's documentation), nm (SPIRou), and as observed (BERV 7.690 km/s not
    applied), each taken and said.
  - Over the whole range, the orders join into one continuous shape, with the telluric water bands near
    1.4 and 1.9 µm at zero.
  - At 1595–1615 nm the two overlapping orders lie on one another: the blaze's scaling keeps them level.
- **JCMT `jcmth20260506_00030_01_reduced001_obs_000.fits`.**
  - It opens as 16293-2422: 7742 channels, 230.425–230.661 GHz, σ from VARIANCE.
  - It is "Already corrected: barycentric, −12.674 km/s".
  - The CO 2–1 line shows its self-absorbed double peak, about 17 and 20 K.
- **Left for the person.** The flux axis says "Relative flux" for a spectrum in K. `FluxUnit` knows no
  temperature, so the file's K is shown as relative and said so. The proposal is a temperature unit
  that keeps K on the axis ("Temperature (K)", TA* when `TEMPSCAL` says so), with no conversion to
  flux.

### A radio spectrum on its temperature scale (2026-11-13, the person: "what would a scientist want?")

- **K is known.** The kit's `PhysicalUnit` has a kelvin dimension; "K" (and "mK", with its prefix)
  parses to a flux unit of kind `.other` that is a temperature (`FluxUnit.isTemperature`). It converts
  only within its kind and never to a flux, which would need the telescope's beam and efficiencies.
- **The scale comes from the file.** `Observation.temperatureScale` holds `TEMPSCAL` ("TA*" for JCMT).
  The y axis and the figure's legend name it: "Antenna temperature TA* (K)"; "Main-beam temperature
  Tmb", "Radiation temperature TR*", or "Temperature" when the file names none, never guessed.
- **No T<sub>mb</sub> or Jy offered.** The JCMT file gives only ETAL (0.90), not η<sub>mb</sub>.
- **Tests:** `FluxUnitTests.testATemperatureIsKeptAsOneAndNeverTakenForAFlux`, the JCMT reader test
  (TEMPSCAL, no BUNIT assumption; the fixture was re-cut to keep TEMPSCAL, ETAL, MOLECULE and TRANSITI),
  and `SpecExportTests.testARadioSpectrumIsOnItsTemperatureScale`. Kit 546 (1 skip), app 2668 passed
  (1 skip, Python), iOS builds. French added; manual chapter 17, English and French.
- **Next, for the person to decide:** a velocity axis. Km/s from `RESTFRQ` in the radio convention, in
  the file's frame, LSRK as the source's (`SSYSSRC`), and the line from `MOLECULE` and `TRANSITI` ("CO 2
  - 1"). This would be its own plan.
