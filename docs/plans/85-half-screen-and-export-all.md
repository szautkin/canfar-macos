# Plan 85 — half a laptop's screen (D5), and Export All for everything that is yours (D6)

**Date:** 2026-11-26. **Branch:** `1_4_3`. **From:** [plan 84](./84-qa-83-fixes.md)'s D5 and D6, the person's
notes in QA 83 ([`H-2026-11-25-1830`](./83-qa/reports/H-2026-11-25-1830.txt), G3 and G9); "work on them" (the
person, 2026-11-26).

## Status, 2026-11-26

- **D5 done:** `a2ef7439`. **D6 done:** the commit after it. Both with their tests; the gates green (the Mac
  suite, the kit, iOS).
- **Seen on screen:** in [QA 84](./84-qa/README.md), which had not started: its Q-D5 to Q-D6b.

## D5 — one least width, half a laptop's screen

**The note:** "Minimum app width on a macOS laptop should be half the screen width, and all sub-screens should
respect it (currently they do not)."

**What the code said:** Home let the window narrow to two tiles (460 points); every other screen stopped at 900,
and leaving Home widened a narrower window (`MainWindowMinimum.swift`).

**The work:**

- **One least width, 720 points, on every screen** (`MainWindowSize`): half a 13-inch MacBook Air's 1470, less
  the gaps of macOS's tiling. Two Verbinal windows, or Verbinal and another app, side by side. The widening on
  leaving Home goes: nothing is narrower than every screen allows. Home shows three tiles a line at 720.
- **Every screen laid out at 720 × 600, in a real window, with what a person has open** — signed in, a cube with
  a mark, a FITS image, a spectrum in Spec Viewer and in Remote Analysis (`HalfScreenLayoutTests`): no screen
  takes more than 720; no split view is wider than its room; no control reaches past its pane or the window.
  What that found:
  - **Spec Viewer and Remote Analysis:** their three panes' least widths were 170 + 360 + 220, with two dividers
    752. Now 150 + 310 + 250 (`SpecPanes`), 712.
  - **Remote Analysis's side pane, the first time it shows in a launch,** kept the width it was first laid out
    at — 250 — until the window was next resized: in a 220-point pane, centred and cut at both edges. Laying it
    out again, or letting it fill its pane, did not help; a pane of 250 does.
  - Search's data train scrolls sideways at 720, as it was made to: not a finding. The test reads what a scroll
    view holds against its content, and its scroll bars as its own.
- **The layout tests' helpers in one place** (`VerbinalTests/Helpers/LaidOut.swift`), shared with
  `ViewerLayoutTests`.
- **Sheets:** none on the main window asks for more than 720 (Observation Detail, Image Content Discovery and
  its two logs ask 720). Session Logs (860) opens from Settings, not the main window.
- **The manual,** en and fr (`01-getting-started.md`): the window narrows to half a laptop's screen, on every
  screen; Home's tiles five, four, then three a line.

**To see on screen (QA 84, Q-D5 to Q-D5c):** every screen at the window's narrowest; Remote Analysis's Analyses pane the first
time after a launch; with System Settings ▸ Appearance ▸ Show scroll bars ▸ Always, Home's and Portal's scroll
bars are in sight (the test host draws them just past the edge, at every width — 1178 too — so it is not D5's;
seen once on screen before anything is changed).

## D6 — Export All… for everything that is yours

**The note:** "File ▸ Export All… currently only includes Research and Search. User suggests expanding Export
All… to include other user-created data in Verbinal: Remote Analysis projects (and runs/notes), Workflows,
image/cube/spec marks & sky bookmarks, AI Guide customizations (custom guide tools, tool description
overrides, session instructions), added container images, and optionally Portal launch defaults / recent
launches / batch & Remote Compute history."

**What the code says:** the storage sync already lists the person's work, one collection each, owned by its
area (`StorageKindCatalog.work`): research, marks, bookmarks, workflows, saved queries, recent searches,
guides, Remote Compute history, batch job history, added images, recent launches, Portal launch defaults,
results. Each collection reads its items itself. Export All knew two of them, assembled by hand
(`ContentView.buildGlobalExportModules`). Remote Analysis's projects are kept apart from the sync, by their
own store.

**The work:**

- **One list, from the sync's:** Export All offers every collection of `StorageKindCatalog.work`, named as
  Settings ▸ Storage names it, in its order, with Remote Analysis's projects after Research. A collection added
  to the sync later is in Export All, or a test fails (`ExportAllTests`).
  - Research and Search keep their own exporters: their Markdown says more.
  - Every other collection writes its items as the sync writes them — one file each, in `<id>/items/` — and a
    list of them by name (`<id>.md`), through one exporter (`WorkCollectionExporter`).
  - **Results** are not in it: they are files, in Downloads and in your storage already.
  - **Projects:** each project on this Mac, its whole folder — `project.json`, its runs and their products; each
    in your CANFAR storage, its `project.json` as this Mac last read it, its runs and products staying in your
    storage (said in the bundle's `projects.md`). Nothing is read over the network.
- **Every collection is chosen at first,** in the File menu's Export All; Research's own Export button keeps
  Research alone. Each row says its count, read as the sheet opens.
- **The bundle's folders:** an exporter may write into folders of its own (`mac/<project>/runs/…`), and copy a
  folder whole.
- **For an assistant:** `export_research_bundle` takes `modules` — the ids, or `all` — as the sheet does;
  without it, Research alone, as before.
- **The manual,** en and fr (`a-shortcuts-and-menus.md`, the Research chapter's Export): what Export All
  writes.

**To see on screen (QA 84, Q-D6 and Q-D6b):** File ▸ Export All… lists every collection with its count; the bundle has a folder
for each, and the person's projects whole; `export_research_bundle` with `modules: ["all"]` writes the same.

## Order

1. D5, a commit, gates green: the Mac suite, the kit, iOS.
2. D6, a commit, the same.
3. D5 and D6 on screen in QA 84 (Q-D5 to Q-D6b), which had not started.
