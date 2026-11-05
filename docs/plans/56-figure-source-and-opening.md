# Plan 56: where a figure's data came from, opening from Research, and one export

**Status: parts A–C built and verified 2026-11-05 on branch `1_4_3`** (A 15ad4b23, B 4e7c4239, C after);
step 5 — the live check after the person rebuilds — is left. Planned the same day, after the person's
review of the latest exports.

Decided while building:
- Assistants keep naming the viewer: `open_local_file` routes FITS and cubes as before (its schema and
  the workflows that use `get_fits_spectrum` are unchanged), and `open_spectrum` opens Spec Viewer. The
  person's opens use the content router.
- The Storage and file browsers open FITS files through the router; CSV and ECSV files there still open in
  their apps — a text file is not taken for a spectrum by its extension alone.
- The cube's program is read from the `CubeModel` it holds, not stored again.
- Every export sheet reads in one order: what of it (region), the preview, the style, the save buttons.

The person said: "we miss the observation source, we should provide it for all three export flows
fits/cube/spectra … a file is not opening from the Research in the FITS, it just opens a tab and shows
the latest opened menu … review export, DRY it, fix that opening flow from Research to each of three
viewers; follow the patterns and the finite state machines we have here; plan properly each step."

## What was found

### 1. Opening from Research leaves an empty tab (a bug)

The path is: Research ▸ **Open in FITS Viewer** → `ResearchModel.openFile` → `onOpenFile` →
`AppState.openAstronomyFITS(url:)` → `dispatch(.openFITS)`. That sets `pendingFITSURL` (the `HandOff`
machine) and goes to the FITS screen. The screen takes the request in
`.task(id: appState.pendingFITSURL)`: it reads the URL, **sets `pendingFITSURL = nil`**, then awaits
`tabHost.openFile(url:)`.

- Setting the request to nil changes the task's id, and SwiftUI cancels the running task. The open now
  runs in a cancelled task.
- `FITSViewerModel.open` reads the file in detached tasks, which carry on, and then draws in
  `renderImageAsync`. That checks `Task.isCancelled`, finds it set, and drops the picture.
- The open still sends `.opened`. The tab's `DocumentMachine` says *open* with no picture, so the tab
  shows its empty state: Open and the recent files. That is what the person saw.
- The Cube screen takes `pendingCubeURL` the same way. Search's two hand-offs clear the request and then do
  synchronous work, so they are not hurt.
- The same route serves the Storage browser, the file browser and Finder's Open With (`onOpenURL`).

Two rules are broken:
- **Plan 38:** a machine's state is the truth. Here `.opened` was sent for a document with no picture.
- **One place per job:** the person's opens run in a view's task. An assistant's opens (`loadForAgent`)
  run on the app's own tab host. Two paths, one of them fragile.

Research also has no way to open a spectrum in Spec Viewer. A product picks FITS or Cube by a header
sniff (`fitsIsCube`). An `_x1d` opens in the FITS Viewer's table view, and the person must press **Open in
Spec Viewer** there.

### 2. Figures do not say where their data came from

The plates (plan 55, fifth pass) say what a figure is, the file, and when it was made. None says where
the observation came from:
- the archive (CADC);
- the collection and observation (HST · ofhjnq010);
- the publisher ID;
- or that the file is the person's own, in their CANFAR storage or on this Mac.

A figure in a paper needs it. The person's TOI-1235 and M31 exports show only the file name. Spec Viewer's
ECSV has `source: caom:…`, an identity, not the observation.

What is known, and where:
- `FileOrigins.identity(of:)` gives `caom:<record key>/<file>` for a file of a Research record,
  `vos:<path>` for one opened from storage, and a path otherwise.
- The Research record (`DownloadedObservation`) has `publisherID`, `collection`, `observationID`,
  `instrument`, `targetName`, `startDate`, and `cutout` for a cutout.
