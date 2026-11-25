# QA 83 — the person's cases

**For:** the person, at their own pace, with the QA assistant where a case says so. **Build:** as the
[README](./README.md) says. **Reports:** `reports/<letter>-<date>-<HHMM>.txt` of that part, a line a case,
or tell the dev team in your own words.

Every case here waited in QA 80, 81 and 82 for you, or needs your hands, your word, your yes or a second Mac.
They are QA 80's own rows, unchanged but for names: what you make is `qa83-…`. Nothing here is urgent but G5, G6,
G-B1 and G-B6, the Mac app's first.


## Status, 2026-11-24

- **Session H** (`../82-qa/reports/H-2026-11-24-2013.txt`, `d9d0f4bb`), the agent guiding the person: Z6b PASS; G5
  PARTIAL (locks and unlocks; the expiry could not be brought about); G6 FAIL — English on a French Mac,
  82-H-1, fixed `18b23faa`; G-B6 PASS ("0,5" read as one half). Found on the way: 82-H-2, slowRead at
  1.2 s (`4aab686b`); 82-H-3, the cutout editor past the screen on a 36-CCD file (`1b0c3f41`); "Restart
  required" after a restart (`e24869ea`); "3 actifs" against "2 assistants" (`4cc42ade`). Stopped at G-B1.
- **QA 83 starts at G-B1.** Z6b, G-B6 done; G6 is checked again as Q-G6 in [H](./H-checks-and-persons.md); G5's
  expiry half waits for an expiry.

## Your decisions, not cases

- **16293-2422's eighth source**, `~/Downloads/Betelgeuse_-150-150kms-20261113-073016.ecsv`: Q-R8 in
  [H](./H-checks-and-persons.md) adds it with your yes.
- **P6 / 79-P-3, Template redshift.** On 3C 273 it gave z 0.019 ± 0.0009 (template Mrk 817), not 0.158.
  Likely causes, not yet measured: the only template that reaches 1015–1233 Å at rest, Mrk 817, is HST's own
  spectrum and holds the Milky Way's absorption lines and geocoronal Lyα, which match the same lines in any
  HST far-UV spectrum near z 0.02–0.03; and at z 0.158 the spectrum shares about half its bins with that
  template, at the recipe's `FEWEST_SHARED` of 0.5. Masking the Milky Way's lines, or a far-UV quasar
  template, changes the recipe: until you decide, P6's Template redshift case is not run.
- **V-B3, SPIRou `s` products** (`2572988s.fits`, APERO s1d: UniformWavelength / FluxAB tables): no reader.
  A new reader is your call.
- **`docs/plans/73-qa-handout-72.md`**, a plan of 2026-11-18 never committed: keep it, or delete it.

## S — Search

| # | Steps | PASS if |
|---|---|---|
| S-B3 | Type `10.68 41.27 180deg` in Search's target and search. | Nothing sent, not even to the name resolver; the reason shows where a search's error does. |
| S-B10 | Type `'M31'` in the ADQL editor. | The quotes stay straight; the query runs. |
| S-B11 | Every catalogue mirror off in Settings ▸ Endpoints; then `vizier_cone_search`. | It says no mirror is on, naming the setting. Mirrors put back. |

## F — FITS Viewer

