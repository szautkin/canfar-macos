# Changelog

All notable changes to Verbinal for macOS (and the new iOS port) are documented
in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

Version 1.4.4 (21), for macOS 14.4 or newer: fixes and improvements. The whole code was reviewed, file by
file, and what that found is fixed, or written down with why not (`docs/plans/98-neon-fixes/README.md`). The storage sync, saving a project
and what an assistant may do without asking were tested against models of what they must never do
(`docs/plans/95-oracles.md`). And a connected assistant can hear what happens, instead of asking again and
again (plans 96 and 97). iPhone and iPad stay at 1.4.3: their fixes come with their next release.

### Added
- **An assistant can listen** (the manual's chapter 12). Verbinal tells it what happens as it happens: a
  request to CADC or CANFAR answered, a session or a batch job changing status, a search, a sync, an export or
  a Remote Compute run ending, a conflict waiting for you, its own session about to end.
  - What it hears are ids, states and numbers, never a text that a service or a person wrote. By default it
    hears what its own calls caused; what Verbinal does by itself, such as the storage sync, is Verbinal's.
  - **Settings ▸ AI Agent ▸ Connected Assistants** lists what each assistant listens to, with **Stop**.
  - It goes on across a restart of Verbinal, and listening alone does not keep a session open.
  - For clients of MCP 2026-07-28 with the events extension: `events/list`, `events/stream`, `events/poll`.
    For any other: the new tool `list_events`, which waits up to 40 s for the next.
  - An assistant is told when its tools change: a permission, a guide tool, a description.
- **Moving between open files**, the same in the FITS, Cube and Spec Viewers: ⌃⇥ and ⌃⇧⇥ go to the next file and
  the one before, and ⌘W closes the file in front. It closed the whole window in the Cube and Spec Viewers;
  that is ⇧⌘W now. All are in the File and Window menus.
- **The tabs** keep the file in front in sight, say when a file is still opening or did not open, and show the
  folder of two files with one name, on the Mac or in Storage. When they do not all fit, a menu lists every
  open file.
- **conda environments** in what Image Content Discovery lists of an image. They were never found.
- **Finder** offers Verbinal for `.fits.gz`, and knows `.fits`, `.fit`, `.fts` and `.fz` as FITS images.

### Changed
- **Asked first:** Delete in the Research list, and Clear of recent searches, of saved queries and of the
  batch jobs' history.
- Research's buttons go on to another line in a narrow window, at full size, instead of shrinking to icons.
- **Open** in the FITS Viewer opens a tab, or fills the empty one. It replaced the image in the tab in front. It and the Cube Viewer's
  take several files at once.
- A file closed goes back to the one you looked at before, not to its neighbour.
- Saved queries are kept until you delete them. The 21st used to remove the oldest.
- A name that would write over another file gets a number: exports made in the same second, and downloads.
- The analysis code is version 1.8.0. Your next run, or **Get Ready…**, puts it in your storage.

### Fixed
**Search and Research**
- **A frequency or energy limit was searched the wrong way round**: "> 100 GHz" found what is below it. One
  limit alone was concerned, in Spectral Coverage and Rest-frame Energy; a range was right.
- Each query run from the ADQL editor replaced the last one in Recent Searches.
- The search form refuses a number it cannot read, and says whole what to write instead. It reads a radius written
  apart from its unit.
- Cells without a value sort last, in columns of words too.
- The controls over the results wrap in a narrow window: Export was cut short, and Columns broke in two.
- CSV results with Windows line endings were read as one line.
- Downloads that ended at the same moment under one name could replace one another, with no error.
- A note could be lost when its move to another record failed, and a Research file when two moves or removals of
  it ran at once.
- An export with two attached files of the same name failed whole. Large exports no longer hold the window.

**FITS, Cube and Spec viewers**
- Files dragged onto the FITS Viewer did not open, though it said they would. The Cube Viewer took only the
  first of several.
- The Cube Viewer's keys (← → Space V R) needed a click on the cube first.
- An empty tab, "Untitled", stood beside a file for as long as it loaded, and stayed when the file did not open.
- In a project in a narrow window, the side pane changed its width as the first source opened.
- **North Up** puts north up, on linked tabs too. The blink overlay is aligned to the image under it. Readouts,
  the crosshair and Go To were half a pixel off. The pixel scale of a rotated image was wrong.
- An image compressed with fpack opens as an image, not as a table. Blank pixels are drawn as the darkest, never grey
  or white. An image all of one value is drawn, instead of nothing.
- The Min and Max cuts are written whole, and very small ones as they are: 1.5E-18 was written 0. **Bookmarks**
  over the FITS Viewer's controls keeps its whole name in a narrow window.
- A Max cut under Min, or a Min over Max, left the image as it was, not what the cuts said. The cut you set takes the
  other along now.
- A cut typed in Min or Max is taken when you press Return or leave the field. It was taken at each key, and rewritten
  as you typed: 0.3 became 3. In the Spec Viewer, a redshift typed below zero lost its minus the same way.
- Dragging or scrolling up and down in the FITS and Cube Viewers moved the image the wrong way. It goes with your hand.
- In a narrow window, the bar under a FITS image ran the crosshair's position down the screen, one character a
  line. It takes two or three lines, and no longer moves the image as the pointer goes over it.
- Cubes in the SIN, STG and ZEA projections, as many radio cubes are, had wrong sky positions.
- A second cube of the same size showed the first one's volume.
- Filter names keep their prime: g', r', i'. SPECSYS is read everywhere. Text spectra with a `segment` column
  open as separate orders, and units keep their case (mHz is not MHz).
- Files that are damaged, or whose headers hold impossible sizes, are refused with why. Several ended Verbinal.

**Storage and the sync**
- Edits made on two Macs: a second conflict could replace the first, a removed item could come back, and
  an item one Mac could not take could be sent on older, or as removed. A choice made on a conflict is final.
- A folder with more than 500 items was taken for the whole of it, by what decides whether an assistant's delete
  asks you first. It asks now.
- Permissions could not be changed on names with a space or a special character. A transfer that fails in
  passing is tried again. Your home folder cannot be deleted by a tool.
- A collection whose folder in your storage is public is not synced, and says so.
- A folder that CANFAR's storage could not list whole, as one holding a name with an accent made in a session, was
  shown as "Empty folder". It says now that it could not be read. Its delete stops, and an assistant's asks you first.

**Portal, batch jobs and sign-in**
- A **Flexible** session relaunched from history was sent as fixed, with 2 cores and 8 GB.
- The launch form keeps what you typed when the image list is refreshed under it. Its long lists open at your
  choice when the pointer is over them too.
- Signing out while a sign-in or a renewal is under way stays signed out. An expired session asks once.
- The jobs list goes on after a sign-in is renewed. A job no longer listed has ended. Sessions still waiting to
  start are listed.

**Remote Analysis and Remote Compute**
- Edits made just before leaving a project, while a save was under way, while storage was down or while Copy to
  Storage ran could be lost. Two projects opened quickly one after the other no longer mix.
- The checks before a run now read bands given in km/s. Fits of very small fluxes are drawn at their scale.
  Stacking refuses a mixture of units.
- **Radial velocity** took the deep lines of a clean spectrum for cosmic rays and left them out: at S/N 100, three
  quarters of their depth. Its velocities were several times less exact than the spectra allow, and further off
  than their σ said. It takes less than half as long, too.
- **Stack epochs** scaled a radio line's epochs by the ratio of their noise. Two of unequal noise gave up to 2.5
  times the line's flux, with nothing said. Epochs that do not stand out of their noise are stacked as they are, and
  the run says so. A faint continuum is scaled by its brightness.
- **Stack epochs** filled a gap in one epoch, or channels its file marks bad, from the channels beside it: a line there
  came out half as strong. The gap is left to the epochs that measured it.
- **Fit line profile** could settle beside a narrow line in a wide band, or on the noise beside a faint broad one,
  as the form gave it the strongest channel to start from. It finds the lines itself now, of any width:
  **Starting centres** stays empty until you type your own.
- **Template redshift** gave a galaxy compared with stars alone a redshift near 0. It says that none matches.
- **Template redshift** gave the quasar 3C 273 z 0.019 from its far-ultraviolet spectrum, with nothing said; it is
  0.158. It still cannot find that one, and says why: which redshifts it could not try, and that on a short stretch
  of the ultraviolet more than one answer in three was wrong when it was checked.
- The output of a run stayed on its spinner when the run chosen before it had ended the same way.
- Image discovery kept a probe that failed as a success with no packages.

**Assistants**
- A change applied at once that then fails leaves Pending. A session cannot withdraw another's proposal. An
  approval to stop an ended session can no longer stop one at work.
- Tools say at once what could only have failed after your approval: signed out, no such file, a title taken.
- Verbinal could end when an assistant's app quit at the wrong moment.

**And more**
- Going to the Portal from another screen could make the window's least size wrong, or end Verbinal.
- What had just happened was said as still to come: "Images cached in 0 secs", "the last in 5 seconds". It says "now".
- Three icons were not drawn: Remove File in Research, a folder's access in the file browser, About in Settings.
- And many more: `docs/plans/98-neon-fixes/README.md` has every finding and what became of it.

### Known issues
- On macOS 14 and 15, at the least window width, some of Search's and Research's controls can be cut, and the
  small controls of Spec Viewer and Remote Analysis are small (`docs/plans/89-macos-15-layout.md`).

## [1.4.3 for iPhone and iPad] - 2026-12-01

Spec, Spec Viewer's spectra on iPhone and iPad: a fifth place, for everyone,
no account needed (see `docs/plans/90-spec-viewer-on-ios.md`). It reviews;
the Mac measures. The fixes the Mac had in 1.4.2 and 1.4.3 for what the two
share reach iPhone and iPad too. Version 1.4.3 (20), as on the Mac; iOS was
last 1.4.1 (18). iOS and iPadOS 17 or newer.

### Added
- **Spec**, after Cube in the tab bar and the iPad sidebar. It opens what Spec Viewer reads: HST and JWST
  extracted spectra, SDSS, CFHT ESPaDOnS and SPIRou, JCMT spectra, one-dimensional images, and CSV, ECSV or
  text tables, gzip-compressed too. Read by the same code as on the Mac.
  - The plot by touch: pinch to zoom, drag to move along the spectrum, double-tap to see it whole, and touch
    and hold to read the wavelength, flux and σ under your finger. The overview strip under it.
  - Laid out as FITS and Cube are. The title is the menu of the spectra open, with Open… and File Page; then
    Share, Adjust and ✕, which closes the spectrum shown. A tap hides the bars.
  - **Adjust**: the spectral and flux units, a velocity axis for radio spectra, ±1σ and smoothing for the eye
    (Display); the line lists, air or vacuum, and the redshift they are drawn at (Lines); and **Verify**, which
    File Page opens too: what was read from the file, what it did not say and was taken, and the facts you give
    it (air or vacuum, the frame).
  - **Share**: a figure of the view, on the plate the Mac's figures have, or the file itself.
- **Opening a spectrum.** Spec's Open sheet lists the files it reads: Recent, your storage (a file there
  downloads first, with Cancel) and Files. A table opens in Spec from anywhere. A FITS file's page offers
  **View the Spectrum** when its headers show one, and a spectrum on this device opens in Spec at once.
- **A sample spectrum** under Spec's Open, for everyone: GN-z11's Hγ line at redshift 10.6, the mean
  of the galaxy's spaxels in the JWST NIRSpec cube sample (program 4528), with its credit.
- The welcome card has a row for Spec.
- **gzip files open**, in FITS, Cube and Spec, whatever their name: a gzip file says it is one.

### Changed
- **Cube: the bars hide in every mode.** A button at the canvas's corner hides the navigation and tab
  bars, the mode picker and the channel strip, and shows them again, in Volume too, where a tap picks
  the channel. Hidden, the cube takes the whole screen, as the FITS image does. On an iPhone on its
  side, the channel strip is one row.
- **Sign-in and every service follow CADC's registry** (the Mac's plan 53, in 1.4.2), so a service
  that moves keeps working.
- A session that has ended reads **Expired**, in grey, as on the Mac; session types are named in
  French too.

### Fixed
- **A zoomed FITS image or cube slice stays in its canvas.** On the iPad mini it was drawn up under
  the navigation bar and over the file's name.

### Not on iPhone and iPad
- Marks made on a spectrum, projects, Remote Analysis, and photometry tables: they stay on the Mac.

## [1.4.3] - 2026-11-29

Verbinal opens your spectra, and measures them on CANFAR: **Spec Viewer**, a
viewer for 1D spectra, and **Remote Analysis**, seven analyses that run in your
own CANFAR session and are kept in projects in your CANFAR storage (see
`docs/plans/55-spec-viewer.md` to `docs/plans/69-remote-analysis-split.md`).
Files open in the viewer they are for, every figure says where its data came
from, gzip files open, VizieR and Sesame answer from CDS's mirrors, and every
screen fits half a laptop's width. The whole app was then tested, track by
track, and what that found is fixed (`docs/plans/74-qa-full-app.md` to
`docs/plans/86-qa-84-fixes.md`). Version 1.4.3 (20), for macOS 14.4 or newer;
iPhone and iPad stay at 1.4.1.

