# Plan 99 — Open files: one way to keep them, show them and move between them

**Date:** 2026-12-24. **Branch:** `release/1.4.4` (the person: "it will go in the current branch as it just
fixes/improvments; plan and build"). **From:** "could we look into UI and improve how we manage tabs of opened
files in apps?... DRY and Orthogonality to follow?... like focus on active tab?..."

**Status:** built in tiers 0–5; the checks are in the commits.

## What is wrong

| # | Today | Where |
|---|---|---|
| 1 | The tab in front can be out of sight: the bar never scrolls to it. It is marked by a faint tint only, and nothing tells VoiceOver which it is. | `FITSTabView`, `CubeViewerRootView` |
| 2 | Long names take the whole bar; two files of one name look the same; a tab does not say it is loading or failed. | same |
| 3 | ⌘W closes a tab in the FITS Viewer, and the whole window in Cube Viewer and Spec Viewer. ⌘T is the FITS Viewer's alone. No key goes to the next file. | hidden buttons in `FITSTabView` |
| 4 | Dragging a file onto the FITS Viewer does nothing, though the manual and the empty viewer say it opens. Cube Viewer takes only the first of several. | no drop in `FITSViewer/`; `CubeViewerRootView` |
| 5 | **Open** in the FITS Viewer replaces the image in the tab in front. Every other way of opening adds a tab. | `FITSViewerModel.openWithPicker` |
| 6 | "Which tab is in front" is a position. Every close renumbers it, and the blinking pair too: the same bug was fixed in three copies (plan 98: NR-P5-016, NR-P5-033, NR-P7-079). | both hosts, the notebook add-on, `iOSCubeViewer` |
| 7 | After a close, the viewers show the neighbour, and Spec Viewer the last file of its list. | same, `SpecViewerModel.close` |
| 8 | Cube Viewer's keys (← → Space V R) need a click on the picture after a switch. To be shown by a test. | `CubeViewerView` |

## The parts, each knowing nothing of the others

1. **`OpenDocuments`** (VerbinalKit): the files open in one viewer, in order; the one in front; which were in
   front before it. By identity, not position. Knows no view, no file and no viewer.
   `ViewerTabHosting` puts the opening rules on it once, for every host.
2. **`ViewerTabBar`**: draws any host's tabs. Knows no viewer.
3. **`OpenFilesCommands`**: the menu items. They act on "the files of the screen in front" (`OpenFilesList`),
   whichever viewer that is.
4. **Each viewer** keeps what is its own: the FITS Viewer's linked crosshair and zoom, `FITSBlink` (two
   images, no tabs), Cube Viewer's hidden cubes that stop drawing.

## Rules

- **T1.** Closing a file that is not in front changes nothing else.
- **T2.** Closing the one in front shows the file used last before it.
- **T3.** The tab in front is always in sight, and said to be selected.
- **T4.** Every way of opening a file gives it its own tab: Open, a drop, a recent file, Research, Storage, an
  assistant. A file open already comes to the front instead. An empty tab takes the next file: it never stands
  beside one loading (the person, 2026-12-24, on the first build with this plan).
- **T5.** ⌘W closes the file in front, in every viewer; with none open, the window. It acts on the window in
  front: over Settings or a dialog it never closes a tab behind it.
- **T6.** Spec Viewer keeps its list (spectra, images and photometry are grouped there), with the same
  commands. In Remote Analysis a source belongs to a project, so ⌘W does not touch it.
- **T7.** What the bar shows, an assistant can read and do.

## Tiers

- **0.** `OpenDocuments` and its tests; both hosts, the iPhone's viewers and the notebook add-on on it;
  `FITSBlink` apart. Nothing to see but T2.
- **1.** The tab bar: scrolls to the tab in front, marks it, cuts long names in the middle with the whole path
  on hover, adds the folder to two of one name, shows loading and failure; the list of all open files when
  they do not fit; Close, Close Others, Show in Finder on a right click.
- **2.** The menu: File ▸ New Tab (⌘T), Close Tab (⌘W), Close Window (⇧⌘W); Window ▸ Show Previous and Next File
  (⌃⇧⇥, ⌃⇥). Window tabs, macOS's own, are turned off: every main window shows the same screen, and they
  take the same keys.
- **3.** Opening: drops in the FITS Viewer, several files at once, Open in a new tab.
- **4.** Cube Viewer's keys work right after a switch.
- **5.** `list_open_tabs` says each tab's state; the parity table, the manual in both languages, the change log.

## Left alone

- Reordering tabs by dragging, and reopening them at the next launch: new features.
- The notebook add-on's own tab bar: it is another app, and shares the kit only.