| # | Steps | PASS if |
|---|---|---|
| F-B4 | The MegaPrime file: open; `select_hdu` each. | Opens within a minute, with progress; memory steady (the person watches). |
| F-B8 | Drag the stretch and cut sliders fast for ten seconds. | The image follows; the window never freezes. |
| F-B12 | Delete an open file in the Finder, then change the stretch and export a figure. | Works from what was read, or says the file is gone. |
| F-B13 | In the file browser (⌘B, or the toolbar's sidebar button), click the small round button at the panel's top right, beside "Downloads": **Show only supported files**, blue while on. Turn it off, then on: `qa78-1941103i.fits.gz` stays listed both ways. Then in Terminal `gzip -k ~/Downloads/1525350i.fits`; FITS Viewer ▸ Open FITS File…, choose `1525350i.fits.gz`; then drag it from Finder onto Verbinal's Dock icon. | The panel lets you choose it, and its message lists `.fits.gz`. Both open it as `1525350i.fits` opens. Delete `1525350i.fits.gz` and `qa78-1941103i.fits.gz` after (QA 78 left the second for this). |

## C — Cube Viewer

| # | Steps | PASS if |
|---|---|---|
| C-B4 | The largest cube CADC offers that downloads in a few minutes: open, play, rotate the volume. | Opens with progress; memory steady; no freeze. |

## V — Spec Viewer

| # | Steps | PASS if |
|---|---|---|
| V7 | The Export sheet, zoomed in, with a band, close labelled marks and a line list on. | The sheet starts on View on screen; its preview is the zoom, flux too, the band in the legend, every label written. |
| V9 | With 16293-2422 open in Remote Analysis: Spec Viewer's Add to Project, then Remove from Project in Remote Analysis. | In the project, then out; the file stays. |

## T — Storage

| # | Steps | PASS if |
|---|---|---|
| T4 | **(person names a group)** `set_vospace_acl` on `verbinal-qa-74`, group read with the person's group URI, then back. | Changes and returns; waits as the sharing kind says. |
| T7 | Pause in Settings ▸ Storage; then `sync_storage`; `list_activity`; `resume_activity` its `id`. | Paused: the call says so and syncs nothing; resumed, it goes on. |
| T8 | Settings ▸ Storage: turn one kind on (Saved queries), sync, read its folder; turn it off. | Its folder fills; off, the files stay. |
| T-B8 | A folder with thousands of items (`.verbinal/manifests` if there): list and scroll. | Lists within seconds; scrolling smooth. |
| T-B10 | Change one saved query on each Mac before either syncs: the text on one, the same text differently on the other. | One field: both kept. The same field: storage's stays, this Mac's waits in Conflicts; `resolve_sync_conflict` proposes; the choice is the person's. |
| T-B11 | Pause the sync, quit Verbinal, open it. | Still paused, said, until Resume. |

## W — Workflows and the AI Guide

| # | Steps | PASS if |
|---|---|---|
| W3 | **(person's word only)** `add_guide_tool` `qa83-note`; `set_tool_description` one tool; then `delete_guide_tool` and `clear_tool_description`. | Each waits in Pending, always. |

## K — Portal

| # | Steps | PASS if |
|---|---|---|
| K-B7 | Batch Jobs with many jobs: filter by typing, Show 500 More. | The sheet stays responsive (a past bug froze it with 10,000 jobs). |

## X — Remote Compute

| # | Steps | PASS if |
|---|---|---|
| X-B6 | Type `print('a')` in the Run box, quotes typed. | The quotes stay straight; it runs. |

## P — Remote Analysis

| # | Steps | PASS if |
|---|---|---|
| P-B10 | Sign out while a run is going; sign in again. | The tile locks; the run finishes or stops, said; nothing lost. |

## A — The assistant's surface

| # | Steps | PASS if |
|---|---|---|
| A10 | Connected Assistants ▸ Close your bridge, then reconnect. The person quits Verbinal; call `get_current_view`; they open it. They set the idle end to 15 minutes; wait 16; call anything. | Waiting calls are answered with why and the bridge exits; "Verbinal is not running", then the tools come back by themselves; `sessionRequired`, saying why. The idle setting put back. |
| A-B6 | A second client connects and starts its own session. Each proposes something; each tries to withdraw the other's; the person closes one. | Two sessions in Connected Assistants; neither withdraws the other's proposal; closing one leaves the other working. |
| A-B7 | With removals at Ask me, propose deleting a folder you made in `verbinal-qa-74/`; the person deletes it in Storage first, then applies your proposal. | A clear failure saying it is gone, in Pending and the log; nothing else touched. |
| A-B8 | With notes and saved things at Ask me: thirty `save_query` `qa83-b8-<n>` quickly. | The budget's refusal says the limit and what to do. Withdraw what waits; the setting put back. |

## R — Research

| # | Steps | PASS if |
|---|---|---|
| R8 | Ask the person first, and where: `export_research_bundle` exports all of Research. | Records, notes and files. Without a yes, SKIPPED. |
| R-B2 | Paste 50,000 characters into a record's Notes field; set its tags to `" , ,, x "` with `update_observation_note` and read the Tags field. | Kept whole; the screen does not slow; the Tags field reads `x`. |
| R-B6 | Quit Verbinal during a Move; open it again. | Each file is where it was or where it went, never in neither. |
| R-B9 | Research's menu ▸ Move into the Database…, then Move Back to a File…. | Every record and note comes through each way; the backup is beside the file. |

## Z — Sweeps

| # | Steps | PASS if |
|---|---|---|
| Z6b | **QA 81's Z6, your half.** Search `~/Downloads/Verbinal session log 2026-11-24 1821.txt` for your CADC password; look at Settings ▸ AI Agent ▸ Recent Activity. | The password is nowhere in the file; Recent Activity shows no arguments. Delete the file after. |
| Z4 | **(person) Persistence.** Note what is open and set; quit; open. | Recent files, Settings, notes, marks, bookmarks, workflows and paused work are back, and the session goes on, as the manual says. For open tabs, the project open and what waits in Pending, record what returns: the manual is the oracle. |
| Z5 | **(person) Speed.** Time each screen's first opening after launch, a search of thousands of rows, ten FITS tabs; Activity Monitor's memory before and after. | Each under a few seconds, or with a progress line; memory falls back when tabs close. |

## G — The Mac app

Manual: [01-getting-started](../../manual/en/01-getting-started.md), [14-settings](../../manual/en/14-settings.md),
[the menus](../../manual/en/a-shortcuts-and-menus.md). Not started in QA 79 or 80. **First:** G5, G6, G-B1, G-B6.

| # | Steps | PASS if |
|---|---|---|
| G5 | Sign out: every tile that needs an account locks. Sign in with Remember me off; let the session expire, or sign out on the CADC website. | Locks and unlocks; at expiry, "Your CADC session ended. Sign in to continue.", then back where you were. |
| G6 | Language ▸ Français, Restart Now; every screen and every Settings section. | All in French; nothing clipped; numbers with French decimals. |
| G-B1 | Wi-Fi off; visit every screen; run a search; open Storage; Wi-Fi on. | Each says it is offline; nothing hangs; work resumes by itself. |
| G-B6 | In French, type `0,5` in every number field you meet (a radius, a cutout size, cores). | Taken as one half, or refused saying the form. |
| G1 | Every Settings section, every control, against the manual's table. | Each is there and does what its row says. |
| G2 | Every menu item and shortcut in the appendix: ⌘0–⌘9, ⌘,, ⇧⌘E, ⌘B, ⌘?, View's zooms in the FITS Viewer, Help. | Each goes where it says; the signed-out ones ask to sign in. |
| G3 | Home at full width, then narrowed. | Four tiles a line, then three, then two; Addons last; leaving a narrow Home widens the window. |
| G4 | Every screen at its smallest window (Home 460 pt wide, the others 900) and full screen. | Nothing clipped or overlapping; sheets fit. |
| G7 | Dark and Light; Increase contrast; Reduce motion. | Every screen readable; with Reduce motion nothing spins on Portal's cards. |
| G8 | VoiceOver on Home, Search and Portal; Tab through the launch form. | Every control read by its name; Tab reaches each. |
| G9 | File ▸ Export All…. | The bundle. |
| G-B2 | Sleep the Mac during a download, then wake. | It goes on, or says why, with Retry. |
| G-B3 | Sign out during a download, a sync, a Move and a run. | Each stops or finishes, said; nothing half-written. |
| G-B4 | Close the main window with Settings open; reopen from the Dock. | Settings closes with it; the window comes back. |
| G-B5 | Quit while a sync runs; open. | The sync goes on from where it was. |
| G-B7 | Two displays: move the window between them; a sheet on the second. | Hints and sheets follow the window. |

Watch: English on a French Mac; a control VoiceOver reads by no name. Old bugs: an expired session once did
not ask to sign in (G5); Home could not narrow below 900 points (G3).
