# The spectrum workspace

What Spec Viewer and Remote Analysis both work in (plan 69): the spectra, images and photometry open,
the one selected, and how it is shown. One class, `SpecViewerModel`, and each tile has its own
(`AppState.specViewer`, `AppState.remoteAnalysis.workspace`), so a file looked at in Spec Viewer is in
no project.

- `Models/` — the sources open (`SpecSource`, `SpecItems`), one named by a key (`SpecSourceKeys`), what
  is said of a source, the export.
- `ViewModels/` — the workspace and its marks' actions. It names no project: it says that something
  changed through one hook, `changed`, which Remote Analysis's project session sets.
- `Views/` — the panes both screens are made of: the sources list, the plot pane and the source pane,
  with their parts. Their control ids take the screen's prefix (`controlIDPrefix`).

It names no analysis and no project but what `ArchitectureBoundaryTests` still lists, a list that only
shrinks. The chart it shows is `Verbinal/SpectrumCharts/`.