### Added
- **Spec Viewer** (Home, ⌘9; the manual's chapter 17), for everyone, no account needed.
  - It reads HST and JWST extracted spectra (x1d), SDSS, CFHT ESPaDOnS and SPIRou, JCMT spectra,
    one-dimensional images, and CSV or ECSV tables of your own.
  - A spectrum opens from Search, Research, Storage, the FITS Viewer or a file. From the Cube Viewer,
    send a pixel's spectrum, or the mean spectrum of a circle or a box.
  - The plot: every point at every zoom, ±1σ, the axis in Å, nm, µm, cm⁻¹, GHz, MHz or keV and the flux
    in any unit it converts to (Jy, AB magnitudes …), a cursor readout with σ and S/N, and an overview
    strip. Radio spectra get a velocity axis in km/s, radio or optical, in LSRK (plan 64). Smoothing for
    the eye only (plan 66).
  - Line lists at any redshift: nebulae and galaxies, stellar absorption, ultraviolet quasar lines,
    near-infrared hydrogen and helium, and radio molecules.
  - Marks on a spectrum (lines, bands and labels), found by name, kept with the file.
  - **What was read** and **What the file does not say**: each source says what Verbinal took from the
    file, and asks for what is missing (air or vacuum, the frame, the error column) instead of guessing
    (plan 59).
  - **Export…**: the figure as the plot shows it (its zoom, the band, every label), or the data.
- **Remote Analysis** (Home, ⌘8; chapter 18), with a CADC account that has CANFAR.
  - Seven analyses: **Fit line profile**, **Line moments**, **Normalize continuum**, **Baseline**,
    **Stack epochs**, **Radial velocity**, and **Template redshift** against real spectra from CADC's
    archive. Each runs on CANFAR, in your compute session and on your allocation: none of it on the Mac.
  - **Get Ready…** chooses the compute image, puts Verbinal's analysis code in your storage
    (`.verbinal/analysis/<version>/`, the `verbinal_analysis` package 1.6.0), checks the image's Python
    and packages, and works out one known answer for each analysis. A wrong one blocks only what it is
    about.
  - Before a run, the form says what would change the result: no error column, air or vacuum not said,
    spectra in different frames.
  - A result gives each value with its σ and says first what may be wrong with it, with a way to fix it
    and run again. Copy its values, or export its figure or its table.
  - Every run is kept in its project, with everything it ran with, and is never lost to a closed session
    or a quit app. Runs can be read again, exported (**Export All Runs**) and deleted. A run's spectrum
    opens in Spec Viewer.
  - **Show Code** gives the recipe, the run, and a Python script that reproduces its numbers; **Open in
    Remote Compute** lets you change it and run it yourself.
  - Images and photometry tables are inputs too, ticked beside the spectra.
  - **Projects** keep spectra, images and photometry tables with their runs and how they are shown. They
    are kept in your CANFAR storage first (`Verbinal-Analysis/<folder>/project.json`), so they open on
    any Mac you sign in on, or on this Mac when you choose. A project refers to each file where it is:
    nothing is moved or copied, **Remove from Project** never deletes a file, and a file the Mac does not
    have waits under **Not on This Mac** with **Locate…** (plan 67).
  - Settings ▸ Analyses ▸ **Verbinal's analysis code**: the version in your storage, Show Code…,
    Remove…, Remove Older Versions….
- **Files open where they belong** (plans 56 and 57). One way of opening serves the whole app: a file
  from Research, Storage, Search or the Finder opens in the viewer it is for. Research keeps every file
  of an observation, and opens each.
- **Where the data came from.** Every figure and table says it: CADC's observation, your storage, or this
  Mac. Figures carry one plate, "Exported from Verbinal".
- **One Export** for the FITS, Cube and Spec viewers.
- **gzip files open**: `.fits.gz` and `.csv.gz`. A gzip file is known by what it holds, whatever its
  name, and has a FITS icon in Storage.
- **Catalogue mirrors** (Settings ▸ Endpoints ▸ Catalogues; plan 58). VizieR and Sesame answer from CDS or
  its mirrors at CfA and IDIA, in the order you set; NAOJ is listed, off. Add a mirror of your own
  (HTTPS only), and check each with a real cone. Each answer says which mirror gave it.
- **File ▸ Export All…** (⇧⌘E) bundles everything that is yours: observations and notes, projects, marks,
  workflows and searches (plan 85).
- **Help ▸ Verbinal Help** opens the manual at docs.verbinal.com, in Verbinal's language.
- **Another copy of Verbinal running** is said, in Settings ▸ AI Agent ▸ Diagnostics and in
  `describe_app` (`otherVerbinals`): an assistant's bridge could reach it instead.
- **For assistants**, about fifty new tools, nearly 280 in all: Spec Viewer's (`open_spectrum`,
  `get_spec_view`, `get_spec_image`, `annotate_spectrum`, `set_spectrum_facts` …), one per analysis
  (`spec_fit_line_profile` … `spec_template_redshift`) with `check_analysis` and `set_analysis_form`,
  projects (`create_project`, `open_project`, `add_to_project`, `remove_from_project`,
  `delete_project` …), and the mirrors (`set_catalogue_mirrors`, `check_catalogue_mirrors`). An
  assistant is told the same things as you before a run, and what applies at once is still your choice,
  kind by kind. `vizier_cone_search` says which mirror answered (`servedBy`).
- A project's saves are on the activity bar when they take over a second, and stay there with **Retry**
  when they fail. Its badge says when it was last saved.

### Changed
- **⌘8 opens Remote Analysis.** Image Discovery keeps its place in Portal and in the Go menu, without a
  shortcut.
- **Every screen fits a window 720 points wide**, half a 13-inch laptop's screen, so two Verbinal windows
  sit side by side. Home shows five tiles a line, then four, three and two, never one alone, and Addons
  is the last tile.
- The toolbar calls Verbinal "a CANFAR Science Platform Companion"; About, on the Mac, adds "and
  Integrated Research Environment".
- The FITS Viewer's table plot is drawn by Spec Viewer's renderer. With no tab open, it offers its recent
  files.
- Settings ▸ Endpoints says how often CADC's registry is asked again: every 6 hours.
- The log's line for an assistant's call says its why; a sync's timing names its slowest request, and the
  activity bar who asked for it; a screen read stops at 3 s and names its slowest element.
