# Plan 90 — Spec Viewer on iPhone and iPad

**Date:** 2026-11-29. **Branch:** `ios_1_4_3`, from `main` at `v1.4.3` (`5423f0c2`). **From:** "let's work from
main on the [i]os_1_4_3 as well, and add the spectra viewer there? can we; plan and execute" (the person).

Yes: plan 55 D10 kept Spec Viewer Mac only for 1.4.3, and left iOS room to follow. The spectra are already read by
VerbinalKit, on both platforms (`SpectrumFile.read`, its readers, units, gzip; the kit's tests run on the iOS
Simulator in CI). What is Mac only is the screen around them.

## Decisions (taken as recommended; the person can change any)

- **D1. A fifth place, Spec**, after Cube: a tab on iPhone (five fit, before "More"), a row in the iPad sidebar.
  No account needed, as for FITS and Cube.
- **D2. Review, not work.** The iOS app is for checking, reviewing and verifying away from the Mac (plan 47).
  Spec opens spectra and shows them: the plot by touch, its units, ±1σ, line lists at a redshift, the spectra open,
  what was read of each, a figure to share. Not on iOS: marks made on the phone, projects, Remote Analysis, assistants,
  images and photometry as analysis inputs.
- **D3. Opening.** Spec's Open sheet takes FITS, CSV and ECSV files and their gzip, from Recent, this device, your
  storage or Files. A FITS file's page, in FITS, offers **View the Spectrum** when the file holds one (an `_x1d`, a
  one-dimensional image).
- **D4. One model.** iOS uses the Mac's `SpecViewerModel` (`AppState.specViewer`) and the chart's drawing
  (`SpectrumPlotLayer`, its cursor and frame). iOS gets its own screen and touch input, in `Verbinal/iOS/Spec/`.
- **D5. Shared files change only by platform guards.** Shared code is guarded with `#if os(macOS)`, or moved out of a
  guard when iOS needs it (`FigureStyle`, `FigurePlate`). The Mac's behaviour stays as it is. The Mac build is
  unchecked until the person says to check it: iOS work is checked by the iOS builds and the kit's tests.
- **D6. Version.** The iOS app takes `main`'s 1.4.3 (20). iOS 1.4.1 was build 18, and each platform counts its builds
  apart.

## Phases

0. **The shared code compiles for iOS.** `SpectrumCharts/` and `SpecWorkspace/` are built in the iOS target, except
   the Mac's export sheet (`SpecExportView`). The plot's Mac input (`ScrollCaptureView`, its `NSMenu`) and the
   overview's pointer shapes are guarded. `FigureStyle` and `FigurePlate` are made to compile on iOS.
1. **The place.** `AppState.iOSDashboardTab.spec`, with its title and icon, in the shell: empty, with **Open…** and
   the recent files; locked never.
2. **The screen.**
   - The plot: pinch to zoom, drag to move along the spectrum, double-tap to see it whole, touch and hold for the
     readout (wavelength, flux, σ).
   - The overview strip.
   - The toolbar: the spectra open, the spectral and flux units, ±1σ, the line lists and z.
   - **About This Spectrum**: what was read. (Changed the same day, below: Verify, in Adjust.)
3. **Opening.** The Open sheet and the storage browser take Spec's files when Spec asks. A file from storage downloads
   first, and a FITS file's page offers View the Spectrum.
4. **Share a figure.** `SpecFigure`, rendered as PNG and shared through the share sheet.
5. **Words.** French for every new string; the CHANGELOG under [Unreleased] for iPhone and iPad.
6. **Checks.** The iOS build (Simulator); `VerbinalIOSTests` for the new rules (which files Spec opens); VerbinalKit's
   spectrum tests. Then the person, in the Simulator and on a device.

## Status