- The FITS headers have `TELESCOP`, `INSTRUME`, `DATE-OBS`, and often a program: `PROPOSID` (HST),
  `PROGRAM` (JWST), `RUNID` (CFHT).

### 3. The export code is three copies

| | FITS | Cube | Spec |
|---|---|---|---|
| Style type | `FITSExportStyle` | `CubeExportStyle` (same `Theme`, `FontKind`, `TextColor`, `stored()`) | `FITSExportStyle` with its own keys |
| Sheet controls | theme, font, text colour, scale, three toggles, three buttons | the same, written again | the same, written a third time |
| Preview box | dark box | dark box | dark box, checkerboard when transparent |
| Headless export for the tool | stored style, overrides, plate, Downloads, write | the same, written again | the same, written a third time |
| Request | `FITSFigureRequest` | `CubeFigureRequest` | `SpecExportRequest` |

### 4. Mark labels run off the plate

In the person's M31 figure, callout labels run past the plate's left and right edges. A label's offset
and size are in points on screen. Drawn over a figure that is smaller than the screen view, the labels
reach beyond the image.

## The design

### A. One way to open a file in a viewer

- **One router for the three viewers:** `AppState.open(_ url: URL, in viewer: ViewerKind? = nil)`, where
  `ViewerKind` is `.fits`, `.cube` or `.spec`.
  - With no viewer named, the file's content decides (`FITSContent`, below): a cube goes to Cube Viewer, a
    spectrum to Spec Viewer, an image or any other table to the FITS Viewer.
  - Text tables (CSV, ECSV) go to Spec Viewer.
  - When a cube could be read either way, the existing **Open As** sheet still asks.
- **The open is the app's job, not a view's.** The router navigates and opens on the app-owned host
  (`fitsTabHost`, `cubeTabHost`, `specViewer`), in a task the app keeps: one per viewer, so a newer request
  supersedes an older one. It is the path `loadForAgent` already uses for assistants, so the person and
  an assistant open the same way.
- **Retire the view-run hand-offs for files on the Mac.** `HandOff.openFITS` and `.openCube` stay for iOS,
  whose shell consumes them. The macOS FITS and Cube screens no longer consume them. `dispatch(.openFITS)`
  and `.openCube` call the router. Finder's Open With, the Storage browser, the file browser and Research
  all go through it.
- **The machine tells the truth.** `FITSViewerModel.open` sends `.opened` only after the picture is drawn.
  An open that is cancelled sends `.failed(cancelled)`, so a tab is never open with nothing to show.
  `CubeViewerModel.open` is checked the same way.
- **`FITSContent`, in the kit, reading headers only** (`FITSCube.parseStructure`), so a 2 GB image is never
  read to decide:
  - `cube`: what `FITSCube.findCubeHDUs` finds;
  - `spectrum`: an HDU a spectrum reader recognises. Each `SpectrumReading` gains
    `recognises(_ hdu:) -> Bool`, header-only, beside `read`: the reader knows its shape (open/closed);
  - `image` or `table`: otherwise.
- **Research's actions:**
  - The primary button names the viewer the content picks: **Open in FITS Viewer**, **Open in Cube
    Viewer** or **Open in Spec Viewer**.
  - An **Open In** menu offers the others where the content allows: any FITS file in the FITS Viewer, a cube
    in Cube Viewer, a spectrum in Spec Viewer.
  - Both are UI targets. `open_local_file` and `open_spectrum` already cover assistants.

### B. Where the data came from, on every figure and table

- **`ObservationSource`, one resolver**, `AppState.observationSource(for: url, headers:)`:
  - a Research file (`caom:`) → *CADC · <collection> · <observation ID>*, with the publisher ID, and
    "cutout of" for a cutout;
  - a storage file (`vos:`) → *CANFAR storage · <path>*;
  - any other file → *This Mac · <file name>*;
  - plus the program from the headers when there is one (`PROPOSID`, `PROGRAM`, `RUNID`).