- The privacy page (the manual's chapter 15, in English and French, and `PRIVACY.md`) names the catalogue
  mirrors, the other archives a file can come from, and what Remote Analysis keeps in your storage.
- The launch form's tabs (Standard, Advanced, Headless) step with ⌃⇥ and ⌃⇧⇥.

### Fixed
- `list_ui_targets` on Settings ▸ MCP Clients ended Verbinal.
- Files read from storage shared one temporary folder under their bare names, so a copy a viewer had
  open could be replaced by another file of the same name. Each now has a folder of its own.
- Starting a new Remote Analysis project emptied the one open.
- A project opening filled its list one source at a time, and its selection moved as they came: its
  sources are listed at once, each with a spinner until it opens, and the selection stays.
- The last FITS tab, or a lone cube, could not be closed.
- Settings opened on the other display, or flashed there before it moved; it opens on the main window's.
  **Show in Storage** from Settings now closes Settings and says the folder is opening.
- On a French Mac, session types, dates and the built-in workflows' titles and summaries were in
  English. "Restart required" showed when a relaunch would not change the language.
- The cutout editor did not fit a mosaic's images.
- A text file named `.fits`, and a FITS file cut short, said nothing of it; a table HDU now says it is a
  table, and an image without a WCS that it has none.
- An ended session (failed, expired or completed) was treated as one at work: deleting it waited for
  your permission. Its card reads Expired, and deleting it applies at once.
- An upload proposed into a folder that is not there was refused only when applied; a refusal's way on
  was cut at 200 characters.
- Research's check of its records failed at every launch: the archive's "I have none" counted as no
  answer. A "+" in an ID was sent as "+", which CADC reads as a space.
- The last word of a target name was read as a radius ("NGC 1275" would have searched 1275°). A radius
  after a name now needs its unit.
- A hint's bubble could cover an open menu; Settings ▸ AI Agent did not open at its top.
- The Activity popover cut off its last rows.
- The GPU stepper in the launch form left its column.
- And many more, from QA 76 to QA 84: see `docs/plans/74-qa-full-app.md` and `docs/plans/84-qa-83-fixes.md`
  to `docs/plans/86-qa-84-fixes.md`.

### Known issues
- Tests on macOS 15, run after the store published 1.4.3, find at the least window width (720
  points): Research's detail pane past the window's edge, Search's Science and Calibration pop-up
  cut, Spec Viewer's and Remote Analysis's small controls under 20 points tall, and a sheet's
  picture for an assistant (`capture_view`) not the sheet. To be fixed in a coming release
  (`docs/plans/89-macos-15-layout.md`).

## [1.4.2] - 2026-10-31

Verbinal follows CADC's services where its registry says they are, live;
every product row of a search has its publisher ID; an assistant's bridge
ends with its app, with Connected Assistants and a way to connect any
assistant; and Remote Compute keeps your quotes as typed (see
`docs/plans/52-assistant-connections.md` to
`docs/plans/54-every-result-row-a-product.md`). Version 1.4.2 (19), for
macOS 14.4 or newer.

### Changed
- Verbinal for macOS needs macOS 14.4 or newer (it was 14.0): `capture_view` takes Verbinal's own
  windows with ScreenCaptureKit, which replaces a window capture deprecated since macOS 14. macOS
  14.4 is a free update for every Mac that runs 14.0.

### Added
- **Connected Assistants**, in Settings ▸ AI Agent and as a count beside the activity bar: each
  assistant connected now, with its client, session, bridge and last call, and **Close** (see
  `docs/plans/52-assistant-connections.md`).
- **Connecting any assistant.** Settings ▸ MCP Clients ▸ Other Assistants, and **Another assistant** in
  the setup, show the settings for Codex, Cursor, Gemini CLI, Windsurf and VS Code with this Mac's
  path. A prompt lets an assistant set itself up.
- **Fix Characters**, under Remote Compute's Run Code box: curly quotes, long dashes, special spaces
  and invisible characters pasted with code are named, and made plain when you ask. ⌘Z undoes it.
- **Every service where the registry says, live.** Each URL Verbinal calls is the one its service
  publishes in CADC's registry. The registry is asked before signing in (waiting at most 5 s), every
  6 hours, when Verbinal comes back to the front, and when a service stops answering. A change, or an
  endpoint you type in Settings, applies at once, with no restart (see
  `docs/plans/53-endpoints-from-the-registry.md`).
- **Every result row a product.** A query of products always returns each row's publisher ID, which
  previews, details and downloads use. The ADQL editor adds `Plane.publisherID AS "Publisher ID"` (or
  ObsCore's `obs_publisher_did`) when a query does not select it, and shows the query as it ran. Rows
  that cannot have one (summaries, observations alone) say why, and **Join Plane** gives observations
  their products. Assistants get each row's `publisherID` from `search_observations` and
  `get_search_results`, and can name a row instead of copying its ID (see
  `docs/plans/54-every-result-row-a-product.md`).

### Fixed
- **An expired session asks you to sign in again** on the Mac too: the fix listed under 1.4.1 for
  iPhone and iPad, in a Mac release now.
- Results of ObsCore (`obs_publisher_did`), SIAv1 (`publisherDID`) or a query that named its publisher
  ID otherwise showed no previews, details or downloads: the table knew it only as `publisherID`.
- Sign-in went to CADC's former account service (`ws-cadc.canfar.net/ac`, now read-only) until a
  relaunch, after the registry had moved it to `cadc-west-01.canfar.net/ac`. CANFAR then took the
  requests as anonymous: "HTTP 400: cannot get group memberships for anonymous".
- An expired sign-in showed Skaha's "cannot get group memberships for anonymous" instead of asking to
  sign in. That error now checks the sign-in: an expired one renews or asks, and otherwise it says what
  it means.
- Checking the stored sign-in could clear the one in use (a second window at launch did it), leaving
  Verbinal signed in but sending no token, and "Validating session..." in the toolbar.
- While CADC's account service is unavailable (read-only), Verbinal keeps your sign-in and saved
  password and says so, instead of treating it as expired. The service health check reports it.
- Remote Compute's Run Code box turned `"` and `'` into curly quotes (the Mac's smart quotes), which
  Python and Bash reject.
- An assistant's bridge (`Verbinal mcp`) outlived its client, looked for Verbinal every 2 seconds
  forever while it was away, and tried every socket file an earlier Verbinal left behind: one log
  reached 3.5 GB. It now ends with its client and waits quietly, and leftover sockets are removed
  (Diagnostics counts them).
- Turning off Allow external AI agents now closes every bridge. Diagnostics' Restart keeps sessions.
- `describe_app` gave no `buildCommit` for a build made from scratch (a clean archive, CI): the script
  that stamps the commit could run before Xcode wrote the app's Info.plist, which then replaced it.

## [1.4.1 for iPhone and iPad] - 2026-10-24

Verbinal on iPhone and iPad, to check, review and verify away from the Mac:
the FITS and Cube viewers and the files on the device for everyone, no
account needed, and the Portal and Compute with a CANFAR account (see
`docs/plans/47-verbinal-for-iphone-and-ipad.md` to
`docs/plans/50-ios-welcome.md`). It is not a port of the Mac app: no archive
search, Research or assistants. Version 1.4.1 (18), as on the Mac; each
platform counts its builds apart. iOS and iPadOS 17 or newer.

### Added
- **The FITS viewer.** Pinch to zoom and turn (North Up snaps into place),
  double-tap for fit or 1:1, and hold for a loupe with the pixel's value and
  sky position. A compass from the image's WCS, a scale bar, and the
  crosshair's coordinates, copied with a tap. **Adjust**: automatic, 99.5 %
  or min–max cuts, a histogram with draggable black and white points, five
  stretches and the colour maps. **Verify**: DATASUM and CHECKSUM from the
  file's own bytes, statistics and the WCS; the whole header, searchable;
  every HDU. Hold **Compare** to blink two images aligned on the sky. Share
  a picture of the view, or the file.
- **The Cube viewer.** Step through the channels with the cube's mean
  spectrum under your thumb, a tick for each channel and a firmer one on a
  peak. Hold a spaxel to read its spectrum and drag along it to move the
  channel; moment 0 maps; the 3D volume on iPad and recent iPhones. Verify
  the spectral axis, the values and the blank channels.
- **Files, header first.** Open a file from Files, Mail, AirDrop or your
  storage, and see its HDUs and cards before any pixels move. Keep files on
  the device, see what Verbinal uses, and clear what you no longer need.
  Two samples to try at once, M31 from Hubble and GN-z11 from Webb, with
  their attribution.
- **No account needed** for the viewers and the files. The Portal and
  Compute show a lock until you sign in, and the link for an account goes
  to canfar.net.
- **The Portal.** The platform's load as rings; your sessions, with renew,
  events, logs and delete; launch a session or relaunch a recent one; your
  batch jobs; what needs your attention; and a reminder before a session
  expires.
- **Compute.** Run Python or Bash on your own CANFAR session, follow each
  run, and open the files it writes.
- **The menu**, behind your initials: your account, your files on the device
  and in your storage, Settings (reminders, the downloads cap, Language, AI
  Compute) and Help. The four tabs stay at the bottom.
- **A welcome after the Terms**: what works without an account first, then
  what an account adds. **Help ▸ Welcome to Verbinal** shows it again.
- **Language** in Settings opens Verbinal's page in the iOS Settings app,
  where iOS keeps each app's language. In English and French, with
  VoiceOver.

### Fixed
- **An expired session asks you to sign in again**, on iPhone, iPad and the
  Mac (the Mac from its next release). It asked nothing when the app opened
  with an expired session; a renewal's state leaked into the sign-in that
  followed it; and nothing checked again when the app came back to the
  front, which now happens when the last check is 15 minutes old. Seen on
  screen at launch, mid-use, with a sheet open, and with a real CADC expiry
  on the Mac.

## [1.4.1] - 2026-10-20

One session per assistant, a sign-in that renews itself, an observation's
files in Research and **Move To…**, your work in your storage on every
device, kept by revision with the conflicts yours to choose, and GPUs in
the launch form (see `docs/plans/34-dev-1-4-1.md` to
`docs/plans/46-move-to.md`).

### Added
- **An observation's files download into Research.** The download button
  of a file in an observation's **Files** tab downloads it with Verbinal,
  no browser, and Research keeps it with the observation, beside its main
  file. The file then has buttons to open it, show it in the Finder, and
  remove it (the trash asks first; the observation and its notes stay).
  Research's detail lists the files, with where each is.
- **A download folder you see and choose.** Downloads go to your download
  folder, never over another file: Downloads, until you choose another in
  **Settings ▸ General ▸ Downloads**, or with **Change…** where you
  download. When the folder you chose is not there, downloads go to
  Downloads, and Verbinal says so.
- **Verbinal's data in your storage, on every device.** A manifest in your
  storage, `.verbinal/manifest.json`, says which kinds of Verbinal's data
  you keep there and where; every Verbinal you sign in to reads it. Verbinal
  syncs them right after you sign in, quietly, and never deletes anything:
  the package lists of CANFAR images probed from any device reach Image
  Discovery, and a Remote Compute result that came while Verbinal was not
  watching reaches its run. **Settings ▸ Storage** shows each kind, its
  folder and what the last sync did, with **Sync Now**.
- **Your work on every device, part by part, if you want it.** **Settings
  ▸ Storage ▸ Your Work in VOSpace** has a switch for each part of your
  work, each off until you turn it on: Research (your observations'
  details, notes, tags and quality, not their files), marks on images, sky
  bookmarks, workflows, saved queries, recent searches (the last 100),
  guides for assistants, Remote Compute history, batch job history, your
  added images, recent launches and Portal launch defaults. A choice made
  here is made for every device you sign in on. Only accounts with CANFAR
  storage sync, and only while your `.verbinal` folder is private;
  sign-ins, what assistants may do, session logs and the files on this Mac
  never leave it. A guide an assistant proposes reaches your other devices
  once you apply it.
- **Changes kept by revision, and the conflicts yours to choose.** Each
  copy in your storage says which revision it is, which one it was made
  from and which device wrote it; no device's clock decides. Changes to
  different fields of an item, such as a note's text on one Mac and its
  tags on another, are both kept. When two devices changed the same field
  differently, the version in your storage stays and this Mac's waits in
  **Settings ▸ Storage ▸ Conflicts**, with **Keep This Mac's** and **Keep
  the Other's**. When one device removed what another changed, the change
  is kept and you are told, with **Remove It**. Assistants read them with
  `list_sync_conflicts` and propose a choice with `resolve_sync_conflict`.
- **Results in your storage too, if you want them.** With **Results**
  turned on in **Settings ▸ Storage**, each download, cutout, search export
  and figure Verbinal keeps on this Mac goes to `Verbinal-Results` in your
  storage as well, in the background, and waits while your storage cannot
  be reached. A search's **Export** has **To Storage**, which puts the file
  in `Verbinal-Exports` (assistants: `export_search_results` with
  `uploadToVOSpace`).
- **Marks follow their file.** Marks and sky bookmarks are kept with the
  file they are on, an archive file or a file in your storage, however it
  was opened, so every device that syncs them shows them on that file.
- **Research files on this Mac and in your storage.** A laptop and a cloud
  beside each of Research's files say where it is: on this Mac, in your
  storage, or both. **Move To…** copies or moves an observation's files
  between this Mac and your CANFAR storage (`Verbinal-Results/research/`):
  both places side by side, each file now and after, **Copy** or **Move**,
  your storage's free space, and a button that says what happens. A move
  copies first and removes the other copy only once the new one is there;
  a file's last copy is never removed, and a file of the same name in your
  storage is never written over. **Remove Files…** asks which files to
  remove from this Mac, and says which have a copy in your storage.
  Assistants: `show_move_to`, `get_move_to_view` and `move_research_files`;
  for one file, `send_research_file_to_storage`,
  `get_research_file_from_storage`, `remove_research_file_from_mac` and
  `remove_research_file_from_storage`; each file's `places` in
  `list_downloaded_observations`.
- **Image package lists on a new device.** On a new Mac, the package lists
  your probes made elsewhere come from your storage once you sign in, and
  Image Discovery's rows turn to discovered as they arrive. **Discover
  packages** on an image probed elsewhere reads its list from storage, with
  no job; a list from an older probe is marked, with **Re-run discovery**.
- **How far, and Pause, on the activity bar.** A task that counts says how
  far it has got, such as **120 of 288**. Work that can wait, such as the
  storage sync, has **Pause** and **Resume**, says who paused it, and stays
  paused after Verbinal quits. Assistants: `pause_activity`,
  `resume_activity`, and the counts in `list_activity`.
- **When your storage is slow or out of service.** Each request is asked
  again twice; a sync that still fails is on the activity bar with why and
  when Verbinal tries again (after 1, 2, 4 … up to 30 minutes, and at once
  when the network comes back), with **Retry** (assistants:
  `retry_activity`). A sync that waits longer than 10 seconds says
  **Waiting for your CANFAR storage…**.
- **GPUs.** Platform Load has three rings, CPU, RAM and GPU, the last
  *Not reported* until CANFAR reports its GPUs. The launch form's Standard
  tab has **Use a GPU**; Advanced, Headless and batch jobs have a **GPUs**
  count through the counts CANFAR offers, greyed while it offers none; and
  **Settings ▸ Portal** has **Use a GPU by default**. Recent Launches shows
  a launch's GPUs. Assistants: `get_platform_load` gives `gpu`,
  `launch_session` and `launch_headless_job` take GPUs and refuse counts
  CANFAR does not offer, and `describe_app` explains how.
- **An assistant's session lasts.** An assistant you allowed keeps its
  session when Verbinal restarts: no new window, the same log. A second
  `start_session` answers `alreadyStarted: true`. A session ends after an
  hour without a call (**Settings ▸ AI Agent ▸ Sessions**, from 15 minutes
  to a day), with **End Session** in Session Logs, or when you turn
  external AI agents off; the assistant is told why.
- **Select Area in the FITS Viewer.** Turn on **Select Area**, beside
  **Export Figure…**, or hold ⌘, and drag a box on the image: **Export
  Figure** opens on that area. Assistants can turn it on for you
  (`set_fits_view` `selectArea`).
- **Two workflow templates:** *A survey on CANFAR: from a query to
  candidates*, and *Set up the assistant for discovery work*.
- **Tools:** `list_storage_kinds` and `sync_storage`;
  `download_observation` with `file` keeps that file among the record's
  `files`; `remove_downloaded_file` takes `file`;
  `get_downloaded_observation` lists `files`; `describe_app` says how long
  an idle session lasts; `read_vospace_file` gives an image (PNG, JPEG or
  GIF up to 1 MB) as an image, so an assistant sees the plots its jobs
  write; `show_compute_run` names the image a run ran on.

### Changed
- **Download asks no more where to save.** An observation's **Download**
  and **Download Cutout** go to your download folder, as an assistant's
  downloads always did.
- **Deleting an observation deletes all its files**, its main file and the
  ones downloaded one by one.
- **The Portal's cards refresh in place.** Each card has a reload button,
  Storage's too, keeps what it shows while it refreshes, and has a footer
  that says when it was updated, in 24-hour time. On reload, Storage's bar
  runs from empty to your usage; with Reduce Motion it stays still.

### Fixed
- **Your assistant finds Verbinal while it is running.** The relay an
  assistant's client starts finds the running app even when the address it
  was given is stale, and says whether Verbinal is not running or has
  gone. Verbinal keeps that address up to date, and a test run no longer
  overwrites it.
- **A change from another device during a sync is no longer lost.** The
  sync used to take it as seen and never bring it in. A change made while
  a sync runs goes when it ends; storage is read as it is now, not from a
  cache, so each change is written once; and the switches in **Settings ▸
  Storage** show your choice at once, two quick choices no longer undoing
  each other.
- **The launch form's Standard tab launches its own image.** After a
  launch with a custom image on Advanced, Standard launched that image.
- **Recent Launches is the same list everywhere.** Three copies of it,
  over one file, could disagree.
- **Side panels fit their narrowest pane**, and stay in it after another
  screen and back.
- **Workflows and Research keep to Verbinal's toolbar**, with none of
  their own over the screen.
- **Remote Compute makes its folders in your storage once, after
  asking**, with no failed writes in the log.
- **What assistants are answered.** `search_observations` gives the ADQL
  that ran, with its `TOP`; a write that waits answers `pending: true` and
  what it waits for; a failed auto-apply names its proposal;
  `get_headless_job` finds a finished job in the job history, and the job
  tools say which id each takes; `update_guide_tool` and
  `delete_guide_tool` take the guide's name; columns answer to
  `ra(j2000)` and `dec(j2000)`; `resolve_target` reads `service` in any
  case; VizieR's errors give the reason first; `list_downloaded_observations`
  finds records as the screen's filter does; `get_search_results` says its
  `state`; `open_ui` no longer opens a sheet over another; the ADQL check
  finds a bare column no table has. The guides say that what waits is
  chosen kind by kind, and that a session goes on while the client keeps
  its `Verbinal mcp` process.
- **Research's records move into the database only when you choose.** The
  menu beside Research's count says where they are kept, and **Move into
  the Database…** backs the file up, checks every record, and undoes it
  all on any mismatch; **Move Back to a File…** returns them. No launch,
  and no assistant, moves them.
- **A new colour map or stretch shows it is being drawn.** It is drawn
  at once, without the sliders' wait, and *Rendering…* shows in the
  image's corner while it takes long enough to notice.
- **Every load says how it went, the same way.** Loading, shown, or why
  not, with Try Again where trying again can help: the storage browser,
  the data train, an observation's detail, probe-job logs, the file
  browser and the launch form's choices too. A refresh that fails keeps
  what it showed; a cube whose open failed no longer shows the previous
  cube; the assistant server's warning that its address could not be
  written is shown (it was cleared as soon as it was set). Assistants
  read `state` in `get_fits_view`, `get_cube_view` and `blink_fits_tabs`
  (plan 38).
- **Try Again on the Portal's cards.** Platform Load, Storage, Batch Jobs
  and Active Sessions say why they could not load with Try Again, and
  keep what they showed; a failed delete or renew says so the same way.
- **The Portal's Canfar Images card has Reload**, as the other cards do,
  and Try Again when the catalogue cannot be loaded; a later load clears
  the old error, which used to stay.
- **Sign In, or your account, on every screen.** The toolbar's account
  control was only on Home and in Portal; it is now on every screen.
- **The FITS Viewer fits its window with no file open.** Its empty tab
  took more height than the window had, pushing the toolbar, the tabs and
  the activity bar out of sight, and showed the image controls beside no
  image. It now shows how to open a file and the recent ones, scrolling
  when the window is short, and the controls come once a file is open.
  The Cube Viewer's empty state scrolls the same way.
- **The FITS Viewer's side panel fits its width.** The five stretches
  needed more room than the panel has, which pushed everything in it past
  both edges; they become a menu when they do not fit.
- **A request that met an expired sign-in goes through.** When your CADC
  session expired, Verbinal signed you in again with the stored password,
  but the request that found it out failed anyway. It now waits for the
  new session and is retried; many at once sign in once. When a service
  refuses a sign-in CADC still accepts, Verbinal signs in once more, and
  without a stored password only that request fails.
- **The sign-in sheet says why it opened.** *Your CADC session ended.
  Sign in to continue.* It opens only when Verbinal cannot sign you in by
  itself.

## [1.4.0] - 2026-10-07

Catching up with Verbinal for Windows 1.4.1 (see
`docs/plans/10-windows-catchup.md`).

### Fixed
- **A code run's result is taken even when it comes late.** A run whose
  result could not be read at sign-in was closed as "no result" with its
  result waiting in your storage; and one given up on was never looked at
  again, though the request ran hours later when a session came up. A
  failed read now leaves the run open, and after sign-in a recent run
  marked "no result" is read once more.
- **The Remote Compute screen sees a session an assistant starts.** When
  an assistant started the compute session, the screen kept saying
  Stopped — Start enabled — until something else made it look again. It
  now reads the session at once, whoever starts or stops it.
- **A file in your Downloads is never replaced by an assistant's
  download.** Downloading from your storage into Downloads deleted a file
  of the same name already there. Yours is kept now, and the download
  takes a timestamp in its name; the answer says where it went.
- **Small things an assistant is told, said right.** A change waiting in
  Pending says `proposalID`, as an applied one does, and either spelling
  of an id is taken back. A call that answered no longer advises asking
  again because of something it handled on the way. A column that does
  not exist is called that. The brief no longer says long work blocks.
- **A launch shows its session without a click, and leaves no form
  behind.** The progress window closes by itself a moment after a launch
  goes through. The launch form closes after it, not with it: closed
  together, the form could stay on screen alone once the window was
  minimized. A launch that fails keeps the form, to put right.
- **The main window comes back when an assistant asks.** With the
  window closed, an assistant's `open_ui` "Main Window" could not open a
  new one; it does now.
- **Remote Compute says when it cannot start.** A compute session whose
  image CANFAR could not pull showed "Starting" for as long as it sat
  there. It now shows **Not ready**, with why and a Stop button, and code
  is not sent to it until it is put right.
- **Hints dim a dark window so you can see it.** On a dark window the
  dimming round an assistant's hints was too faint to notice. It is
  stronger in Dark Mode.
- **Slow work that fails says why on the activity bar.** An assistant's
  call that carried on past its answer and then failed said only "It
  ended without an answer"; it now says what happened, such as the
  archive search not answering in time.
- **"1 item", not "1 items".** Counts of items — a Research collection, a
  Storage folder, a delete under way — follow the plural rule, in English
  and French.
- **Recent files that are gone leave the list.** The viewers' recent files
  kept files since deleted, and temporary figure files. A file no longer
  there drops off when the list is read, and a temporary file never joins
  it.
- **An assistant's answers say what is so.** Your own guide tools are an
  area of their own, "Your guide tools", not "Other — not yet sorted". A
  health check no longer tells an assistant to sign you in when a service
  answers its anonymous probe as it should. A change that finds nothing to
  do says `changed: false` and what was there. Going to a screen says when
  no Verbinal window shows. An export says its rows and columns — the
  columns shown in the table. The cube camera answers the angle it moves
  to, held to 80°.
- **A code run never stays "running" for days.** A run on the compute
  session was watched only until you signed out or quit; one sent before
  then stayed "running" for good. After you sign in, every run still out
  is looked at again: its result is read if it came meanwhile, a run with
  time left is watched again, and one past its time with nothing back is
  closed as "no result", saying why that may be.
- **An assistant's picture of the window shows its hints.** `capture_view`
  left out the rings and bubbles an assistant had put up, so it could not
  check what you were shown. The picture now has them drawn over the
  window, as you see them.
- **An assistant gets an answer within 45 seconds, and slow work carries
  on.** An assistant's client can give up on a call after a minute, while
  some of Verbinal's waited two. Now every call answers within 45 seconds;
  one still working says it carries on and shows on the activity bar
  until it ends, instead of being cut off.
- **The file browser opens your Downloads folder.** It showed "Couldn't
  load this folder: The file "Downloads" couldn't be opened": in the
  sandbox, the folder it started from is a link to your Downloads, and it
  listed the link instead of the folder. It now starts at your own
  Downloads and lists whatever folder a link points to.
- **A file from another part of an observation says where it is.** An
  observation's file list covers all its planes, but a download by name
  looked only in the plane asked for, and refused a file the list had
  just offered. Each file now says its plane and that plane's publisher
  ID, and a download from the wrong plane is refused with the right one.
- **A batch job CANFAR has dropped reads "gone", not "pending".** An
  assistant reading the logs or events of a job CANFAR no longer lists
  was told it was still pending, and would have polled it for ever. It
  is now told the job is gone, and that Batch Jobs ▸ History keeps what
  is known of it; a probe's logs say the same once CANFAR has dropped it.
- **An assistant's malformed change is refused, never reported done.**
  Bulk note updates took items of any shape; one with its fields under a
  wrong key said it had updated two notes and wrote nothing. Every tool
  now refuses a key it does not take, at any depth, naming where it is,
  and a note change with nothing in it is refused. The bulk note tool,
  the cube's opacity curve and the results table's units now say the
  shape and the values they take.
- **A launch is on the activity bar, and trying it again cannot start a
  second one.** An assistant's session launch, and a relaunch from Recent
  Launches, now show on the activity bar like a launch from the form.
  CANFAR can take a launch and not answer; applying it again now first
  looks for the session or batch job the failed attempt may have made,
  and launches nothing if it is there. Deleting again a session that is
  already gone counts as done. A change that ran out of time says it may
  have gone through, instead of pointing at an activity feed with no
  record of it.
- **Batch Jobs opens with no jobs too.** With nothing listed on CANFAR,
  the Batch Jobs card could not be opened, so its History — the jobs
  CANFAR no longer lists, and why they failed — was out of reach, and
  nothing said the card opened anything. A **Jobs & History…** button on
  the card opens it either way, on the first tab with anything in it:
  History when nothing runs.
- **Batch Jobs keeps up with thousands of jobs.** With ten thousand
  jobs, opening the list took two seconds and every check froze it again.
  It now shows the newest 500 at a time, with **Show More** for the next
  and a filter by name, image or id — on every tab, History included,
  where it finds why a job failed too — that finds any job; a check that
  finds nothing new changes nothing on screen. When many jobs end
  between two checks, one notification says how many finished and how
  many failed, instead of one each. History takes each finished job once
  and is written once per check, so a long list of finished jobs no
  longer pushes out the failures History keeps the reasons for. An
  assistant gets the job list a page at a time, newest first, with
  counts for every state, and can ask for one state or a name.
- **Closing the main window closes Verbinal's other windows.** Settings,
  or the Launch Session form, stayed open, with nothing behind it, after
  the main window closed. Now every other window of the app closes with
  the last main window, the forms it was showing do not come back with
  the next one, an assistant's hints go, and a session request still
  waiting is declined — nobody is there to allow it.
- **VoiceOver names more of Verbinal.** Storage's files read as one row
  each — the file, its kind, size and date — instead of loose text and an
  icon read as "Move"; the Search form's fields say what they are; every
  text editor (the ADQL query, Remote Compute's code, notes, instructions)
  has its name. A test now fails on any control without one, on every
  screen.
- **Deleting a session works for every type.** Skaha's session delete
  leaves a desktop's apps running and cannot stop one: ending a desktop
  now stops its apps first, and `delete_session` with a desktop's `id`
  and an app's `app` stops just that app — before, a desktop app's id
  ended its whole desktop and left the app running. `list_sessions` lists
  the desktops' apps. And because CANFAR answers a delete it could not
  make as it does one it made, the platform is asked afterwards: a
  session still running fails the delete, saying so, instead of a
  success that was not.
- **A download that takes over five minutes finishes.** A download with a
  progress bar failed at five minutes however steadily it arrived; only a
  five-minute stall ends one now, as with uploads.
- **The login's password field shows and hides the password** — an eye
  beside the field shows what was typed and hides it again, keeping the
  cursor in the field. Return in the password field and the Log In
  shortcut could send two sign-ins for one key press; it now sends one.
- **A Research record is found however your assistant names it** —
  `open_cube`, `open_fits_file`, `get_downloaded_observation` and the FITS
  tools took only a record's id, and one typed a digit off read as a
  record that could not be opened. They now take its id or a prefix of
  it, its publisher id or its observation id, and a miss one digit off
  an id names the id it most likely means.
- **The session limit is said only where it applies** — the launch
  sheet's "Session limit reached (3/3)" showed on the Headless tab too,
  though the limit is for interactive sessions and CANFAR takes batch
  jobs past it; a QA pass read your assistant's batch launches as
  bypassing it. It now shows on the Standard and Advanced tabs only.
- **A search on an archive that is down says so** — with CADC's archive
  not answering, a search kept its spinner for about four minutes, trying
  again after each two-minute timeout, then said "The request timed out."
  A search that gets no answer in two minutes now stops and says CADC's
  archive is not answering; after ten seconds the screen shows how long
  it has waited, beside Cancel; your assistant's `search_observations`
  says the same.
- **Your assistant can tell which build it is talking to** — this
  release reported itself as 1.3.4, and a QA pass took it for the wrong
  build. It now says 1.4.0, and `describe_app` gives the commit the build
  was made from (`buildCommit`).
- **Remote Compute says how many cores code may use** — on CANFAR,
  Python's `os.cpu_count()` and `os.sched_getaffinity(0)` both count the
  whole node (192), not the four cores a session has: CANFAR holds a
  session to its cores with a CPU quota. The Remote Compute screen and
  your assistant's `run_code` say to size a pool of workers from that
  quota, `/sys/fs/cgroup/cpu.max`, with a two-line snippet.
- **Your assistant's picture of the window shows all its text** —
  `capture_view` drew the window's layers itself, which leaves out what
  macOS composites: the Portal's header and the Cube Viewer's side panel
  came out as grey bars, and the spectrum's axes blank. It now takes the
  window as it is on screen — a sheet when one is open — and needs no
  Screen Recording permission, as the window is Verbinal's own.
- **A Research record saved under a malformed ID is corrected** — a
  record kept in September as `ivo://cadc.nrc.ca/CFHT/1525350` (a slash
  where `?` belongs) was never looked up in the archive, so it showed
  only its number and size. The check of Research records now gives it
  the ID it means, `ivo://cadc.nrc.ca/CFHT?1525350`, keeps its note with
  it, and fills in its details; it runs again on Macs that already had
  the first check. A second such record, whose observation Research keeps
  already, is marked as a duplicate — in its detail and, for your
  assistant, `duplicateOf` — for you to delete.
- **A spectrum exports as a figure** — Export Figure on a spectrum
  answered "No rendered FITS image is open". The spectrum view now has
  Export Figure (PNG 2×, 4× or PDF): the plot as shown, titled by the
  object and instrument, with its axis units and error band, in your
  export style's light or dark. An HST file's target (`TARGNAME`) titles
  it, not the file's name, and the plot says how large the error is — a
  high-S/N spectrum's band can be thinner than its line. Your assistant's `export_fits_figure`
  writes it too, and says that a region or marks are for images.
- **Every file in Downloads reads as `~/Downloads`** — figure exports
  reported a path inside Verbinal's own container, other files
  `~/Downloads`, so they seemed to land in two places. It is one folder
  (the container's Downloads is a link to yours); every export,
  download and answer now names it as `~/Downloads/…`, and a record's
  path is shown the same way.
- **Image inspection finds every Python in an image** — `astroai/improc`
  listed one Python package, pip, though it ships astropy and numpy: its
  science packages come from apt, for Debian's `/usr/bin/python3`, while
  the `python3` first on its PATH is a separate build with none, and the
  probe asked only that one. The probe now asks every interpreter it
  finds for its own packages (each by its path), without needing pip. A
  manifest the older probe made is probed again the next time the image
  is inspected, and an answer from the cache says so, with when it was
  taken — your assistant's `discover_image_packages` answered "applied"
  at once, as if it had probed.
- **Starting the compute session says the size it has** — when a
  session was already running, `start_compute` answered with the size
  asked (4 cores, 8 GB) while it kept a smaller one. The answer, the
  activity feed and the Remote Compute screen now say whether a session
  was launched or kept, the cores and memory it has, and how it differs
  from what was asked.
- **Deleting a session that does not exist says so** — CANFAR answers a
  delete of an id it does not have with success, so a typo or a stale id
  read as deleted: a bulk delete of one real and one made-up id said
  "Deleted 2 of 2". Verbinal now checks the ids against the platform's
  list first; one it does not list is not sent, and the delete — single
  or bulk, yours or your assistant's — names it: "no such session".
- **A suggested cutout is cut the way its file is** — `get_cutout_options`
  listed a downloaded JADES file as cut locally and suggested a cutout of
  it by CADC, and `download_cutout` with no region asked CADC for a file
  only this computer could cut. The suggestion now names the file's own
  way of cutting.
- **No empty tab beside an opened cube** — opening a cube left the Cube
  Viewer's empty starting tab open beside it, which `list_open_tabs`
  listed with no path. A file that opens now replaces a tab nothing was
  ever opened in, in the Cube and FITS viewers alike.
- **Batch Jobs always says how many are running, pending, done and
  failed** — counts of zero were left out, and with no jobs there was no
  summary at all, so an empty queue looked like a card that had not
  loaded. The Portal's Batch Jobs card now always reads, for example,
  "0 running · 0 pending · 1 done · 1 failed".
- **Pending changes are one click away on every screen** — the robot that
  opens Pending, where a destructive change always waits for you, was
  missing from the home screen and the Portal, where sessions are launched
  and deleted, and showed only while external agents were on. It is now in
  every toolbar, always, with its count, and your assistant can point at it.
- **Smaller things the QA pass found** — using a workflow template again
  makes a new copy every time, numbered so it is not a lookalike
  ("… (2)"), and your assistant's `use_workflow` returns the copy's id; a finished task on the activity bar no longer
  shows the stage it had reached, and remote-compute runs are their own
  kind (`compute`); your assistant's `save_fits_bookmark` returns the new
  bookmark's id; a registry image with no session type says, to your
  assistant as on screen, that the Standard launch tab cannot offer it;
  and Research lists observations newest first, a re-download at the top.
- **The activity bar says who started each task** — a "Delete session"
  line could not say whether you or your assistant had asked, and an
  assistant's session deletes and renewals never reached the bar at all.
  Every task now says who set it going — you, your assistant, or Verbinal
  itself — on the bar and in `list_activity` (`startedBy`), and an
  assistant's `delete_session`, `renew_session` and `delete_sessions_bulk`
  go the Portal's way, onto the bar; a bulk delete is one task that names
  the sessions it could not delete. An image inspection your assistant
  starts is labelled as its own too — it read "You" — and a batch job
  your assistant launches is on the bar at all, as its own, with its id.
  A task that repeats one that failed — a failed change applied again —
  says "again", rather than looking like the same task twice.
- **Session and launch details say what they are** — for assistants, a
  recent launch now names the project its image came from (an assistant's
  launches recorded none), a flexible session's cores and RAM say
  "flexible" rather than nothing, and a session with no events has none,
  rather than one called `<none>`. A session CANFAR still calls Pending
  after its container has started is explained by `get_session`
  (`note`): the platform says Pending until the session is ready.
- **Storage quota in the gigabytes it says** — a 200 GB quota showed as
  186.26 GB, counted in 2³⁰-byte units. It is now counted as Finder
  counts, 10⁹ bytes to the GB, on the Portal and for assistants.
- **Your assistant sees and can point at more of the app** —
  `get_current_view` now says which observation's detail is open in
  Search and which Research record is selected; the home tiles, the
  Search tabs, form sections and results controls (export, columns,
  pages, filters), each Portal session card's Renew and Delete, the
  Storage toolbar and every Settings section can be pointed at; and `get_platform_load` says when the platform did not
  report how many sessions are running, instead of promising counts it
  did not have.
- **A recent search is named after what you looked for** — an M101 search
  in CFHT was kept as "CFHT". It is now "M101 · CFHT", the target first.
- **VizieR cone searches return the nearest rows, and only the columns
  asked for** — with a row cap the rows were any in the cone, with no
  separation, and a Gaia DR3 search brought back ~250 columns. Rows now
  come nearest first with their separation (`sep_arcsec`), and
  `vizier_cone_search` takes `columns`. Only the VizieR mirrors that
  answer are tried and checked — two of the four listed no longer
  existed, and one answers only over plain HTTP.
- **A transient's name finds it however it is written** — `AT 2023ixf`
  found nothing, though `SN2023ixf` did. A name such as `AT 2023ixf`,
  `2023ixf` or `SN 2023ixf` that finds nothing is now tried in the
  spellings NED and SIMBAD know, and a miss says which it tried and that
  NED, SIMBAD and VizieR were asked.
- **The ADQL checker catches a column two joined tables share** — a bare
  `obsID` in a Plane–Observation join passed, and CADC then answered that
  it was ambiguous. And a query the checker knows is wrong, `LIMIT` and
  the like, is no longer sent at all, whether you run it, your assistant
  does, or a saved query does: it says what to write instead, and
  `set_adql_editor` answers `executed: false` for it.
- **Each calibration level of an observation is its own search result** —
  the rows of one observation shared an id, so selecting or opening one
  could land on another (and an assistant could not choose the level with
  `open_observation_detail`). A row is now its plane's publisher id.
  Proposal IDs such as `GN-2011A-Q-1` are text, not numbers, and the
  Download column is the plane's publisher id, not a yes or no.
- **A linked crosshair says when a tab shows another part of the sky** —
  a GOODS-S frame linked to COSMOS frames gave no sign that the crosshair
  had nowhere to land. With the crosshair linked, the tab bar names the
  tabs that share no sky with the one you are in, and `set_tab_sync`
  returns them (`fieldsApart`). The warning that a sync may be imprecise
  names the tabs without a precise WCS too (`impreciseWCS`).
- **Your assistant's spectrum probe says what the numbers are** —
  `probe_cube_spectrum` returned a whole spectrum as bare values (3610 of
  them, about 60 KB) with no wavelength and no unit. It now gives the
  cube's unit, each value's place on the spectral axis with the axis's
  type and unit, and takes a channel range and a binning.
- **North Up keeps the whole image in view** — turning an image north up
  kept its zoom, so a tilted frame lost its corners off the window. A view
  showing the whole image now shows all of it turned; one zoomed in on a
  part keeps its zoom.
- **Images and cubes open on a better first look, still linear** — a JWST
  deep field opened washed out, its sky mid-grey and every faint galaxy
  white, and a cube opened nearly black. Both viewers now start with black
  a little below the background and white where the brightest percent
  begins, leaving out a mosaic's zero border; the FITS **Auto** button and
  the Cube Viewer's **Auto** (and R) give the same, and the cube's old
  window is its **99.9%** button. For assistants, `set_cube_view` takes
  `autoWindow: "auto"`.
- **The picture your assistant gets of the Cube Viewer shows what you see**
  — a slice came back at the cube's own size (53×55 for the Europa cube)
  whatever `maxPixels` asked, a volume came back on white while the viewer
  was dark, and the spectrum was left out. `get_cube_image` now draws the
  slice at the size asked for with its pixels kept sharp, on the viewer's
  background, with its marks and the probed spectrum.
- **The picture your assistant gets of the FITS Viewer shows the marks** —
  a callout on the image, and in a figure export, was missing from
  `get_fits_image`. The marks are now drawn on it the way the viewer and
  a figure draw them, and the caption counts them.
- **Remote Compute says when its session no longer matches Settings** — a
  session keeps the image and size it started with, and code went to an
  older one silently (Settings said 0.0.1, 4 cores, 8 GB; the session ran
  0.0.2 with 1 core and 1.07 GB). The screen now says how it differs, with
  **Restart with New Settings**, and its status shows the session's own
  size. For assistants, `get_compute_state` reports `drift`, and `run_code`
  says when it ran on such a session.
- **Storage warns when a file that usually holds secrets is public** — a
  CANFAR home had `.token`, `.config`, `.globus-init.sh` and `.bashrc`
  readable by anyone, and nothing said so. Storage now marks such a file
  or folder and says so above the list, with **Make Private** (also on any
  public item's context menu), which takes away public access and leaves
  group access as it is. For assistants, `list_vospace_path` and
  `get_vospace_node` flag it (`exposedSecret`) and the listing says what
  to do. A desktop session's `.vnc` folder and `.Xauthority` count too.
- **A proposed change nobody applies expires after 3 hours** — one sat in
  Pending for six days, ready to apply against a world that had moved on.
  Each proposal now says when it expires; once it has, it leaves Pending
  unapplied and History says so. For assistants, `get_proposal_state`
  answers `expired`, `list_pending_proposals` gives `expiresAtISO`, and
  `list_events` reports `proposalExpired`.
- **Assistants meet your AI Guide tools before anything else** — rules
  you wrote for them, such as where results go in Storage, were seen only
  by an assistant that thought to list guide tools. `describe_app` now
  opens with them, and `get_current_view` includes them.
- **Pending's History says who applied each change** — you from Pending,
  auto-apply, or your assistant's background start. Before, the three
  looked the same, and a deletion could be put down to you only by its
  timing. For assistants, `list_events` reports `appliedBy`.
- **Instructions for future assistants always wait for you** — adding or
  changing an AI Guide tool, or rewriting a tool's description, changes
  what every assistant after it is told, and it applied at once when
  auto-apply was on: an assistant, or text planted in a file it read, could
  steer the next one unseen. These four changes now always wait in Pending
  for your approval, as deletions do, and the tools and `describe_app` say
  so.
- **A change that failed to apply says why** — a background apply that
  failed put its proposal back in Pending with no word of what went
  wrong, and withdrawing it did not give its place in the assistant's
  budget back. The reason now stays on the proposal — in Pending, in
  `get_proposal_state` and `list_pending_proposals` (`failureReason`),
  across a restart — until it is tried again; and `withdraw_proposal`
  returns the slot (`budgetRemaining`). A change still being applied —
  an image probe can take ten minutes — says since when
  (`applyingSince`), and one Verbinal quit during comes back failed,
  saying so, rather than quietly pending again.
- **A batch job your assistant launched says so** — in the Batch Jobs
  History and `list_job_history` (`origin: agent`), even when it ends
  after Verbinal restarts; and `launch_headless_job` answers with the ids
  of the jobs it started. `export_fits_figure` and `export_cube_figure`
  answer with the file they wrote (`file`).
- **Batch Jobs History keeps jobs the app did not see finish** — a job
  that ended while Verbinal was closed, or before its first look, was never
  recorded, and CANFAR later forgot it. Every finished job the history
  lacks is now kept when first seen, in its place by time; image-inspection
  failures from before the history existed are added once. A probe job
  that fails on CANFAR says so (`job_failed`) with the line of its log
  that reads as an error — not a status line printed after it — or, when
  it logged nothing (an image that would not pull), its last warning
  event, rather than "unknown" and "Failed".
- **A Research record describes the file it holds** — a record kept the
  details it was given, so one could say g band for a u-band file (the M31
  MegaPipe tile); and when DataLink had nothing, the science file could come
  from another plane of the observation. A record's target, instrument,
  filter, position, calibration level and preview are now the archive's for
  the plane its file belongs to, completed by what was given and, for the
  collection and observation id, by the publisher id; the file is only ever
  that plane's. A malformed publisher id (`ivo://cadc.nrc.ca/CFHT/1525350`)
  is refused, with the one it likely means. A record gets these details
  when it is added — from Search's Download and Save to Research too, in
  the background — rather than staying blank where the search row had
  nothing. What the archive answers is kept on this Mac, in Verbinal's
  database, so it is asked once: after each sign-in the records it has
  not answered for are asked, two at a time, with the progress on the
  activity bar and at the top of Research; the check of 35 records had
  taken about twenty minutes, one at a time. When the archive does not
  answer — CADC down — the check stops after its first few requests and
  says so, rather than waiting each one out and calling it a success. A record whose publisher id
  names no product (`CFHT?1573200`, whose observation has two) takes its
  details from the product whose file it downloaded.
- **Choose which of an observation's files to download** — your assistant's
  `download_observation` takes `file`, one of the names `get_data_links`
  lists, so a STIS spectrum's 80 KB `_x1d` can be kept rather than the
  10 MB `_flt` image.
- **An observation's footprint is read from current archive records** —
  CAOM 2.4 outlines (`points/point`) were not recognised, so
  `get_observation_caom2` and the detail's Footprint had none.
- **Reading a Storage file in chunks reads the whole file** — ARC answers
  some requests for part of a file with all of it, and `read_vospace_file`
  kept the first bytes, so every `offset` returned the file's start. The
  whole answer is now cut at the offset, and `totalBytes` is the file's
  size. A file's `contentType` is decided one way everywhere — its
  extension's type, else the server's — so a `.py` is Python in a listing
  as when read, and a dotfile such as `.bashrc` is text (`.DS_Store`
  excepted); and `list_vospace_path` says `truncated` when the folder
  holds more than `limit` entries.
- **Updating a saved query changes it, not a copy** — an update, yours or
  your assistant's `update_saved_query`, added a second row with the same
  id, and the copies crowded older queries out of the list of twenty. An
  update now replaces the query and brings it to the top. Saved queries
  from before are tidied once, on first launch: the newest row of each is
  kept, and `&amp;` in a name, description or tag is `&` again, as typed.
- **A download that holds nothing is not kept as one** — an observation
  with no files came back as a 0-byte package or a tar of 1024 zero bytes,
  and Research recorded it as downloaded. A download is now refused when
  it lands empty, as an empty tar or zip, or short of the length the
  server announced; and a record whose file is missing, cannot be opened,
  or holds nothing says so in its detail, with **Download Again** — a file
  saved outside Verbinal's folders is checked through the access you gave
  it. For assistants, `list_downloaded_observations` reports `fileProblem`,
  and such a record is not `downloaded`.
- **fpack images decode correctly** — a Rice block that cfitsio stores
  raw (noise, cosmic rays, anything busy) was read as Rice codes, and the
  rest of the tile came out as horizontal streaks: every CFHT `.fz` frame
  was unviewable, and local cutouts of them were wrong. The decoder now
  follows cfitsio block for block, reads 8- and 32-bit integer images as
  well as 16-bit, and is checked value for value against files cfitsio
  wrote; a truncated tile is an error, not quietly filled in. A file that
  does not say how wide its Rice integers are is read as cfitsio reads
  it, 32 bits — CFHT's frames are such files, and refused to open. Quantised
  floating-point fpack images are still refused, with a message saying so.
  The header of a compressed image is the image's own, as cfitsio shows
  it: `BITPIX`, `NAXIS1` and `EXTNAME` once each, without the table's
  cards mixed in (`get_fits_header` and the header panel) — nor fpack's
  name for the table, `COMPRESSED_IMAGE`, nor the blank cards that
  reserve room in it. `get_fits_header` takes `keywords`, to return only
  the cards asked for (`NAXIS`, `CRVAL`, `DATE-OBS`).
- **The Portal fits its window** — the grid could give its first column
  the whole window, so Storage and Batch Jobs went off the right edge and
  the session and image cards were cut; and a row's cards were as tall and
  wide as their contents. Each card is now its columns' share of the
  window and its row's height, and a card still waiting for sign-in keeps
  its place without leaving a gap.
- **A full image reference on the launch form's Advanced tab** — pasted,
  or given by your assistant's `show_launch_form`, it was put under the
  chosen registry a second time (`images.canfar.net/images.canfar.net/…`)
  and the launch was refused; a pasted `https://` was kept as part of the
  name. It is now used as it is, without the scheme or spaces.
- **Storage shows the folder last asked for** — a listing that answered
  late (a slow folder, then a quick click elsewhere) replaced the newer
  one, leaving the breadcrumb and the files out of step.
- **Sexagesimal rounding** — a position just under a whole minute printed
  as `23h59m60.00s` in the FITS and cube viewers, bookmarks and figure
  legends; the carry now happens everywhere a position is written, from
  one formatter that the search table shares.
- **Go To in the FITS viewer** reads a position as the rest of the app
  does: decimal degrees with a point or a comma (a French Mac types
  `10,68`), or sexagesimal. A position it cannot read now says so instead
  of doing nothing.
- **Viridis is viridis** — the FITS and cube viewers drew a teal-to-orange
  approximation, and figures went out labelled VIRIDIS. Viridis, inferno,
  magma and plasma are now matplotlib's own 256-entry tables (the other
  three had been 9-point approximations, up to 17/255 off), so a colormap
  looks as it does in astropy and ds9.
- **Positions on distorted images** — SIP distortion (`-SIP` headers:
  HST's calibrated frames, many ground-based pipelines) was ignored, so
  the crosshair, Go To, bookmarks, blink alignment and the agent's sky
  read-outs were up to ~8 px (0.3″) out toward the corners of a WFC3
  frame. The polynomial now applies both ways — sky to pixel is solved
  against it, starting from `AP`/`BP` when the header has them — and
  agrees with astropy to 1e-9° and 1e-6 px. Header values written with a
  `D` exponent (`1.5D-07`) are now read.
- **Your assistant while Verbinal is closed, starting or quitting** — an
  assistant started before Verbinal got a failed handshake and gave up on
  it for the whole session (Claude Code, Claude Desktop and others do),
  and one connected when Verbinal quit lost its tools until reconnected by
  hand. The bridge an assistant launches (`Verbinal mcp`) now answers the
  handshake itself, lists the tools Verbinal listed last time — each
  answering that Verbinal is not running and what to turn on, as a tool
  error the assistant reads — then connects when Verbinal starts, replays
  the assistant's handshake to it and tells the assistant its tool list
  has changed. A request Verbinal was holding when it quit is answered
  instead of left hanging, and a handshake is never held up by a stalled
  first connection attempt.

### Added
- **An assistant opens and closes anything that opens in the app.** It
  could open only folded sections, menus and a few sheets of its own,
  and close almost none: the QA pass left Cut Out up until you clicked
  Cancel. Now every sheet, popover, confirmation, alert and system file
  panel is known by name while it shows, and an assistant can close it
  as Esc or Cancel would, choosing nothing inside. It opens a sheet by
  its name when nothing has to be chosen first (Batch Jobs, Launch
  Session, About Verbinal…), or by pressing the one control that opens
  it (Cut Out…, Upload, Open FITS File…), as your click would, and it
  brings back the main window when it is closed, minimized or hidden. A file
  panel waits for you; the assistant's other tools keep answering
  meanwhile.
- **An assistant selects a tab or a segment, and fills the launch form's
  resources.** `select_ui` chose only a list's entries, so Flexible /
  Fixed and the Batch Jobs tabs were out of an assistant's reach. It now
  selects a tab, a segment or a radio button, as your click would, and
  still never presses a button that acts. `show_launch_form` also takes
  Flexible or Fixed and a fixed size of cores, RAM and GPUs, from the
  sizes the form offers, and launches nothing. `use_workflow`'s `name`
  titles the copy.
- **Search has a Radius field.** A cone search looked within 1′ of the
  target unless you knew to type a radius after it ("M101 0.2deg"). The
  Spatial section now has a **Radius** field — degrees, or 5' or
  30 arcsec — kept with saved and recent searches; a radius typed after
  the target still takes precedence. An assistant sets it as
  `searchRadius`, and can start a search without waiting for it, so it
  can cancel one too.
- **Long lists in the launch form can be searched.** The Project and
  image pop-ups held hundreds of choices in a menu as tall as the screen.
  Past twelve choices, they now open a panel with a search field and a
  list twelve rows tall, scrolled to the current choice: type to narrow
  it, ↑ and ↓ to move, Return to choose, Esc to close. Short lists stay
  menus.
- **Your assistant can show you anything on screen, many things at once.**
  It reads Verbinal's windows the way VoiceOver does, so every control
  on every screen, sheet and Settings section can be pointed at — and
  each entry of a list (a recent launch, an image, a search, a query, a
  file, a batch job), its buttons saying whose they are. `show_ui_hints`
  puts up rings and bubbles with its words — a numbered tour, or the rest
  of the window dimmed — placed by rules: bubbles never overlap each
  other, never cover what they point at, stay in the window and keep off
  images. Something scrolled away is brought into view first. Hints go
  when their time is up, when you close one or press Esc, or when the
  screen changes; while you read one, it waits. Your assistant can also
  select a list's entry for you, as your click would, and open a folded
  section, the file browser or a menu on purpose. None of it presses a
  button or changes your data. These are hints on the app — not the marks
  on an image, which stay with its file (plan 27).
- **You allow each assistant session, and give it your instructions.** An
  assistant starts with `start_session`, saying who it is and what it is
  here for, and Verbinal comes forward with a window: the client and its
  connection, how the assistant presents itself — its own words, which
  Verbinal cannot check — and instructions for the session, up to 250
  words, filled from Settings ▸ AI Agent ▸ Session Instructions ("Use only
  Verbinal and its tools…" unless you set your own). Allow, and the
  assistant is given your instructions word for word and the session's
  id, which every entry of its log carries; Deny, and it is told to ask
  you first. The window waits as long as the assistant does, and closes
  if it stops waiting or disconnects. Until you allow a session, no tool
  but `start_session` and `describe_app` works (plan 25).
- **Verbinal speaks every MCP version, 2026-07-28 included.** An
  assistant whose client has no handshake — MCP 2026-07-28 — is answered
  in its own shape (`server/discover`, versions declared per request),
  alongside every earlier version, by the app and by its relay while the
  app is closed. An assistant that cancels a call stops what it was
  waiting for.
- **A reply says what its call took, and what that means.** A reply that
  asked CADC or CANFAR, took 2 s or more, or failed carries a `timing`
  block: each request's service, seconds and outcome in words, a verdict
  ("the CADC archive search did not answer in time — it is slow or down"),
  whether to retry, and the call's token in the session log. A deadline's
  error names what was still waiting. `list_activity` says what a running
  task waits on; `get_service_health` adds what Verbinal's own requests
  showed of each service (plan 23).
- **Session Logs, in Settings ▸ AI Agent.** A log of each assistant's
  session: everything that happened while it was connected — each change
  (created, launched, downloaded, deleted …) with who made it and why,
  the app's decisions and their rules, each call with the CADC and CANFAR
  requests it made and what their outcomes mean, failures, services
  failing and recovering. Read it session by session, filtered; export
  one or several as text or JSON Lines; delete closed ones. Kept 10 days,
  and 10 MB in all. Assistants read it with `get_session_log`,
  `explain_log_entry` and `list_session_logs`, export it with
  `export_session_log`, and ask to delete it with `delete_session_logs`,
  which waits for you in Pending (plan 23).
- **Every change an assistant proposes can say why.** Every write tool
  takes a one-sentence `why`; Pending shows it under the change, or "No
  reason given", so a delete's reason is read before it is applied.
  `list_pending_proposals` returns it, and it is kept with the proposal
  across a relaunch. The router takes it off before the tool sees its
  arguments, so no tool changed (plan 23 K).
- **A spectrum opens as a spectrum** — a FITS file whose data is a table,
  such as HST's `_x1d`, opened in the FITS Viewer as a blank image a row
  of bytes tall (38946×1). It now plots its flux against wavelength, with
  the units the file gives, each echelle order its own line and the error
  as a band, and a very small or very large flux written in a power of
  ten. A table holding no spectrum says so and lists its columns. Tables
  are in the HDU list with the images. For assistants, `get_fits_spectrum`
  reads the spectrum as plotted — columns, units, ranges and the points
  binned to `maxPoints` — from a Research record or the open tab, and
  `get_fits_view` says when the tab shows a table (`shows`).
- **Your assistant can see the window** — `capture_view` gives it a
  picture of Verbinal's front window, whatever screen, sheet or Settings
  section is showing, so it can check what the app shows instead of
  asking you.
- **A map of the tools for your assistant** — `list_apps` gives the app's
  areas and how many tools each has, `describe_app` with `app` gives one
  area's tools a line each, `search_tools` finds a tool by what it does
  (matching the query's words, not the whole phrase), and `man` gives one
  tool's full description and schema, or the nearest names for a typo.
  They read the tool list exactly as the assistant receives it.
- **Your assistant can show you where things are** — `point_at_ui` rings
  a control on screen with a short message beside it for a few seconds,
  and `list_ui_targets` lists what it can point at (the Search, ADQL and
  launch buttons, the AI Agent settings, the FITS Go To…). A name that
  matches no control — or two equally — points at nothing and lists what
  is there instead of guessing. `open_settings` opens Settings at a
  section and `close_settings` closes it; nothing is set for you.
- **Your assistant can see the viewers** — `get_fits_image` returns a
  picture of the FITS Viewer as you see it (zoom, pan, rotation,
  colormap, crosshair) with the exact map from a point in the picture to
  the file's pixel, so an assistant can point at what it sees;
  `get_cube_image` returns the cube's slice or volume. Pictures are made
  small enough for the assistant to receive.
- **Marks on FITS images** — mark what you are looking at: a circle or
  box around a source, a callout with a leader line to its label, or a
  label alone. Turn on **Draw** in the FITS viewer's new **Marks** panel,
  click the image (or drag to size the mark) and type its label; drag a
  mark to move it, a corner grip to resize it, double-click to rename it,
  and right-click it to copy its position (in the form the Search box
  reads), centre on it, search there, export or delete it. The panel
  lists the image's marks — each row goes to its mark — with a filter,
  colour, bold, label size and outline for the selected mark (or the next
  one), DS9 or JSON export and Clear All. Marks are pinned to the sky when
  the image has a WCS (so a mark finds the same place in another image of
  the field), keep their size on the subject as you zoom, turn with the
  view, and are kept with the file and extension — however its path is
  spelled — so they are there when you open it again. Cubes have marks
  too, in the Cube Viewer's panel: a cube mark lives on a channel — drawn
  on the slice showing it, and Centre on Mark goes to that channel — and
  the volume shows every channel's marks where they sit in the cube. Your
  assistant can mark too, and its marks say so: `annotate_fits` and
  `list_fits_annotations`, `annotate_cube` and `list_cube_annotations`,
  and for either viewer `update_annotation`, `select_annotation` (picks
  one out and centres the view on it), `remove_annotation`,
  `clear_annotations`, and `export_annotations`, which gives a file's
  marks — open or not — as a DS9 region file (sky in fk5 with sizes in
  arcseconds, pixels 1-based as DS9 counts them) or as JSON grouped by
  extension.
- **Figures of part of an image, with its marks** — the FITS viewer's
  Export Figure draws the image's marks and labels (a **Marks** toggle)
  and shows the whole image or the view on screen; a mark's menu has
  **Export Figure Around Mark…**. The legend gives the figure's own
  centre and field of view. For assistants, `export_fits_figure` takes
  `region` — the view on screen (the default), the whole image, a pixel
  box, a circle on the sky, or around a mark — and `format` (PNG or PDF),
  `marks`, `annotate` and `dark`. The Cube Viewer's figures draw the
  cube's marks too — on a slice, those of the channel shown; in the
  volume, where they sit — and `export_cube_figure` takes `format` and
  `marks`.
- **Research without the file** — **Save to Research** (in an
  observation's detail and on a search result's menu) keeps an
  observation, its details and a place for notes, without downloading
  it; **Download** in Research fetches the file into the same record
  later. **Remove File…** deletes a downloaded file from this computer
  and keeps the observation and its notes. Rows without a file say so.
  For assistants: `save_observation_to_research`,
  `remove_downloaded_file` (always waits for you), and
  `show_research_observation` to show a record by its id, publisher id
  or observation id; `list_downloaded_observations` marks records
  without a file `downloaded: false`, and `download_observation` into a
  record Research has keeps its id.
- **Cutouts** — part of a file, cut on CADC's side, so a few MB come
  down instead of a 1.6 GB tile — or, when the observation's file is
  already downloaded, cut on this computer: instant, offline, and the
  only way for files CADC will not cut. A local cut keeps the pixels as
  they are (same BITPIX and scaling), rewrites the header so the same sky
  lands on the same pixel (CRPIX, LTV/LTM, SIP kept valid), adds a
  HISTORY line and fresh CHECKSUM/DATASUM, can keep chosen images of a
  mosaic, cuts a cube to the channels of a wavelength range (its
  frequency, wavelength, wavenumber or velocity axis read as metres), and
  cuts an fpack-compressed (RICE_1) image by decoding only the tiles the
  region touches, writing the cutout uncompressed. It can cut the
  observation's other files beside it with the same box — a MegaPipe
  tile's weight map — after checking they lie on the same pixels (a file
  on another grid is offered greyed, with why); each is saved beside the
  cutout under the same key. **Cut Out…** in an observation's detail
  (Search, and Research) opens an editor on the file's footprint: a circle
  or box — RA and Dec in degrees or sexagesimal, sizes in arcminutes — and
  for a cube a wavelength range in nanometres, started from what the
  search asked for, checked as you type (off the file, partly off, the
  wrong shape for this file), with the size it will be. **Spatial
  cutout** and **Spectral cutout** in the search form, as on CADC's
  search page, make Download in a result's detail fetch only the part
  of the file within the search's circle, or its wavelengths — the whole
  file when the file cannot be cut that way. A cutout is kept in
  Research beside its observation, marked with what it was cut from and
  where, with a way back to the complete observation; downloading it
  again cuts it again. For assistants: `get_cutout_options` (what each
  file can be cut by, its footprint and band, and a suggested cutout from
  the last search, with its size — or why CADC offers none) and
  `download_cutout` (a circle, box or polygon, optionally a band, checked
  against the file before it is proposed) and `show_cutout_editor` (the
  editor on the person's screen, on a region or the suggestion);
  `get_search_form` and `set_search_form` read and set the two boxes.
  `cutBy` chooses who cuts (`soda` or `local`; left out, this computer
  when it can), `extensions` the images of a mosaic to keep, and
  `companions` the files to cut along (listed by `get_cutout_options`).
- **Images the catalogue does not list** — the images card's **Find in
  Registry…** searches the registry behind the platform (Settings ▸ Image
  Discovery's host and credentials) for a colleague's build or a tag not
  yet picked up, and **Add** keeps one in your images: they join the
  catalogue on the card (its **Added** tab) and on the launch form, typed
  by the session types their registry labels name. For assistants:
  `search_image_registry`, `list_my_images`, `add_registry_image` and
  `remove_registry_image` (which waits for you); `list_session_images`
  includes your images.
- **A sound when an agent starts and stops** — two short cues (the ones
  Verbinal for Windows and Linux play), on the first tool call after a
  quiet spell and when it has gone quiet again, so you notice without
  watching. Settings ▸ AI Agent turns them off.
- **About says what is running** — the app's version and build, the
  macOS build, the Mac, its architecture (and Rosetta), GPU, memory and
  how it was installed, with **Copy Details** for a bug report; its links
  go to Verbinal's own site and issue tracker.
- **`AGENTS.md`** — how an AI assistant connects to Verbinal, written for
  the assistant: the command (`Verbinal.app/Contents/MacOS/Verbinal mcp`),
  the name `verbinal-canfar`, and the entry for Claude Code, Claude
  Desktop, Codex, Cursor, Gemini, Windsurf and VS Code. The setup notes in
  `docs/MCP-Setup.md` no longer describe the helper that was removed.
- **What the app is doing, along the bottom of the window** — an activity
  bar says in one line what is running ("Inspect skaha/astroml:24.07 —
  Waiting for job 7f3a…", or "3 tasks running") and how many things went
  wrong; a click lists them, newest first, each with its stage while it
  runs, how long it took, and a failure's reason — so a probe that failed
  in a sheet you closed can still be read. Image probes, launches,
  session deletes and renewals, Storage uploads, downloads, deletes and
  new folders, observation downloads and cutouts, and remote-compute runs
  are on it; a task that ends without saying how is shown as abandoned,
  never as running for ever. For assistants: `list_activity`.
- **Batch jobs are remembered after CANFAR removes them** — the Batch
  Jobs sheet has a **History** tab: the last fifty finished jobs, yours
  and image discovery's probes, with when they ended and, for a failure,
  why — taken while the job still existed, since the platform soon
  forgets it and its logs. For assistants: `list_job_history`
  (`failedOnly`).
- **Remote Compute** — a home tile (it needs you signed in) for the
  session your assistant's `run_code` uses: its state, size and uptime,
  **Start Session** and **Stop Session**, every run with its code, output
  and errors, **Run Again**, and a box to run Python or bash yourself.
  Until a compute image is set it says what it takes; **Open Folder in
  Storage** shows the folder the session works in. For assistants:
  `get_compute_view`, `show_compute_run`, `set_compute_snippet` (fills the
  box, never runs it), `navigate_to remoteCompute`, and
  `show_storage_folder` to open Storage at a folder of your home.
- **Remote compute remembers its runs** — every piece of code sent to
  the compute session, by your assistant (`run_code`) or by you, is kept
  with who sent it, when, and how it ended (ok, error, timeout, no
  result, not sent), and is watched until its result arrives whether or
  not anyone asks for it. For assistants: `get_compute_state` (not set
  up, stopped, starting, running, stopping or failed, with the size asked
  for and the size granted, and the uptime) and `list_compute_runs`. A
  session left on your account from another install is reported, not
  hidden behind "not set up". The compute image field drops a pasted
  `https://` and spaces.
- **What is inside an image, for your assistant** — `describe_image`
  gives a probed image's OS, Python and packages with versions by
  ecosystem (Python per environment, R, dpkg, rpm, apk), and
  `search_packages` says what packages are actually called across the
  probed images ("spec" → specutils, pyspeckit), shortest first.
- **The archive's schema for your assistant** — `describe_tap_schema`
  reads CADC's own TAP_SCHEMA (tables, what each column means with units
  and UCDs, and the joins it declares; one table, or a search across
  columns), fetched once an hour. `validate_adql_query` checks a query
  against it without running it: `LIMIT` (ADQL writes `SELECT TOP n`),
  unknown tables and columns, and the qualifier CADC rejects as
  ambiguous — reporting only what it is sure of, with the fix when there
  is one.
- **ADQL checked as you type** — the ADQL editor checks the query
  against CADC's own schema while you type, underlines each problem and
  lists it under the query (click one to select it), and keeps Execute
  off until the query can run: `LIMIT` (ADQL writes `SELECT TOP n`), a
  table or column the archive does not have (with the name that exists),
  a qualifier CADC would call ambiguous. Nothing it cannot be sure of is
  flagged. Queries run from the editor are kept in Recent Searches,
  named by the query, and load back into the editor; for assistants
  `list_recent_searches` marks them `fromEditor`, and an empty
  `set_adql_query` clears the editor.
- **Tabs and details for your assistant** — `close_tab` closes a FITS or
  cube tab by its index (or the active one); `close_active_tab`, which
  could close only FITS tabs, is now its alias. `show_search_row_detail`
  opens the detail of a row on the results page shown, and
  `show_observation_detail` that of an observation in the results by its
  publisher ID.
- **Copy an observation, or any result** — right-click a cell of the
  search results to copy its value, the observation's details, the row,
  or the whole page as tab-separated text that pastes into a spreadsheet.
  Research's list and detail have **Copy Details**. The details read the
  same everywhere — ID, collection, publisher ID, target, the position as
  the Search box, Simbad and DS9 read it with the degrees beside it,
  instrument, filter, date, calibration level, proposal, release — and
  the Search box now reads a pasted `00:42:44.3 +41:16:09` position. For
  assistants: `copy_to_clipboard`, text or an observation's details.
- **Cancel a search** — a search that takes long could not be stopped:
  Search stayed greyed with a spinner until CADC answered. **Cancel** now
  sits beside the spinner, on the form and in the ADQL editor (Esc), and
  stops it; the results already shown stay, and a cancelled search is not
  kept as a recent one. For assistants: `cancel_search`, and `run_search`,
  `set_search_form`, `set_adql_query` and `execute_adql_query` say
  `cancelled: true` when the person cancelled the search they started.
- **Session notifications** — a pending session that comes up, or fails
  to start, is announced, as batch jobs already were. Nothing that
  settled before Verbinal looked is announced.

- **Long changes your assistant starts** — an auto-applied write that
  ran longer than the assistant waits for a tool (a 1.6 GB download) read
  as a failure while it carried on. After ~40 s the call now answers
  `applying: true` with a job id, the work continues, and
  `get_job_status` says how it ended — with the download's result or
  the reason it failed. `start_background_apply` starts a pending change
  the same way, but only one auto-apply would have applied without you:
  never a destructive change, and nothing while Auto-apply is off. A
  change being applied shows as applying in Pending and cannot be
  applied a second time meanwhile.
- **Opening large files through your assistant** — `open_fits_file`,
  `open_cube`, `open_local_file`, `choose_viewer` and `open_vospace_file`
  wait for the pixels, and a very large file ran past the time an
  assistant waits for a tool, so it read as a failure and was opened
  again. Past ~40 s they now answer `stillLoading: true` with a note
  while the file carries on loading. Opening a file that is already open
  — in either viewer, however its path is spelled — switches to its tab
  instead of adding a duplicate. `list_open_tabs` gives each cube tab's
  real path.

- **What tools told your assistant about applying changes** — several
  destructive tools said they "run immediately when auto-apply is on",
  but destructive changes never auto-apply (they always wait for you), and
  `describe_app` said the same. Each tool that proposes a change now ends
  its description with the app's own rule, from the same place that
  decides it — and it stays there under a description you write for the
  tool in AI Guide.

- **Go To off the image** — the FITS viewer's Go To said only
  "Coordinates outside image bounds"; it now says which pixel the
  position falls on, and the assistant's `fits_goto_coordinate` says
  where it lies ("320 px left of the image") with the pixel, from the
  same answer the viewer gets.
- **The cube's spectrum probe and cursor read-out** used a pixel's corner
  as its centre, so a click on the right or lower half of a spatial pixel
  probed its neighbour, and the sky read-out was half a pixel out. One map
  from the screen to the cube's voxels now serves the probe, the read-out
  and marks.
- **A figure's "Center"** was the WCS reference point (CRVAL), which is
  often not the middle of the image; it is now the centre of what the
  figure shows. A figure that could not be written said nothing, in
  either viewer; the sheet now says so.
- **`get_fits_wcs` without an HDU** reads the HDU on screen when the file
  is open, otherwise the first HDU with a WCS, and says which
  (`hduChosenBy`).

### Changed
- **Session cards show CPU and RAM, flexible or fixed.** A flexible
  session's card showed only "FLEX": CANFAR gives such a session no sizes
  of its own. It now shows what the session uses ("CPU <0.01 · RAM
  0.18 GB in use"); a fixed one shows what it was given, as the launch
  form counts it, with its unit ("RAM 9 GB" for 9, which CANFAR reports
  as 9.66). GPU shows only for a session that has one.
- **Workflow templates run their analysis with Remote Compute.** Four
  templates (variable-star photometry, ESPaDOnS spectroscopy, JCMT cube
  kinematics, proposal due diligence) sent an assistant to Notebook
  add-on tools this Mac may not have. Their analysis steps now use
  `run_code` on Remote Compute, with the add-on's tools as the
  alternative, and `get_workflow` says which applies on this Mac.
- **A cube's channel profile comes binned, in the range asked for.** An
  assistant's `get_cube_channel_profile` returned every channel — 3,610
  of them as 111 KB — with no unit. It now takes a channel range and a
  bin, as the spectrum does, comes binned to at most 500 values unless
  asked otherwise, and says its unit and where each value lies on the
  spectral axis.
- **You decide what an assistant may do without asking, kind by kind.**
  Settings ▸ AI Agent lists every kind of change an assistant can make,
  each **Allowed** (it applies at once, with its reason in the session
  log) or **Ask me** (it waits in Pending for you). What adds or changes
  is apart from what removes, replaces or stops, so allowing an
  assistant to tidy up what it made does not let it delete your files.
  By default, notes, saved things, files, uploads, sessions, batch jobs
  and removing what an assistant made go ahead; sharing and every other
  removal ask. What every assistant is told always asks. This replaces
  the single Auto-apply switch; your choice there carries over.
- **An assistant's tools wait as long as their requests do.** A read
  tool gave up after 60 s — 30 s for sessions, storage listings and batch
  jobs — while its request to CADC could wait 120 s, so a slow answer read
  as a failure. Every read tool now waits the request's timeout and 10 s
  more, so the request's own timeout, which names the service that did
  not answer, comes first. `get_data_links`, `get_preview_image` and
  `get_service_health` keep their shorter deadlines, each for a reason of
  its own; a test holds the rest.
- **Verbinal waits longer for CADC and CANFAR.** Signing in and every
  ordinary call (sessions, storage, archive details, DataLink, target
  lookup) wait two minutes for a reply, not one; the stored sign-in
  checked at launch and the registry's list of services wait 30 s, not
  15 s and 10 s; starting a session waits three minutes, as a batch job
  already did; a service-health probe waits 15 s, not 5 s. The timeouts
  are named once, in `RequestTimeout`, and every request takes its own
  from there.
- **The service registry is CADC's west registry by default** —
  `https://cadc-west-01.canfar.net/reg/resource-caps`, off the archive's
  own host, so the map of CADC's services is still there when that host
  is down, as it was for a whole QA pass. An override in Settings ▸
  Endpoints still wins; the services are looked up afresh from the new
  registry on the next launch.
- **The home screen's tiles in Windows' order** — your account's screens
  first (Portal, Remote Compute, Storage), then Search, Research, the
  viewers, the notebook, Workflows, and the AI tiles last.
- **Buttons that are only an icon say what they do** to VoiceOver — the
  results pager and unit menu, tab close and new tab, bookmark, batch-job
  details and delete, and the iPhone and iPad refresh, copy and delete
  buttons.
- **The FITS viewer offers what you opened lately** — its empty screen
  has **Open FITS File…** and the files you opened recently, as the cube
  viewer's has (one list of recent files serves both). While a file
  loads, it says what it is doing — reading the header, reading or
  uncompressing so many pixels, drawing — rather than a bare spinner.
  For assistants: `list_recent_fits`.
- **Large images open when the Mac can hold them** — the FITS viewer
  refused any file over 4 GB and any image over 500 million pixels,
  whatever was free, and drew every image at full size (a MegaPipe tile
  is a 1.6 GB bitmap, wider than a Metal texture can be). Now the memory
  actually free decides — an image under 512 MB always opens — and one
  past 64 million pixels is drawn from a block average of it, so stars a
  pixel across survive; the readout, WCS, marks, Go To and an assistant's
  probes still read every pixel. A refusal says how much is needed and
  how much is free.
- **The Portal, laid out as on Verbinal for Linux and Windows** —
  platform load, storage and batch jobs across the top, active sessions
  the full width, then CANFAR images beside recent launches; one column
  in a narrow window. The launch form is no longer a card: **Launch
  Session** on Active Sessions opens it in a sheet (as does "Use this
  image"), and it closes when the session is launched. For assistants,
  `show_launch_form` opens it at a tab, with an image, or closes it.
- **CANFAR images by type and by project** — the images card shows the
  session types as chips, each with how many images it has, and a row of
  the type's projects (skaha, cadc, …) to narrow to one; the count of
  images inspected stays in its header. `list_session_images` takes
  `project` and says each image's project.
- **The cube slice moves like the FITS image** — scroll to pan, ⌘-scroll
  to zoom toward the pointer (as well as pinch), drag to pan, double-click
  to reset. The slice's zoom and pan now survive a trip to volume mode.
- **A click on a search result selects it** — five columns (collection,
  instrument, target, proposal, PI) were filter links, so clicking a
  row's target narrowed the search instead of selecting the observation.
  Narrowing to a value is now on the cell's right-click menu.
- **Polling follows what is happening** — sessions and batch jobs were
  polled every 15 s and 45 s whatever was going on, so a notification
  came up to that late, and a job that started and failed between two
  polls was never announced. Polls now come about 5 s after a change,
  ease off while nothing moves (to 8 s for a pending session, 20 s for a
  running job), and drop to 45 s when nothing is in flight — still
  watching, since work can start from another machine. A job first seen
  already finished is announced when it appeared between two polls.
  Notifications are now translated.

## [1.3.4] - Not released (shipped in 1.4.0)

Post–1.3.3 polish: Workflows local Edit/Delete, Storage recursive folder
delete, Cube Intel volume hardening, Research local FITS import (see
`docs/plans/`).

### Added
- Dev plans under `docs/plans/` for the 1.3.4 backlog.
- MCP `choose_viewer` resolves the NAXIS≥3 "Open as…" sheet;
  `get_current_view.pendingViewerChoice` reports it; `open_local_file`
  accepts optional `viewer` (`fits` / `cube`) to skip the sheet.
- Workflows UI: Edit and Delete for local working copies; clearer
  “New Workflow” toolbar control (store/MCP already supported these).
- Workflows overview: empty-state description + New CTA; Overview
  clears selection back to the empty workarea; New/Edit editor shows
  `.workflow.md` format hints and live advisory warnings (EN/FR).

### Fixed
- Storage: deleting a non-empty folder now walks children first (shared
  with MCP `delete_vospace_node` recursive path, 100-node safety cap)
  so ARC no longer rejects the UI DELETE. Status bar shows delete
  progress; clearer HTTP errors for 403/404/409.
- Cube Viewer: volume Metal failures no longer blank the whole view —
  wireframe can draw without the volume texture, and a banner explains
  pipeline/texture/GPU problems (Intel Mac diagnosis aid).
- Auth: logout and confirmed session expiry leave Portal/Storage for
  Landing (login sheet on expiry). Silent reauth keeps the session live
  so Portal does not flash the chrome-less wall. Post-login pending
  restore only applies while still on Landing.
- Auth: `AppMode.requiresAuthentication` + `navigateOrPromptLogin` are
  the single policy for Portal/Storage gating (Landing tiles / ⌘5 / ⌘6).
- MCP tool surface (QA 2026-08-28): `upload_file_to_vospace` accepts a
  local path, copies it into app temp, and PUTs a real body (small files
  in-memory) so the MCP call does not wait and CADC does not get a
  0-byte node; 401 retry on PUT/GET; package-fallback downloads pull
  CAOM-2 science artifacts and unique filenames; VizieR cone posts
  `REQUEST=doQuery` to TAPVizieR (`tapvizier.cds.unistra.fr`); FITS tools
  try the security-scoped bookmark and sandbox path twins before
  `observationNotFound`, and accept a unique hex id prefix;
  `save_query` returns the new id; bulk download partial-success
  envelope; `export_search_results` can omit `adql`; publisher-id
  forms (`ivo://…/COLL/id`, `COLL?id`) normalize; VOSpace paths strip
  `/home/<user>` once; `list_local_folder` expands `~` and lists the
  first readable Downloads twin; `request_folder_access` does not hang
  MCP clients; `delete_saved_query` stays on the live surface;
  `save_workflow` documents the `- [ ]` requirement; cube export/probe
  errors name `navigate_to(mode: cubeViewer)` and the streamed-cube
  limit; `resolve_target` caveats noisy Simbad types.
- FITS WCS: PC+CDELT headers (JWST i2d) apply rotation instead of
  ignoring PC; a 90° CROTA2/PC is valid (`|det(CD)|` instead of
  diagonal-only). Cube celestial WCS uses the same matrix builder.
- `probe_fits_pixel` uses 0-based FITS array coordinates (astropy
  `origin=0`). It had been applying the canvas Y-flip, so sky at a
  rotated JWST i2d corner was off by ~130″ while `get_fits_wcs`
  north angle was already correct. `get_fits_view.crosshair` reports
  the same array indices (the pixel under the crosshair), so an agent
  can probe it without converting.
- FITS Viewer: the crosshair, hover and linked-crosshair pixel values
  read the pixel actually drawn under the cursor. They had read the
  vertically mirrored row (RA/Dec were already right), so the value
  disagreed with the image except on vertically symmetric data.
- Failed `open_fits_file` / `open_cube` loads discard the new tab and
  hand focus back to the tab that had it; `get_fits_view.isOpen` is
  true only when an image HDU actually loaded — a PDF renamed `.fits`
  no longer stays as an active dead document. `openTabPaths` keeps
  one entry per tab, index-aligned with `activeTabIndex`.
- Search: MJD date cells and the ADQL date literals (public-only,
  data-release) use a fixed Gregorian/POSIX formatter. On a Mac set to
  a non-Gregorian calendar (e.g. Buddhist) they had rendered the year
  as 2569 and queried the wrong release date.
- Image Discovery inspector: POSIX `mktemp` (BusyBox Alpine hosts
  reject GNU `--suffix=.py` — live job `wzvbjl5j`); syft unpacks to
  `/scratch` when present; inspector job size is 2 CPU / 8 GB so
  syft no longer OOM-kills on large targets (Ubuntu 1.4.x). In-target
  probes stay at 1 CPU / 1 GB.
- Pending proposals journal to disk and rehydrate under their original
  ids; a failed apply reports `failed` rather than looking like a
  rejection. `get_proposal_state` accepts `proposalId` as an alias of
  `id`.
- MCP router refuses undeclared arguments when the schema sets
  `additionalProperties: false`, and one argument passed under two
  spellings. The camelCase / snake_case twin of a declared name is
  renamed to the declared spelling before the tool reads it, so it is
  honoured rather than accepted and ignored. `open_fits_file` / `open_cube` /
  `open_local_file` wait for the viewer load and report the real
  outcome. DataLink surfaces `error_message` / unauthorized rows as
  `faults` and prefers JWST `*_i2d.fits` over `asn.json` among `#this`
  products.

### Changed
- Marketing version 1.3.4 (build 17).

## [1.3.3] - 2026-07-23

Storage browser reliability pass: navigation, selection, transfer progress
with cancel, and French strings that were still missing after 1.3.2.

### Fixed
- Storage browser navigation: VOSpace container listings were including
  the folder itself as a child (Windows parser only walks `<vos:nodes>`),
  so every folder appeared to contain itself and each open appended a
  duplicate breadcrumb segment. List selection was also broken — a
  high-priority double-click gesture stole the single-click that drives
  Delete. Failed navigations now keep the previous folder on screen and
  surface the backend error in an always-visible orange status bar
  (previously errors only showed when the list was empty).
- Storage uploads and downloads share one determinate progress path in the
  status bar ("Uploading/Downloading name — 12 MB of 48 MB" + bar +
  cancel) via a single `StorageTransfer` model and
  `URLSession.upload` / `download` task delegates. Downloads stream to a
  temp file instead of buffering the whole body in `Data`. Save panel
  opens before the transfer (canceling the panel skips the download).
  Download progress uses a dedicated `URLSessionDownloadDelegate` session
  (async `download(for:delegate:)` suppresses `didWriteData`, so the bar
  never moved). Listing `#length` / `Content-Length` seed the “X of Y”
  total. Listings now request `detail=max` (Windows parity) so Modified/Size
  populate from `#date`/`#mtime`/`#length`, with robust date parsing for
  ARC's mixed ISO shapes.
- Missed French translations and minor localization polish for Storage
  transfer chrome and related strings.

### Changed
- Marketing version 1.3.3 (build 15).

## [1.3.2] - 2026-07-21

Windows wire/UI parity (skip Notebook): MCP tool names aligned with the
Windows 1.3.3 companion, Workflows module, Cube/FITS MCP+UI gaps, Endpoints
auth hardening, agent activity snackbar / sandbox folder grants, and French
strings for all new chrome. Notebook remains the VerbinalPi addon.

### Added
- **Workflows** — research-protocol tile with markdown-checklist templates
  (local + VOSpace), check-off progress, and seven MCP tools
  (`list_workflows`, `get_workflow`, `save_workflow`, `update_workflow`,
  `set_workflow_step`, `use_workflow`, `delete_workflow`).
- **Windows-canonical MCP names** (Mac names kept as aliases): `run_search`,
  `get/set_search_constraints`, `set_adql_query` / `execute_adql_query`,
  `set_search_results_view`, `load_recent_search` / `run_saved_query`,
  `blink_fits_tabs`, `switch_fits_tab`, `create_vospace_folder`,
  `download_vospace_file`, plus Cube tools `show_cube_spectrum`,
  `get_cube_channel_profile`, `set_cube_transfer`, `switch_cube_tab`,
  `list_recent_cubes`.
- **FITS Image Info** panel and **2D vs 3D viewer choice** for NAXIS≥3 files.
- **Cube multi-tab** host (agent `switch_cube_tab` / `list_open_tabs`).
- **Robot icon parity** — custom `robot` SF Symbol matching the Windows
  Fluent glyph on every agent surface: the tool-call snackbar, per-item
  "created by AI agent" badges, the proposals sheet/toolbar button, Settings
  tab, setup wizard, welcome sheet, and landing tile. Agent-created workflow
  copies now carry the badge too (attribution sidecar keeps `.workflow.md`
  bytes Windows-compatible).
- Carries forward the 1.3.1-era WIP: offline auth, Settings ▸ Endpoints +
  registry resolution, full agent↔UI search/viewer parity, concurrent MCP
  dispatch + hard deadlines, agent activity snackbar, sandbox folder grants,
  ATS `skipped` health status.

### Fixed
- Bearer token allow-list now includes effective (override/registry) endpoint
  hosts so non-default Endpoints can authenticate.
- VOSpace browser uses effective endpoints (no more silent default CANFAR URLs).
- `silentReauth` no longer clears stored credentials on transient login
  network failures.
- Negative FITS `PCOUNT` clamped (no infinite parse loop).
- Registry refresh merges partial capability results into the prior cache.
- Destructive agent writes never auto-apply (Windows `AutoApplyPolicy`).
- `get_service_health` auth probe targets `/whoami`; 404/5xx are not reported
  as healthy; response includes `ok` / `healthyCount`.
- Workflow templates ship under `Resources/Workflows/` (Bundle subdirectory)
  so built-in checklists load; sidecar probe is time-boxed so a wedged App
  Group cannot freeze Settings or the test host.
- Agent-activity snackbar was silently disabled: the unit-test suite (which
  runs hosted inside the app) persisted `showActivitySnackbar = false` into
  the real app preferences on every test run. Test instances no longer write
  to UserDefaults. The snackbar also now pulses at dispatch START (Windows
  `onAgentDispatchStart` parity) so it is visible during slow calls, not
  only after they complete.
- Snackbar headline is now the generic "AI agent is working…" (Windows
  `MainWindow_AgentWorking` parity) instead of the raw MCP client id; the
  specific client remains in the proposals history and audit log. FR added.
- Settings cog now appears in every toolbar (landing, module, Portal) —
  it used to vanish when navigating into a module.
- Workflow UI strings (`Wf_*` keys) shipped French-only — the English UI
  showed raw key IDs like "Wf_MyWorkflowsHeader". English source values
  added to the catalog.
- Localization completeness pass, verified against the compiler's extracted
  string list (SWIFT_EMIT_LOC_STRINGS): every user-facing string in the app
  now has French — not just the 1.3.2 chrome (proposals sheet, attribution
  badge, snackbar, setup wizard, Endpoints) but ~380 older gaps across
  Search/results export menus, FITS + Cube viewer controls and tooltips,
  Image Discovery, Storage browser, headless jobs, and the iOS views.
  Translations reuse the Windows client's fr-FR resources where the same
  string exists (94 strings), keeping cross-platform terminology identical
  (AD/Déc, "sans interface", "points d'accès", "Visionneuse Cube").
  Pure-format strings ("%@ / %@" and friends) are marked do-not-translate.
- Strings that bypassed the catalog at runtime (invisible to the compiler
  audit because they were built as plain Swift strings) now route through
  `String(localized:)`: the Batch Jobs dialog's Running/Pending/Completed/
  Failed filter tabs and empty-state line, the "No events/logs available" +
  "Failed to load:" log fallbacks, the auth status line ("Please log in",
  "Validating session...", offline/expired messages, "Welcome"), Storage
  browser transfer status ("Uploading/Downloading/Saved …"), Image
  Discovery's relative timestamps ("just now", "42s ago"), and the mode
  chrome titles (Storage → Stockage, etc.). Locale-sensitive unit tests
  (byte units, date formats, status prompts) were rewritten to assert
  against the same catalog/formatter output so the suite passes
  regardless of the app's language override.

### Changed
- Marketing version 1.3.2 (build 14). French localization for all new UI
  (Workflows, Image Info, viewer choice, Grant Access, snackbar).

## [1.3.1] - 2026-07-07

Patch release: offline resilience for the launch auth check, fully
configurable CANFAR/CADC service endpoints backed by live IVOA-registry
resolution, and a FITS-viewer parity pass bringing the macOS client in line
with the Windows companion.

### Fixed

- Launching without a network connection no longer hangs on the
  "Checking authentication…" spinner: the auth check now consults the
  network-path monitor and defers instead of firing a doomed request, and
  the `/whoami` validation probe uses a 15 s timeout (down from 60 s) for
  half-dead networks the reachability gate can't catch.
- The app signs in automatically when connectivity returns — no manual
  retry needed (a "Try Again" button is also available on the landing
  screen while offline).
- Launching **online with an expired token** no longer hangs on the same
  spinner: the `/whoami` 401 used to re-enter the network client's
  401-recovery interceptor, whose recovery path is that very validation
  call — an unbounded 401 → validate → 401 loop. The auth flow's own
  `/whoami` and `/login` requests now bypass the interceptor, so an
  expired token falls through to silent re-login (when a password is
  remembered) or a clean "Session expired" prompt.
- Being offline mid-session is no longer misreported as "Session expired":
  the stored token and remembered password are kept, the login sheet stays
  closed, and the session resumes on reconnect.
- **Blink comparison** now frames both images on their shared (overlapping)
  field of view, so comparing a wide-field and a narrow-field image no longer
  renders the second as a tiny square: the overlay's matched zoom is derived
  from angular field width (not pixel scale), the wider frame is zoomed in to
  the overlap, and the pre-blink framing is restored when blink stops.
- **Multi-extension fpack files** (e.g. CFHT MegaCam MEFs) no longer drop
  every HDU after the first tile-compressed table: the FITS parser now sizes
  compressed HDUs with the full FITS 4.4.1 `PCOUNT`/`GCOUNT` heap formula so
  the walk to the next extension lands on the right byte offset.
- **SIP-distorted WCS headers** (`CTYPE = "RA---TAN-SIP"`) are no longer
  degraded to a plain linear transform: the projection parser now reads the
  base projection through the `-SIP` marker, so crosshair/read-out on
  wide-field/TESS data use the proper spherical projection.
- A deterministically-failing agent auto-apply write is now withdrawn from
  the proposal queue instead of lingering there only to fail again.

### Added

- **Full agent ↔ UI parity — 34 new agent (MCP) tools** (125 total) so an agent can
  drive 100% of the app's user-facing interactions (audited in
  `docs/agent-ui-parity.md`, guarded by a registry↔catalog parity test):
  - *Search form & data train*: `get_search_form`, `set_search_form`
    (every constraint field + data-train cascade, optional execute),
    `reset_search_form`, `get_data_train_options`, `refresh_data_train`,
    `select_search_tab`, `quick_search`; the search model is now
    app-owned (hoisted onto `AppState` like the viewers) so tools steer
    the same live form the user sees, and agent-side saved/recent-query
    stores are unified with the UI's instances.
  - *ADQL editor*: `set_adql_editor` (set text / generate-from-form /
    execute without saving).
  - *Results table*: `get_search_results` (rows exactly as the user sees
    them, live sort/filter applied), `set_results_view` (sort, per-column
    filters, pagination, column visibility, display units),
    `open_observation_detail`.
  - *Recent searches*: `rename_recent_search`, `remove_recent_search`,
    `clear_recent_searches`.
  - *FITS viewer*: `select_hdu`, `fits_auto_cut`, blink suite
    (`start_blink` / `set_blink` / `stop_blink`), `set_tab_sync`
    (link crosshair / sync zoom), `search_at_crosshair`,
    `export_fits_figure`.
  - *Sessions*: `get_session_events`, `get_session_logs`, `open_session`
    (Connect button — opens the session in the browser).
  - *Image discovery diagnostics*: `list_probe_failures`,
    `get_probe_logs`, `get_image_manifest`, `clear_probe_failures`.
  - *Storage / local files*: `open_vospace_file` (download + open in the
    right viewer), `list_local_folder`, `open_local_file`.
  - *Settings (read-only)*: `get_endpoints`, `get_compute_config`.
  - Plus: `navigate_to` gains the `aiGuide` mode, `set_cube_view` gains
    `autoWindow` (percentile / full range), and `get_current_view` now
    reports the Search sub-tab and loaded-result counts.
- **FITS viewer "Export Figure…"**: annotated publication-figure export
  (header + colorbar/stretch/WCS legend, light/dark themes, PNG 2×/4× and
  PDF) mirroring the Cube Viewer's exporter — with a headless twin behind
  the `export_fits_figure` agent tool.
- **Settings ▸ Endpoints**: every CANFAR/CADC service base URL the app uses
  (login/AC, Skaha, VOSpace storage, archive TAP/DataLink, external web,
  and the IVOA registry itself) is now editable, with the CANFAR defaults
  shown as placeholders, per-field source badges, validation, reset, and a
  relaunch-to-apply banner.
- Live endpoint resolution from the CADC registry: the app pulls
  `reg/resource-caps` and each service's VOSI capabilities in the
  background (never blocking launch), caches the result locally, and
  re-checks daily. Per-field precedence is user override → resolved value
  → CANFAR default; a failed or offline refresh keeps the previous cache.
- The `get_service_health` agent tool now probes the IVOA registry and
  derives its probe set from the effective endpoints instead of a
  hardcoded list.
- **27 new agent (MCP) tools** closing the gap to the Windows client's tool
  surface: `renew_session`, `get_platform_load`, `get_storage_quota`,
  `export_search_results` (server-side CSV/TSV/VOTable to Downloads),
  `load_saved_search`, `upload_file_to_vospace` (arbitrary local file),
  `export_research_bundle`, full FITS-viewer steering (`get_fits_view`,
  `set_fits_view`, `fits_goto_coordinate`, `probe_fits_pixel`, plus
  list/save/delete bookmarks), Cube-viewer steering (`get_cube_view`,
  `set_cube_view`, `probe_cube_spectrum`), and tab management
  (`list_open_tabs`, `close_active_tab`), plus `set_vospace_acl` (VOSpace
  sharing: public / group read / group write, with the cavern container-tail
  fix), `export_cube_figure` (headless publication-figure PNG to Downloads),
  and the six AI Guide management tools (`list_guide_tools`,
  `set_tool_description`, `clear_tool_description`, `add_guide_tool`,
  `update_guide_tool`, `delete_guide_tool` — guide names are validated
  against the live tool table so a guide can never shadow a built-in).
  Writes flow through the same proposal/auto-apply gate as every other
  agent write.
- **Viewer state now survives navigation**: the FITS tab strip and the
  loaded cube are owned by the app, not the screen — switching to Search
  and back no longer discards open tabs, stretch, crosshair, or the
  rendered cube (matches the Windows client's singleton viewers). Agent
  tools steer the same live models, and bookmarks saved by an agent
  appear in the panel immediately.
- **Settings ▸ Endpoints ▸ Test Connections**: a one-tap reachability
  self-test that probes each configured CANFAR/CADC endpoint in parallel
  (bounded per-probe timeout) and reports per-service status and latency,
  reusing the same probe engine as `get_service_health`.
- **FITS viewer** now warns when a cross-tab crosshair/zoom sync is active
  and any linked tab has missing, invalid, or approximate WCS — the sync may
  not land on the exact sky position.
- **Research**: the observation Open button now names the **Cube Viewer**
  when the downloaded file is a spectral cube (matching the viewer the app
  will actually open it in).
- **Landing tiles** adapt their column count to the window width (3–5
  columns) and use fixed icon/title bands so tiles stay aligned and long
  localized titles (e.g. French "Visionneuse FITS") wrap cleanly.
- **Landing page UX pass**: the app no longer blocks launch behind a
  full-screen "Checking authentication…" interstitial — the launchpad
  renders immediately (auth-gated tiles stay locked, the toolbar shows the
  validation spinner); the page scrolls instead of clipping tiles in short
  windows; the duplicated status line under the grid is gone (the toolbar
  owns it); the offline state is a single actionable banner with the
  reason and a Try Again button; tiles give pressed-state feedback
  (Reduce-Motion aware); and VoiceOver now hears each tile's subtitle and
  locked state.
- **App-wide HIG polish pass** (~50 files, driven by a full per-surface UI
  audit): one shared inline-error style everywhere (bounded two-line message
  + copy button — a long backend error can no longer blow out a dashboard
  panel); the three Launch tabs present one consistent primary action; every
  progress spinner uses native control sizes instead of scale hacks; sheet
  keyboard contract fixed app-wide (Escape always dismisses, Return triggers
  the default action, New Folder/Login fields get initial focus); dismiss-only
  Close buttons are no longer styled as primary actions; session cards drop
  their action labels instead of clipping in narrow windows; the Go menu
  gained the missing Cube Viewer entry (⌘4) and Help regained ⌘?; dates
  honor the user's locale instead of hardcoded formats; dozens of
  catalog-bypassing strings (ternaries, String-typed params, concatenations)
  now localize; Title-Case/ellipsis/iconography/type-ramp/padding-scale
  consistency across Portal, Search, Research, Storage, both viewers,
  Settings, and every sheet; VoiceOver coverage for all icon-only controls.
- **Agent-driven Cube Viewer presentation**: `set_cube_view` now covers
  every control in the panel (background theme, spectral scale, render
  quality, slice-plane marker, playback FPS, and the full opacity
  transfer-function curve) and takes `reveal: true` to bring the user's
  window to the viewer; a new `set_cube_camera` tool rotates/zooms the 3D
  volume with a short eased animation (smoothstep, ~0.6 s; Reduce-Motion
  and `animated: false` jump instantly; a user drag always cancels the
  agent's move) so people can watch the agent walk them through a cube;
  `get_cube_view` reports the full state including the camera pose. A
  tool-set colormap/stretch/window now repaints the slice immediately
  (the tool path previously skipped the re-render the UI bindings do).
- **Viewer-panel unification pass**: the FITS and Cube control panels now
  share one design language — colormaps are chosen from the same gradient
  swatch grid in both (the FITS text menu made users memorize names),
  stretch is a segmented control in both, and the Cube panel is
  user-resizable (240–340pt) like the FITS sidebar instead of a fixed
  width. The View menu gained FITS zoom commands (⌘+/⌘−, ⌥⌘1 Actual
  Size, ⌥⌘0 Zoom to Fit). The observation-detail sheet keeps Download as
  its single prominent action (Done is now quiet, and ⎋ dismisses).
- **Layout & chrome consistency pass**: the offline banner floats over the
  bottom edge (appearing no longer reflows the centered launchpad, and it
  can't scroll out of sight); tile titles/subtitles get a horizontal inset
  so wrapped text no longer touches the tile border; the file-browser
  toggle (and ⌘B) is now available in every mode's toolbar — previously a
  panel opened in Search couldn't be closed from Portal; the account
  control is one shared component across toolbars (same icon, menu, and
  sign-in style — Portal used a different glyph); and toolbar status
  captions truncate to one line instead of wrapping and changing the
  toolbar height.

## [1.3.0] - 2026-06-15

### Added

- **Cube Viewer**: native macOS port of the v-cube 3D FITS cube viewer as
  its own home tile — Metal-rendered volume visualization of spectral
  cubes, with the volume stored as portable UInt16 half-bits so x86_64
  builds work. macOS-only (the iOS target excludes it). Localizable
  strings extracted into the catalog.

## [1.2.5] - 2026-06-07

First public App Store release. This is a large feature release on top of the
`1.2.0` baseline: a cross-platform refactor, an iOS port, a complete AI/MCP
integration surface, and a broad reliability and localization pass.

### Added

#### AI assistant & MCP integration
- In-app MCP server that runs inside the app binary (App-Store-safe — no bundled
  helper executable), exposing the app to Claude and other MCP clients.
- Read tools across Search, Research, VOSpace storage, Sessions, FITS, headless
  jobs, and image discovery.
- Write tools with a proposal strip UI, an applier registry, and per-write agent
  attribution badges plus a persistent activity feed and History tab.
- Autonomous trusted-client mode: agent writes auto-apply by default, with a
  single autonomy toggle (no per-tool granularity).
- Agent-driven UI navigation with an auto-follow toggle.
- `get_preview_image` tool: server-side CAOM-2 preview resolution and
  authenticated fetch, returned as an inline image (kept under the 1 MB MCP
  response limit).
- AI Remote Compute: `run_code` / `run_code_output` tools that execute code on a
  warm contributed CANFAR compute session, gated behind a validation step.
- Compute lifecycle tools and an in-app **AI Guide** (off by default).
- Settings: discover and configure Claude Desktop and Claude Code as MCP clients,
  plus MCP integration diagnostics and config repair.

#### Search
- Rich CAOM2 observation detail viewer (replaces the old result detail sheet).
- CADC Advanced Search (CCDA) parity: coordinate precision, time defaults,
  operator filters, HMS/DMS for RA/Dec, and spectral cross-conversion across
  14 units with full unit-switching.
- Quick-search archive links.
- Spotlight indexing of downloaded observations.

#### FITS viewer
- Full zenithal WCS projections (TAN, SIN, STG, ZEA).
- `FITSRenderEngine` and CAOM2/FITS parsers hoisted into the shared
  `VerbinalKit` package.

#### Image discovery
- Probe-job-driven discovery of session container images with a locally cached
  manifest, rolling-tag freshness, Rediscover, and cache controls.
- Dashboard "Canfar Images" widget with type tabs and Inspect handoff to the
  launch form.

#### Headless jobs
- Headless launch path matching the `opencadc/canfar` Python client, surfaced as
  a launch-form tab and as MCP tools.

#### Storage
- GRDB-backed (pinned 7.11.0) in-app database: `AppDatabase` pool + migrator,
  v1 schema, and FTS5 full-text search over observation notes.
- Research filtering now matches note text and tags via FTS.
- Versioned envelope for on-disk persistence; corrupt stores are quarantined and
  write success is reported.

#### Platform & packaging
- iOS port (iPhone/iPad) with cross-platform groundwork.
- `VerbinalKit` Swift package: shared services, parsers, networking, Keychain,
  and an addon protocol.
- Localization: English + French String Catalog across the app.
- Terms of Use acceptance gate with no-warranties / liability disclaimers
  (BC governing law, free-app liability cap), fully bilingual.

### Changed
- Reworked landing tiles with Sign In / profile button and auth-gated locked
  tiles; app-wide cinematic motion.
- Networking resiliency: `NetworkPathMonitor` integration, 401 handler, retry
  policy with backoff, and extraction of `AuthLifecycleController` from app state.
- Credentials: optional password persistence under "Remember me" with silent
  re-login on token expiry (Keychain, device-only).

### Fixed
- Research notes no longer cross-contaminate across observations.
- Numerous correctness, accessibility, and UX fixes from a 64-ticket
  code-quality and reliability sweep (force-unwrap hardening, explicit failure
  surfacing, isolation/concurrency correctness, dead-code removal, added tests).
- App Store sandbox fixes: App Groups population (MAS 2.4.5) and a POSIX
  `AF_UNIX` MCP transport that works inside the sandbox.
- Build portability: the MetricKit metric-payload handler is gated to iOS
  (`MXMetricPayload` is unavailable on macOS in older SDKs), so the project
  builds on every Xcode toolchain, not just the latest. macOS keeps the
  MetricKit diagnostic (crash/hang) reporting.

### Security
- No secrets, keys, or credentials in source; credentials are stored only in the
  Keychain (device-only) and never logged.
- Bearer tokens are restricted to an allowlist of trusted CANFAR hosts and are
  not forwarded on redirects to partner archives (SSRF / downgrade defense).
- DataLink results that are not HTTPS are rejected.
- Shipping app is sandboxed with least-privilege entitlements (network client +
  user-selected / downloads file access only; no JIT, no disabled library
  validation in the shipping target).
- Dependency pinned to an exact version (GRDB 7.11.0).

## [1.2.0] - 2025

- Baseline release prior to the cross-platform refactor and AI integration.

[1.2.5]: https://github.com/szautkin/canfar-macos/releases/tag/v1.2.5
[1.2.0]: https://github.com/szautkin/canfar-macos/releases/tag/v1.2.0-baseline