**2026-11-29: phases 0–6 built.** The iOS app builds for the Simulator with no warnings. The tests pass:
`VerbinalIOSTests` 58 of 58, including the new `SpecFilesTests`, and VerbinalKit's 15 spectrum classes on the
iOS Simulator, 118 tests (3 skipped: `UnitMachineTextTests` needs Remote Analysis's fixtures). CI's iOS kit step
now runs 14 of those classes. It leaves out `UnitMachineTextTests`, which is the Mac's.

**As built:**
- **Phase 0.** `SpectrumCharts/` and `SpecWorkspace/` are in the iOS target, except `SpecExportView`,
  `SpecWorkspacePanes` and `SpecMarksSection` (the Mac's screen). Guarded for the Mac: `ScrollCaptureView` and the
  plot's `NSMenu`, and the overview's pointer shapes. Made to compile on both platforms: `FigureStyle` (its
  `FigurePreview` and save buttons stay on the Mac), `FigurePlate` (STIX checked by `UIFont` on iOS), and
  `Color.windowBackground`. `AppState.specViewer` is outside the Mac's block.
- **Phases 1–4** are in `Verbinal/iOS/Spec/`:
  - `iOSSpecViewer`: the screen, and `iOSSpecPicture`, the figure shared as PNG.
  - `iOSSpecControls`: the units, ±1σ, smoothing, lines and z.
  - `iOSSpecFiles`: which files Spec opens.
- **The plot's touch input** is in `SpectrumPlotView`, under `#if os(iOS)`: pinch, drag, double-tap, and touch
  and hold for the readout.
- **The shell:**
  - `.spec` is a place.
  - `openSpectrum` opens a device file at once, and downloads a storage file first.
  - `viewSpectrum` sends an image to FITS, and refuses photometry, saying it is the Mac's.
  - A table picked anywhere goes to Spec.
  - A local FITS file goes by `AppState.fitsContent`.
  - Deleted files close their spectra.
- **Opening:** the Open sheet and the storage browser take `iOSOpening` (`.fits` or `.spectra`). The samples
  show for FITS and Cube only.
- **The file's page:** View the Spectrum, when `FITSContent.of(hdus)` is `.spectrum`.
- **Words:**
  - 20 new strings with French. Two replaced ones are removed: the menu's sign-in and sign-out lines now name
    Spec.
  - The welcome card has a Spec row. `WelcomeTests` lists it: the card's rows changed by design.
  - `WelcomePreferences.currentVersion` stays 1, since the Mac shares it.
- **CHANGELOG:** "[Unreleased for iPhone and iPad]".

**As FITS and Cube, 2026-11-29** (the person: "why there is no close button for spectra?", then "no, be
consistent and make as for cube and FITS viewers"):
- **The bar:** Spec's title is `iOSViewerTitle`: the spectra open, Open…, and File Page, which opens Verify. Then
  Share, Adjust and ✕.
- **Adjust** (`iOSSpecControls`) is a sheet like Cube's, with the same detents: Display (units, ±1σ, smoothing),
  Lines (the lists, air or vacuum, z with cz) and Verify (`SpecSourceDetail`).
- **Gone:** the row of controls over the plot, the About button and sheet, Close All, and the line of gesture
  words.
- **A tap on the plot** (`SpectrumPlotView.onTap`, after a double-tap is ruled out) hides the navigation and tab
  bars and the status bar. The spectrum then takes the screen.

**Open:**
- **The person, in the Simulator and on a device:**
  - The gestures: pinch against drag, and touch and hold against the tab bar's swipe.
  - The controls' row on a narrow iPhone.
  - A storage download.
  - The shared figure.
- ~~**The Mac side is not built.**~~ Built and checked, 2026-11-29, at the person's word ("1 yes"). The shared
  files changed only by platform guards: `SpectrumPlotView`, `SpectrumOverview`, `SpecFigure`, `FigureStyle`,
  `FigurePlate`, `PlatformHelpers`, `AppState`. The Mac app builds with no warnings in them. The 32 classes that
  cover them pass, 234 tests with none skipped: Spec Viewer, Remote Analysis, figures, layouts and parity.
- ~~**A sample spectrum.**~~ Done, 2026-11-29 (the person: "2 yes").
  `Verbinal/iOS/Samples/GN-z11-JWST-NIRSpec-spectrum.fits` (5,760 bytes) comes from the GN-z11 cube sample, so it
  has the same public data and credit:
  - The mean of the 13 spaxels within 2 pixels of where Hγ peaks in a line-minus-continuum map, at the field's
    centre.
  - All 80 channels, 5.011–5.063 µm, with the cube's own spectral WCS (`WAVE`, vacuum).
  - No σ, as the cube has none.
  - Its HISTORY says this, and its CHECKSUM and DATASUM hold.
  - Spec's Open sheet lists it; FITS and Cube's sheets list the image and the cube (`iOSSample.place`).
  - `SamplesTests` hold it to the rules of the other two: Hγ at z = 10.6 stands above the continuum, and it is
    read as vacuum, with no σ.
- **Out of scope here (D2):**
  - A cube's pixel spectrum from iOS Cube into Spec.
  - CSV and ECSV as document types, for Open in Verbinal from other apps (`Info-iOS.plist` declares FITS
    only).