- **The plate's footer gets a Source line** above the attribution, the same for FITS, Cube, the FITS
  table and Spec: "Source  CADC · HST · ofhjnq010 · ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010_x1d ·
  program 17204".
- **A spectrum's ECSV says it too:** `archive`, `collection`, `observation_id`, `publisher_id`, `program`,
  beside the existing `source` identity.

### C. One export

- **One style, `FigureStyle`** (Helpers, macOS), replacing `FITSExportStyle` and `CubeExportStyle`: `Theme`,
  `FontKind`, `TextColor`, the fields, `Keys(prefix:)`, `stored(keys:)` and `ink`. The Cube's
  `backgroundRGBA` is an extension in the Cube area. The keys stay `fitsExport.*`, `cubeExport.*` and
  `specExport.*`, so every choice the person made is kept.
- **One sheet chrome:**
  - `FigureStyleControls`: theme, font, text colour, scale, annotations, marks, transparent, and the line
    on ink and page;
  - `FigurePreview`: the checkerboard when transparent;
  - `FigureSaveButtons`.
  Each viewer's sheet keeps only what is its own: the FITS region, the Spec region and the data tab.
- **One headless export:**
  - `FigureOverrides` (`marks`, `annotate`, `dark`) applied to the stored style;
  - `FigureExport.toDownloads(plate, stem:, format:, scale:)` for the three tools.
  - The three request types keep their fields (the tools' schemas do not change) and share the overrides.
- **Labels stay on the plate.** In a figure, `MarkOverlay` keeps each label box inside the figure's
  bounds: it moves a label, never cuts it.

## Steps

Each step builds (macOS and iOS), passes its tests, and is checked on screen where it shows. Commits are
by part.

**Part A: opening (the bug first)**
1. A test that fails today: an open whose caller is cancelled must still draw. `FITSViewerModel.open`
   sends `.opened` only once drawn, and a cancelled open is `.failed`. The Cube is checked the same way.
2. `FITSContent` and `recognises(_:)` in the kit, with tests on the fixtures: an image, a cube, an `_x1d`,
   a 1D WCS image, an ESPaDOnS-shaped image, a plain table.
3. `AppState.open(_:in:)`: the router, one app-owned task per viewer, `dispatch` and `onOpenURL` through
   it. The macOS screens drop their `.task(id:)` hand-offs. Tests: the decision table; Research → each
   viewer → loaded (a picture, a cube, a source); a second request supersedes the first.
4. Research's buttons and the **Open In** menu; the Storage and file browsers through the router; UI
   targets; manual and parity rows.
5. Live check after the person rebuilds: Research → FITS (the M31 drizzle), → Cube, → Spec (TOI-1235's
   `_x1d`).

**Part B: the source**

6. `ObservationSource` and its tests: Research, storage, Mac, cutout, program.
7. The Source line on the plate for the four figures, and the ECSV fields. Look tests of each plate.

**Part C: one export**

8. `FigureStyle` replaces the two style types. Stored keys are unchanged: a test reads old choices.
9. `FigureStyleControls`, `FigurePreview` and `FigureSaveButtons` in the three sheets.
10. `FigureOverrides` and `FigureExport.toDownloads` in the three tools. The tools' tests are unchanged and
    pass.
11. Labels kept inside the figure, with a test of a label placed past the edge.
12. Manual (en/fr), French for new strings, plan 55's record; full suite; commit.

## Principles held

- **Finite state machines (plan 38).**
  - A tab's document is `empty → opening(stage) → open | failed`, and *open* means drawn.
  - A screen-to-screen request is a `HandOff`, taken once.
  - A viewer's open is an action of the app, not of a view's lifetime.
- **DRY.** One router, one content sniff, one source resolver, one plate, one style, one sheet chrome, one
  headless export.
- **Orthogonality.** Readers know their shapes. The router knows viewers, not formats. Views show state
  and do not run opens.
- **Design by contract.** The router answers why a file cannot open in the viewer asked, and never opens
  half.
