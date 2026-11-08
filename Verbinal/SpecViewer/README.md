# Spec Viewer

Spectra, photometry and SEDs, and what is measured from them (plan 55,
`docs/plans/55-spec-viewer.md`). Open to everyone, like the FITS and Cube viewers;
its CANFAR analyses appear once the person can run them.

- `Models/` — what a viewer holds: the sources open in it.
- `ViewModels/` — `SpecViewerModel`, app-owned (`AppState.specViewer`), so a
  spectrum survives leaving the screen and the tools steer what the person sees.
- `Views/` — the screen.

What is not here, and why:

- Reading a file into a `Spectrum1D`, the units and their conversions, are
  VerbinalKit's (`Sources/VerbinalKit/Spectral/`): pure, tested without the app,
  and shared with Search, the Cube viewer and, later, iOS.
- A file's marks are the Marks area's; a spectrum's are in its `.spectral` space.
- The analyses' catalogue, their runner and the contract every engine is held to
  are VerbinalKit's (`Sources/VerbinalKit/SpecAnalysis/`): one descriptor per
  analysis gives its form, tool, dispatch, provenance and manual row, and the
  viewer knows only `AnalysisRunner`, never an engine.
