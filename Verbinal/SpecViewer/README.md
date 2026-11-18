# Spec Viewer

Spectra, photometry and SEDs, looked at (plan 55, `docs/plans/55-spec-viewer.md`; plan 69). Open to
everyone, like the FITS and Cube viewers. Projects and analyses are Remote Analysis's
(`Verbinal/RemoteAnalysis/`): a file looked at here goes into a project by Add to Project.

- `Views/` — the screen, `SpecViewerRootView`, composed of the workspace's panes.
- `Services/` — the Cube Viewer's spectra, sent here.
- `MCP/` — its tools, and the one implementation that Remote Analysis's twins of them share: each
  takes a screen (`WorkspaceScreen`), a workspace and its mode.

What is not here, and why:

- What both tiles work in is `Verbinal/SpecWorkspace/`: the sources open, the one selected, how they
  are shown (`SpecViewerModel`, app-owned as `AppState.specViewer`, so a spectrum survives leaving the
  screen and the tools steer what the person sees), and the panes.
- The chart is `Verbinal/SpectrumCharts/`: it takes a `SpectrumChartModel` and values, and names no tile.
- Reading a file into a `Spectrum1D`, the units and their conversions, are VerbinalKit's
  (`Sources/VerbinalKit/Spectral/`): pure, tested without the app, and shared with Search, the Cube
  viewer and, later, iOS.
- A file's marks are the Marks area's; a spectrum's are in its `.spectral` space.
