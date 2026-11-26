# QA 84 · H — Plan 84's fixes, then the person's cases

**For:** a QA assistant guiding the person, with [the rules](./rules.md). **Manual:** the chapter each case
names. **Reports:** `reports/H-<date>-<HHMM>.txt`. **Time:** sessions of about 30 minutes or 40 calls.
**Allocation:** none, unless a case of the person's asks for it. **The person:** at the Mac; their word,
their yes, their hands where a case says so.

## Status, 2026-11-25

- QA 83 ([its README](../83-qa/README.md)): QA 82's fixes all passed. Its session H found 83-H-1 to
  83-H-9; [plan 84](../84-qa-83-fixes.md) says what each was and what was done. The person's decisions D2,
  D3, D4, D7 and D8 are built too; D1 keeps "Headless"; D5 and D6 are built by
  [plan 85](../85-half-screen-and-export-all.md).
- **Session 1:** the cases below, Q-F1 to R2 (Q-D5 to Q-D6b with them). **Then:** the person's cases from S-B3, in
  [their page](./persons-cases.md)'s order.

## Cases

| # | Steps | PASS if |
|---|---|---|
| Q-F1 | **83-H-5.** On Home, ask the person to choose **Go ▸ Image Discovery…** in the menu bar. `get_current_view`; `list_ui_targets`. Close the sheet (`close_ui`). | Portal shows, with the Image Content Discovery sheet over it. Nothing pops up on Portal later. |
| Q-D3 | **new, D3.** `navigate_to` landing; ask the person to press ⌘8; `get_current_view`. Then ask them to open the Go menu and read Image Discovery…'s line. | ⌘8 opens Remote Analysis. Image Discovery… is in the Go menu with no shortcut beside it. |
| Q-F2 | **83-H-7.** `open_fits_file` `~/Downloads/1941103i.fits`; `list_open_tabs`; `list_ui_targets`. Ask the person to click the tab's ×; `get_fits_view`; `list_ui_targets`. Then a cube: `list_recent_cubes`, `open_cube` one of them (or SKIPPED, none), the same. | With one tab, the tab has its × ("Close tab"). Closed: no tab, the viewer's empty state with its recent files and Open. The Cube Viewer: the lone cube's tab shows with its ×; closed, the empty viewer. |
| Q-F3 | **83-H-6.** Ask the person to choose **Help ▸ Verbinal Help** (click, not ⌘?). | Their browser opens docs.verbinal.com's English contents page. |
| Q-F4 | **83-H-2.** `open_settings` endpoints; `list_ui_targets` `includeScrolled` true. | The IVOA Registry footer reads "re-checked every 6 hours". |
| Q-F5 | **83-H-4, with two displays.** Ask the person: close Settings; drag the main window to the other display; press ⌘,. Then close Settings, drag the main window back, ⌘, again. | Each time Settings opens on the main window's display, with no flash on the other one first. SKIPPED with one display. |
| Q-D7 | **new, D7.** `open_settings` about; ask the person to click **Features…**; `list_ui_targets`. Close the sheet. | Settings closes; the main window is in front with the What Verbinal Can Do sheet. |
| Q-D4 | **new, D4, and R3.** `navigate_to` landing; ask the person to make the window full width; `list_ui_targets` `includeScrolled` true. Then ask them to narrow the window slowly, reading after each step. | Five tiles a line at full width, 5, 5, 3, Addons last and in sight. Narrowed: four, three, two a line, at full size, never squeezed. |
| Q-D8 | **new, D8.** `describe_app`; `open_settings` agent; `list_ui_targets`. | No `otherVerbinals`, and no "Another Verbinal is running" in Diagnostics, with one copy running. |
| Q-D5 | **new, D5.** On Home, ask the person to narrow the window as far as it goes, then `capture_view`. Then `navigate_to` each screen — search, portal, research, storage, fitsViewer, cubeViewer, specViewer, remoteAnalysis, workflows, remoteCompute — each `list_ui_targets` and `capture_view`; ask the person at each whether the window widened or anything is cut. | The window stops at half a laptop's screen (720 points), the same on every screen; Home three tiles a line; no screen widens it; nothing cut at an edge, nothing overlapping. Search's lists below the form scroll sideways, as made. Write each screen that fails, with what. |
| Q-D5b | **new, D5.** Still at the narrowest: in Remote Analysis with a spectrum or a project open, ask the person to choose the side pane's **Analyses**, the first time since Verbinal launched; `list_ui_targets`, `capture_view`. | The Source · Analyses picker and the pane under it are whole, not cut at the left edge. |
| Q-D5c | **new, seen once.** Ask the person: System Settings ▸ Appearance ▸ **Show scroll bars** ▸ Always. On Home and Portal (narrow and short enough to scroll), ask whether a scroll bar shows at the right edge. Then the setting as it was. | As found, either way: a test window draws them just past the edge. Not a finding by itself; write what the person sees. |
| Q-D6 | **new, D6.** Ask the person to choose **File ▸ Export All…**; `list_ui_targets`. Then: **Export…**, Downloads, **Export Here**; `list_local_folder` the new `Verbinal-Export-…` folder and its `projects/`; ask the person to open its `README.md`. | Twelve rows, each ticked with its count: Research, Remote Analysis projects, Marks on images, Sky bookmarks, Workflows, Saved and recent searches, Guides for assistants, Remote Compute history, Batch job history, Your added images, Recent launches, Portal launch defaults. The bundle: a folder each; `projects/mac/<project>/` with `project.json` and `runs/`; a collection's `items/`. In Q-F6's French pass, the same rows in French. |
| Q-D6b | **new, D6.** `export_research_bundle` `modules` ["all"], `why` "QA 84 Q-D6b"; the person applies it in Pending; `list_local_folder` Downloads. Then `export_research_bundle` `modules` ["nope"]. | The first: a bundle like Q-D6's in Downloads. The second refused, naming the modules. The person keeps or deletes the two bundles. |
| Q-F6 | **83-H-1, in French.** Ask the person: Settings ▸ General ▸ Language ▸ Français, **Restart Now**. Then `open_settings` storage (the conflicts), `navigate_to` portal (Recent Launches, session times), search (Recent Searches, Saved Queries), workflows (Templates), each `list_ui_targets` `kind` all `includeScrolled` true. Then English and **Restart Now** again. | Conflicts read "Historique des tâches en lot: la tâche en lot …"; Recent Launches' types "Calepin", "Bureau", "Contribuée"; dates as "24 nov., 20:27"; the templates' titles in French. Write any English still seen, with where (rules 12's exceptions are not findings). English again at the end. |
| R1 | **83-H-3.** `open_settings` general. Ask the person to click **Show in Finder** under Downloads; at once `list_ui_targets`. Ask them what each window that opened shows. | One Finder window, showing Downloads. If two: whether "Choose the Download Folder" was listed (the Change… panel), and what each shows — write it as found. |
| R2 | **83-H-9.** Ask the person to turn on System Settings ▸ Keyboard ▸ **Keyboard navigation**, then open Portal's **Launch Session** and press Tab through it. Then they may turn it off again. | Tab reaches every control of the form, in order. Write each one it skips. |
| S-B3 … | **The person's cases**, from S-B3, in [their page](./persons-cases.md)'s order. For each: say in a line or two what to do; set up with your tools what a tool can; wait; check with your tools wherever you can; write the verdict. "Skip" from the person is SKIPPED. | As each case's row says. |

## Clean-up

What you made, named `qa84-…`, removed; any setting a case changed, put back (Keyboard navigation and Show scroll
bars as the person had them); Pending empty. The language English at the end, unless the person says otherwise.
