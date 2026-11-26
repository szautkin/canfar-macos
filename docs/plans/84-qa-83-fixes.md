# Plan 84 — what QA 83 found

**Date:** 2026-11-25. **Branch:** `1_4_3`. **From:** QA 83 session H, reports
[`H-2026-11-25-1736`](./83-qa/reports/H-2026-11-25-1736.txt) (QA 82's fixes) and
[`H-2026-11-25-1830`](./83-qa/reports/H-2026-11-25-1830.txt) (the person's cases G-B1 … G9) and
[`H-2026-11-25-1909`](./83-qa/reports/H-2026-11-25-1909.txt) (G-B2 … G-B7: nothing new; 83-H-4 seen again).

## Status, 2026-11-25

- **Tier 1 done:** F1 `9a8e5f99`, F2 `d5cfc119`, F3 `825f07d6`, F4 `ec882323`, F5 `77f0ec91`, F6a
  `547e164a`, F6b and F6c `1c4b47b5`. **Tier 2 done:** `7c6b40b5`. Each with a test that fails without it.
- **F3 changed on the way:** Help opens docs.verbinal.com, but ⌘? is left as it was. Typed as this Mac's
  layout types it and sent through the app's own key path, it reaches Verbinal Help (asking the menu
  directly matches nothing; the app's key path allows for the ⇧). **R4:** the same in the Finder — macOS's
  Show Help menu takes ⌘? first; not Verbinal's to fix.
- **Settings' flash** (the person, after F5): it showed at its kept frame on the other display, then
  moved. `d9ee51b1` places it unseen: its kept frame forgotten at launch and as it closes.
- **The person's decisions** ("proceed" on the recommendations): D1 kept ("Headless"); D2 `73f0c4eb`, D3
  `c92a415f`, D4 `3dc46671`, D7 `4d75d02a`, D8 `35400a6f`. D5 and D6 wait for plans of their own. The ⌘?
  label on Verbinal Help stays.
- **Next:** [QA 84](./84-qa/README.md): F1–F6 and D2–D8 on screen, R1–R2 with the person, then the
  person's cases from S-B3. R3 is in its Q-D4.

## Where QA 83 stands

- **QA 82's fixes, seen on screen: all pass.** Q-H3 (the 36-CCD cutout editor fits, the list scrolls),
  Q-DG ("Bridges connected: 3, assistants: 2"), Q-SR (no slowRead), Q-R8 (16293-2422 whole again: 8
  sources, 22 runs), Q-RB (the banner only when a relaunch would change the language). Q-G6 PARTIAL: what
  is left is 83-H-1 below.
- **The person's cases:** G-B1, G4, G7, G9 pass; G1, G3, G8 partial; G2 fails.
- **Two sessions were lost to an old Verbinal still running** (the 06:09 and 17:33 reports): Restart Now
  relaunches Verbinal outside Xcode, and Run started the new build beside it. QA 83's rules and README now
  say so (not committed yet). D8 asks whether Verbinal should say it itself.

## The findings, with what the code says

| # | Finding | What the code says | Verdict |
|---|---|---|---|
| 83-H-5 | Go ▸ Image Discovery… (⌘8) does nothing from Home | The menu (`VerbinalApp.swift:126`) and the Features sheet (`FeaturesSheet.swift:169`) only set `showImageDiscoverySheet`; the sheet hangs on the Portal screen (`DashboardView.swift:46`). From elsewhere nothing shows, and the flag stays set: the sheet pops up later, on the next visit to Portal. | Bug: **F1** |
| 83-H-7 | The last FITS tab cannot be closed | The close button shows only with two tabs or more (`FITSTabView.swift:321`; the Cube Viewer does the same, `CubeViewerRootView.swift:62`). ⌘W's hidden button does close it. | Bug: **F2** |
| 83-H-6 | Help ▸ Verbinal Help (⌘?) beeps | Clicking it opens the GitHub README (`RuntimeInfo.swift:17`). ⌘? is `.keyboardShortcut("?", .command)` (`VerbinalApp.swift:186`); this Mac types with the Canadian layout. Sent through the app's key path, ⌘? reaches the item (a test now says so). | The link: **F3**; the beep: **R4** |
| 83-H-2.5 | Endpoints: the manual says "every 6 hours", the pane "re-checked daily" | `EndpointRegistryService.freshFor` is 6 × 3600 (`:62`). The pane's footer is what is wrong (`EndpointsSettingsTab.swift:123`), not the manual. | Bug: **F4** |
| 83-H-4 | Settings opens on another display | A SwiftUI `Settings` scene reopens where it was last closed. Nothing places it by the main window. | Bug: **F5** |
| 83-H-1 | English on a French Mac: conflict titles | A conflict keeps the sentence made when it was found (`CollectionKind.swift:314`, `SyncConflict.title`). These 8 were found in English: the French prefix is the collection's name, made when shown. | Bug: **F6a** |
| 83-H-1 | Recent Launches shows "notebook" | `Text(launch.type)`, the raw Skaha type (`RecentLaunchesView.swift:123`); the iOS launch sheet capitalises it (`iOSLaunchSheet.swift:161`). | Bug: **F6b** |
| note | Search's Recent/Saved show "Nov 24, 20:27" | `SharedFormatters.monthDayShortTime` is `MMM d, HH:mm` in `en_US_POSIX` (`SharedFormatters.swift:109`). The Portal's session times are `MMM d, HH:mm` in the Mac's locale ("nov. 21, 21:15": French words, English order) (`SessionDisplayHelpers.swift:181`). The image discovery list is the same (`ImageDiscoveryModel.swift:620`). A new saved query is named "Query — Nov 24, 20:27". | Bug: **F6c** |
| 83-H-1 | Portal's "Headless 172" pill | French on purpose: the catalog says "Headless", as the French manual names the tab (`06-portal-sessions.md:108`, `07-batch-jobs.md`). | **D1** |
| note | Workflows: the built-in templates' titles are English | The templates are the protocols agents follow, kept in English like everything an agent reads. | **D2** |
| note | Research cutout tooltip "r 10.8″ @ 150.54800°, +2.59400°" | On purpose (`SkyRegion.swift:107`: "Symbols, so it reads the same in either language"). A decimal comma would run into the comma between RA and Dec. | Not a bug: QA 84 rule |
| note | "client external/47c22c" | "client" is French too; the rest is an id. | Not a bug: QA 84 rule |
| 83-H-2.1–4 | The manual's Settings chapter | "eight sections": there are nine. AI Compute has no Analyses rows. MCP Clients has no Other Assistants rows (Copy Prompt, Codex, Cursor, Gemini CLI, Windsurf, VS Code). AI Agent has no Connected Assistants row. All in en and fr. | Manual: **M1** |
| note (G2) | The getting-started Go table has no Spec Viewer ⌘9 and no Remote Analysis | `01-getting-started.md:129` (and fr). The shortcuts chapter has both. | Manual: **M2** |
| 83-H-3 | Show in Finder opens two Finder windows | One call, `activateFileViewerSelecting([folder])` (`DownloadFolderSetting.swift:91`), on `~/Downloads` with its link resolved. Nothing in the code opens two. A guess to check: the click also fires **Change…** in the same row, whose panel opens at Downloads and looks like a Finder window. | Repro: **R1** |
| 83-H-9 | Tab does not move through Launch Session | This Mac has System Settings ▸ Keyboard ▸ Keyboard navigation off (`AppleKeyboardUIMode` 0). Then Tab moves only between text fields, and the Standard tab has one, Session Name. | Repro: **R2** |
| 83-H-8 | No Addons tile on Home | Always the last tile (`LandingView.swift:136`, `:273`). With 13 tiles four to a line, it is alone on the fourth line, below the fold of Home's scroll view. `list_ui_targets` without `includeScrolled` leaves out what is out of sight. | Repro: **R3** (likely not a bug) |

## The work

### Tier 1 — bugs whose cause is known, each with a test that fails without its fix

- **F1 Image Discovery from anywhere.** One owner, `AppState.openImageDiscovery()`: Portal first, through
  `navigateOrPromptLogin(.portal)`, then the sheet. Signed out, it opens after sign-in, as the other
  locked screens do. The Go menu and the Features sheet call it. The flag is never left set where no sheet
  shows. Test: from Home, the action leaves Portal shown and the sheet presented. Signed out: sign-in asked,
  no flag left set.
- **F2 Close the last tab.** Every tab has its close button, in the FITS and Cube viewers. Closing the last
  shows the viewer's empty state (its recent files and Open). Tests: the host model at one tab, and an
  on-screen test that a single tab lists "Close tab".
- **F3 Help.** Verbinal Help opens https://docs.verbinal.com/ (the person's note), at the French pages when
  Verbinal is in French (the site has `/en/` and `/fr/`). For ⌘?, find why it beeps before changing it:
  read the menu item's key equivalent as AppKit holds it, on the Canadian layout. Test: the link for each
  language; an on-screen test that Help ▸ Verbinal Help carries ⌘?.
- **F4 The registry footer** says what `freshFor` is ("re-checked every 6 hours"), made from it, in en and
  fr. Test: the words follow the constant.
- **F5 Settings by the main window.** When the Settings window appears on a screen other than the main
  window's, centre it on the main window's screen. Test: a pure placement function over given screen frames.
  The person checks it with two displays.
- **F6 What French left.**
  - **a. Conflict titles** made when shown, from the collection's item, with the kept sentence only when the
    item is gone. Test: a conflict kept in English shows the French title.
  - **b. Session types** through one `SessionDisplay.typeName(_:)`: Calepin, Bureau, CARTA, Firefly,
    Contribuées, Headless. Used by Recent Launches and the iOS launch sheet.
  - **c. Dates** from a localized template (`MMMd HH:mm`) in the app's locale, for the three formatters
    above, and "Query — …" through the catalog. `SharedFormattersTests` pins `en_US_POSIX`: that pin is what
    G6 found wrong, so the test changes with it. The commit says so.

### Tier 2 — the manual (docs only, no rebuild)

- **M1** `14-settings.md`, en and fr: nine sections; AI Compute ▸ Analyses; MCP Clients ▸ Other Assistants;
  AI Agent ▸ Connected Assistants (Close, Close All). The Endpoints line stays as it is (F4 fixes the pane).
- **M2** `01-getting-started.md`, en and fr: Spec Viewer ⌘9 and Remote Analysis in the Go table. If D3
  changes ⌘8, both chapters change with it.

### Tier 3 — seen once more before any change (QA 84, with the person)

- **R1 Show in Finder.** The person clicks it; the agent reads `list_ui_targets` at once. If "Choose the
  Download Folder" is listed, the row's buttons fire together: give each its own hit area, with an on-screen
  test that pressing one presses only it. If not, the person says what the two windows show.
- **R2 Tab.** With Keyboard navigation on, Tab through Launch Session. Any control it skips is a bug (the
  custom `SearchablePicker` first). G8's PASS should name the setting.
- **R4 ⌘?.** Closed, not Verbinal's (the person, 2026-11-25): ⌘? does nothing in the Finder either.
  Most likely macOS's own Show Help menu shortcut (⇧⌘/, on by default here) takes the key before an app
  sees it; sent straight to Verbinal, it reaches Verbinal Help (the test). Verbinal Help is clicked in the Help menu.
- **R3 Addons.** `list_ui_targets` `includeScrolled` true on Home, or the person scrolls. Expected: Addons
  last, out of sight. D4 brings it into sight.

### Tier 4 — the person's decisions

| # | Question | Recommendation |
|---|---|---|
| D1 | "Headless" in French: keep it, or "Sans interface" (the manual's tab name and pictures change with it)? | Keep. It is CANFAR's name for the session type, and the French manual uses it. |
| D2 | The built-in workflow templates: French titles on screen, English for agents? | French on screen: titles and summaries only, the steps stay as agents read them. |
| D3 | ⌘8 for Remote Analysis instead of Image Discovery (the person's note)? | Yes: Go's numbers are screens, and Image Discovery is a sheet in Portal. Image Discovery keeps the menu item with no shortcut. |
| D4 | Home: five tiles a line, then 5 → 4 → 3 → 2 (the person's note)? | Yes. 13 tiles make 5, 5, 3, so Addons comes into sight at full width. |
| D5 | The smallest window: half a laptop screen, for every screen (the person's note)? | One minimum, 720 pt, for every screen (half a 13-inch MacBook Air, 1470 pt, less the tiling gaps). Home included: three tiles. Today Home goes to 460 and the rest to 900 (`MainWindowMinimum.swift:17`). Each screen laid out at 720, with a layout test each. A plan of its own: it touches every screen. |
| D6 | Export All… for everything that is yours: projects and runs, workflows, marks and bookmarks, your guides, added images, launch defaults and history (the person's note)? | A plan of its own. Say which first; projects and workflows are the most work lost if a Mac is. |
| D7 | About ▸ Features… opens over Settings (the person's UX note). Open it on the main window instead? | Yes: close Settings, bring the main window forward, show the sheet there. |
| D8 | A second Verbinal running beside the first, which cost QA 83 two sessions: should Verbinal notice it and say so, in Diagnostics and in `describe_app`, with each one's build? | Yes, development builds and the store's alike. A small change. |

## Order

1. Tier 1, a commit each (F1 … F6), gates green: the Mac suite, the kit, iOS.
2. Tier 2 in one docs commit.
3. D3, D4, D7, D8 once decided: small, before QA 84.
4. QA 84: F1–F6 on screen, R1–R4 with the person, then the person's cases from where session 3 stops. Its
   rules add: coordinates keep the point; "client" is French; G8 needs Keyboard navigation on; Home is
   read with `includeScrolled`.
5. D5 and D6 as plans of their own.
