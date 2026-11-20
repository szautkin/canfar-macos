# Handout 75 — QA run 2: check the fixes, then run every track of plan 74

> **Replaced for the runs to come by [QA 76](./76-qa/README.md), one plan per feature (2026-11-20).**
> Kept for its history and its first runs' reports.

**Date:** 2026-11-19
**Build:** branch `1_4_3` at `30c6a54b` or later, built and launched by the person.
**Status:** where each part stands, and where the next session starts, is the table in §2a: read it first.
Part 1's agent rows are done: all pass (FIX-12d on `f408a471`; FIX-16b live, FIX-16a by its test, see §2a);
the person's rows are left. Track A is down
to three cases. 74-A-3, the freeze after Settings ▸ MCP Clients, did not come back on `eadc802f` (one try);
it stays on watch (§2a). Record `describe_app`'s `buildCommit` and `serverVersion`; a `+` means uncommitted
changes, say so. The session log's header keeps the build the session opened on, so read the build from
`describe_app`.
**Audience:** the person's QA assistants, connected to Verbinal over MCP ([AGENTS.md](../../AGENTS.md)), one
session at a time; the person at the Mac for the cases marked **(person)**.
**Plan:** [plan 74](./74-qa-full-app.md) has every case, its steps and its PASS line, the ground rules (§3),
how to tell a bug (§4), the inputs to throw (§5), the old bugs to recheck (§6) and the report (§7). This
handout does not repeat them; it says what this run is for, in what order, and what each part must prove.

---

## 0. What this run is for

The first run (18–19 Nov, reports `qa-74-<track>-2026-11-18.txt`) ran little: A, S, R and X in part, two of
P's refusals, and nothing of F, C, V, T, K, W, G and Z. What it found is fixed:

| Commit | What changed |
|---|---|
| `628fb263` | A missing argument is named in words, every tool; empty viewers say what opens one; a cone CADC refuses is never sent; one statement per query; a carried-on call is timed from its start; a view change keeps its `why`; an empty name is not resolved; the row cap is stated; the activity banner's button is named for what it does. |
| `e30d6508` | A note is a Research record's, each record once per call; tags are kept as the Tags field keeps them. |
| `0e08aee6` | The log's line for a call says its `why` (a view change's was kept on nothing the log showed). |
| `2524e60d` | From the first fixes run (`qa-75-fixes-2026-11-19.txt`): a whole number past its range refused; note refusals whole; text marks apart in a figure; the banner's text listed; the cut steppers named; `open_cube` and `open_fits_file` take `file`; a single spectrum says it is not a cube. |
| `d57ce7fa` | Spec Viewer's figure is what the plot shows: its zoom, the band selected, every label. |
| `bf6b7959` | `add_to_project` with `product` or `file` alone says what goes with it; the mark tools take a `vos:`/`caom:` identity. |
| `eadc802f` | A figure's moved words are placed from the right, so no leader runs through a word (FIX-12d). |
| `30c6a54b` | A sync's timing names its slowest request; the bar says who asked for the sync (FIX-16, 74-A-4). |

So this run has two jobs, in this order:

1. **Prove the fixes on a real build** (Part 1). Each check has the exact words the app now says. A
   difference in the words is a finding; a difference in what happens is a failed fix.
2. **Run every track of plan 74 to its end** (Part 2), the cases the first run left first. The aim is the
   same as plan 74's: find as many bugs as possible. A track that finds a bug goes on; it is not done until
   every case has a verdict.

## 1. How the person runs it

| Session | What | Time | The person's part | Allocation |
|---|---|---|---|---|
| 1 | Part 1, what is left (§2a) | ½ h | FIX-4f typed, FIX-10, FIX-11 (a setting), FIX-12c (the Export sheet) | none |
| 2 | Track A, what is left (§2a) | ½ h | A8's Sync Now, A10, A-B6, A-B8 (a setting) | none |
| 3 | Track S, what is left | 1½ h | S-B10, S-B11 | none |
| 4 | Track R, what is left | 1½ h | R-B6, R-B7 (a setting), R-B9 | none |
| 5 | Track F | 2 h | F-B4 (a large download), F-B8, F-B12 | none |
| 6 | Track C | 1 h | C-B4 | none |
| 7 | Track V | 2 h | V7's sheet, V9 | none |
| 8 | Track P | 3 h | P-B10 | up to 6 runs |
| 9 | Track T | 2 h | T8, T-B8, T-B10, T-B11 | none |
| 10 | Track K | 2 h | K5's yes, K8's yes, K-B7 | one small notebook |
| 11 | Tracks X and W | 2 h | X4's yes, X-B2's yes, X-B6, W3 | a few short runs |
| 12 | Track Z | 2 h | Z4, Z5 | none |
| — | Track G | as it suits | nearly all of it | none |

- **One session, one assistant, one Verbinal.** Two at once take each other's screen (plan 74 §1).
- **Session 1 first, then A.** The others can go in any order; Z last, since it sweeps what the others met.
- **Before the run (the person):**
  1. Build and launch from the commit named under **Build** or later; sign in to CADC.
  2. Settings ▸ AI Agent: Allow external AI agents on; the kinds as they are (the first run had notes and
     saved things, files on this Mac, adding to storage, sessions, batch and removing what an assistant
     made allowed; the rest Ask me).
  3. Settings ▸ AI Compute has the compute image (P, X); storage project **16293-2422** is there (P).
  4. Research holds an image, a 1D spectrum and a cube with their files. The JCMT 16293 records are not
     cubes: each file is one pointing, 1 × 1 × N, a spectrum (FIX-14). A cube for C and R-B10 is a JCMT
     HARP raster map or an ALMA cube from CADC — its `get_fits_header` has NAXIS1 and NAXIS2 above 1.
  5. **Settings ▸ Storage ▸ Results.** While it is on, every download is copied to
     `Verbinal-Results/research/` within a second, and every copy an assistant makes waits in Pending to be
     removed. Leave it on for the run, but turn it **off** for FIX-11 and R-B7, and put it back after.
  6. Pending: approve or deny what the first run left (the R report lists eight). Deny `CD29268C` if the
     cutout `095EE4C7` is yours.

## 2. Rules this run adds to plan 74 §3

1. **Finish the track.** Every case ends PASS, FAIL, PARTIAL, BLOCKED or SKIPPED, with a reason. SKIPPED
   is for a case marked **(person)** when the person is away, an allocation the person did not give, or a
   precondition the plan names; "not started" is not a verdict. If you must stop, say at which case.
2. **Save as you go, each session in a file of its own.** A session writes a new file,
   `qa-74-<track>-<YYYY-MM-DD>-<HHMM>.txt` (Part 1: `qa-75-fixes-<YYYY-MM-DD>-<HHMM>.txt`), named for when it
   began. Its first lines are the build, the session and the §2a row. Then append each case's verdict line
   **as soon as the case ends, before the next case's first call**, and each finding as soon as it is sure.
   Never keep verdicts for the end. Never edit the track's own report: read it for what is done, and the dev
   team folds your file into it. (Run 2's client stopped three times with "the connection was interrupted
   repeatedly", each time just after writing to a report of 20–27 KB; Verbinal had answered every call.)
3. **Clean up only what the log says is yours.** A thing the log attributes to the person stays, even when
   you think your call caused it: list it under Clean-up and say why you think so. Never propose its
   removal.
4. **One `logToken` per claim.** Every FAIL and every PARTIAL cites the call's `logToken`, and what
   `explain_log_entry` says of it when it was slow or failed.
5. **Names:** keep plan 74's: storage folder `verbinal-qa-74/`, names starting `qa74-`, reports
   `qa-74-<track>-<YYYY-MM-DD>.txt`, and each session's own file as rule 2 says.
6. **Start where the last session stopped; do not do again what is done.**
   - Read §2a, and the track's report and its session files for anything newer. Each case with a verdict
     is done. Begin at the first without one.
   - Call `describe_app` once, for `buildCommit`. Do not read its whole brief again, nor the standing rules,
     when your report already lists them for this build. The person's session instructions hold as given.
   - Do not run a PASS again, nor set up again what the report says is set up (downloads, marks, folders),
     unless the build changed **and** this handout's Status or plan 74 §6 names that case.
   - A case you stopped part-way: run only the part the report says is not done.
7. **Keep each session short, and start each in a new chat.** One row of §2a, or at most about 40 calls or
   45 minutes, then write `Stopped at <case>: <why>` and end. A chat carried on from an earlier session
   sends everything it holds with every request, and its connection drops: run 2's track A chat, open since
   18:40, stopped twice with "the connection was interrupted repeatedly". After that message, do not press
   Retry: open a new chat with the prompt under §2a.
   - Never write an argument longer than about 2,000 characters. A case that needs more is the person's
     (they paste it); a `why` is kept to 200 characters, so 300 tests its limit.
   - Take `capture_view` only where a PASS line needs the picture, with `maxPixels` 768, one at a time;
     `list_ui_targets` says the rest in text. Each picture goes out again with every later request.
   - Read `get_session_log` with a filter and a `limit`.
   - Put the words that matter in the report; do not paste whole answers into the chat.
8. **A call that timed out is not sent again at once.**
   - `start_session` waits for the person to click **Allow** in Verbinal. Call it once, tell the person,
     and wait; a second call asks them again.
   - Any other call that timed out may still be running in Verbinal. Read `list_activity` and
     `get_session_log` first, and send again only what they show did not happen.
9. **One connection.** If your client restarted, the person closes the old connection in Settings ▸ AI
   Agent ▸ Connected Assistants before you start. Run 2's track A ran with two Cursor sessions open.

## 2a. Where each part stands — the next session starts here

Updated by the dev team after each report. A row's **Starts at** is its first case without a verdict.
The person starts each session in a new chat with:

> Read docs/plans/75-qa-run-2.md §2 and §2a, then run the `<part>` row of §2a. Write each case to a new
> file of this session's own (§2 rule 2) as soon as it ends; do not edit the track's report. Take a
> picture only where a PASS line needs one, at maxPixels 768. Stop and write "Stopped at …" after about
> 45 minutes.

| Part | Report (read it; write your own file) | Starts at | Then | The person's |
|---|---|---|---|---|
| Part 1 | `qa-75-fixes-2026-11-19.txt` | — the agent's rows are done | — | FIX-4f typed, FIX-10's Tags field, FIX-11, FIX-12c |
| A | `qa-74-A-2026-11-18.txt` | A-B10 | A-B11; A8's pause (below); clean-up: delete `qa74-a9` (`2F0333BD`) | A10, A-B6, A-B8 |
| S | `qa-74-S-2026-11-18.txt` | S-B2 | Track S below | S-B10, S-B11 |
| R | `qa-74-R-2026-11-18.txt` | R-B4: the cutout across RA 0 | Track R below | R-B6, R-B7, R-B9 |
| X | `qa-74-X-2026-11-18.txt` | X-B1 | X's list under Tracks X and W | X4's yes, X-B2's yes, X-B6 |
| F, C, V, P, T, K, W, Z | new, `qa-74-<track>-<date>.txt` | the track's **First** below | the track's **Then** | as listed |
| G | the person's | — | — | all |

- **A8's pause, once.** `sync_storage` waits for the sync to end, so the client cannot pause it in the
  same turn: the person presses **Sync Now** in Settings ▸ Storage, and within 20 s you call `list_activity`,
  `pause_activity` with its `id`, then `resume_activity`. If the sync ends first, write what you saw and go
  on: A8 is PASS on the rest, and pause and resume were checked live in plan 40.
- **FIX-16a is not run again.** On `3b4c6b94` the sync was still waiting on a request at 45 s, when every
  call answers that it carries on, so the verdict rightly named that request. The case it fixes, a call
  whose requests all answered, is `CallTimingTests` in VerbinalKit.
- **74-A-3, on watch.** If Verbinal stops answering, stop: write the time and the last call answered, and
  tell the person. They leave Xcode paused for the dev team. Do not call again to see if it is back.

---

## Part 1 — The fixes

Each row: the call, then what PASS is, word for word where the app's words are the fix. "Nothing sent"
means `get_session_log` shows no CADC or CANFAR request for that call, and it answered in well under a
second.

### FIX-1 · A missing argument, in words (74-A-1)

| # | Call | PASS if |
|---|---|---|
| 1a | `{}` to each of: `navigate_to`, `get_fits_header`, `run_code`, `resolve_target`, `delete_vospace_node`, `explain_log_entry`, `download_observation`, `close_active_tab`. | Each refused at once, nothing proposed, nothing sent, the words `<tool>: `<argument>` (<what it takes>) is required` — e.g. `close_active_tab: `kind` (one of fits, cube) is required`. |
| 1b | `save_query` `{}`; `launch_session` `{}`. | `save_query: `name` (a string), `adql` (a string) are required`; `launch_session: `type` (…), `name` (…), `image` (…) are required` — every required argument named, in its schema's order. |
| 1c | `bulk_update_observation_notes` `{"items":[{}]}`. | `bulk_update_observation_notes: `items[0].publisher_id` (a string) is required`. |
| 1d | `navigate_to` `{"mode":5}`; then ten wrong types of your choosing (plan 74 A-B3). | `` `mode` must be a string ``; each other one names its argument and the kind it takes. |
| 1e | Throughout the run: every answer you get. | None contains `DecodingError`, `CodingKeys`, `Swift.`, `Optional(` or a stack trace. Any one is a finding, with the call. |
| 1f | `get_session_log` `limit` `0`, `-1`, `1000000000`; then any other whole-number argument past its range in `man` (`maxRec` 5000, a `limit` of 0). | Refused at once: `get_session_log: `limit` is from 1 to 500, not 0`, and so on for each (75-FIX-1). A measurement — a radius, a position — keeps its tool's own sentence (FIX-4). |

### FIX-2 · An empty viewer says what opens one (74-A-2)

With nothing open in the viewer (close what is open, and say so first):

| # | Call | PASS if |
|---|---|---|
| 2a | `get_fits_view` | `state: "empty"`, and `next`: `Nothing is open in FITS Viewer: open_fits_file opens a downloaded observation's image, open_local_file a file on this Mac, open_vospace_file one in storage` |
| 2b | `get_cube_view` | `state: "empty"`, and `next`: `Nothing is open in Cube Viewer: open_cube opens a downloaded observation as a cube, open_local_file a file on this Mac, open_vospace_file with viewer "cube" one in storage` |
| 2c | `get_spec_view`; then `get_spectrum`, `get_spec_image`, `annotate_spectrum` `{"x":5000,"text":"qa74"}` | `next`, and each refusal: `No spectrum is open in Spec Viewer: open_spectrum opens one — a path, a Research record or the FITS Viewer's table — and open_vospace_file with viewer "spec" one in storage` |
| 2d | `get_analysis_view` with no project open (ask the person before `close_project` 16293-2422; open it again after) | `next`: `No spectrum is open in Remote Analysis: add_to_project adds one to the project open, open_project opens a project, create_project starts one` |
| 2e | Open one file in each viewer; read each view again. | `next` is gone. |

### FIX-3 · The activity banner (track A, outside the cases)

| # | Call | PASS if |
|---|---|---|
| 3a | Any call, then at once `list_ui_targets`. | The banner is a text `AI agent used list_ui_targets` and a button `Dismiss agent activity`; no button is named `AI agent used …`. |

### FIX-4 · A cone CADC searches (74-S-1, 74-S-2)

| # | Call | PASS if |
|---|---|---|
| 4a | `search_observations` `{"target":"M31","radiusDeg":R,"maxRec":2}` for R = `-1`, `0`, `180`, `90.5`. | Nothing sent, not even the name to the resolver: `radiusDeg is above 0 and at most 90 degrees, CADC's widest cone, not -1.0: for more of the sky, give `adql` without a cone` (and `0.0`, `180.0`, `90.5`). |
| 4b | `{"ra":0,"dec":90,"radiusDeg":1,"maxRec":5}` | Runs; rows around the pole (plan 74 S-B3). |
| 4c | `{"ra":360,"dec":0}`; `{"ra":10,"dec":91}` | `ra is in degrees from 0 to below 360, not 360.0`; `dec is in degrees from −90 to 90, not 91.0`. Nothing sent. |
| 4d | `search_observations` `adql` `SELECT TOP 2 Plane.publisherID FROM caom2.Plane AS Plane WHERE 1 = INTERSECTS(CIRCLE('ICRS', 10.68, 41.27, -1), Plane.position_bounds)` | `Not sent: a circle's radius is above 0 and at most 90 degrees, not -1`. |
| 4e | `set_search_form` `{"searchRadius":180}`, then `-1`, then `0`. | `searchRadius is above 0 and at most 90 degrees, not 180.0 (0 clears it to the default 1′)`, the same for `-1.0`; `0` clears the Radius field (`get_search_form`). |
| 4f | `set_search_form` `{"target":"10.68 41.27 180deg","execute":true}` | `executed: false`, `searchError`: `Not sent: a circle's radius is above 0 and at most 90 degrees, not 180.0`, and nothing sent — not even to the name resolver: a position is not a name (the retest saw a 3 s resolver call). **(person)** Typed in the form and searched: nothing is sent, and the reason shows where a search's error does. |

### FIX-5 · One statement, and the row cap (74-S-3, S-B6)

| # | Call | PASS if |
|---|---|---|
| 5a | `validate_adql_query` `SELECT TOP 1 Plane.publisherID FROM caom2.Plane; DROP TABLE x` | `valid: false`; one problem, `text` `DROP TABLE x`, `message` `a second statement after ";" — a query is one SELECT`. |
| 5b | The same ending in `;` with nothing after. | `valid: true`. |
| 5c | `search_observations` `adql` of 5a; `set_adql_editor` it and execute. | `Not sent: a second statement after ";" — a query is one SELECT`; the editor lists it and does not run. |
| 5d | `validate_adql_query` `SELECT TOP 10000000 Plane.publisherID FROM caom2.Plane`; then `TOP 5000`; then `TOP 100`. | `rows`: `TOP 10000000 is more than a search returns: Search keeps at most 30000 rows, search_observations at most 1000 (maxRec)`; `TOP 5000: search_observations returns at most 1000 rows (maxRec); Search keeps all 5000`; no `rows` for 100. (30000 is the default; Settings ▸ Endpoints can change it.) |

### FIX-6 · A slow call's time (74-S-4)

| # | Call | PASS if |
|---|---|---|
| 6a | A search that takes over 45 s. The first fixes run's `TOP 1` of SDSS answered in 13 s; a count of a whole large collection takes longer: `search_observations` `adql` `SELECT COUNT(*) AS n FROM caom2.Plane AS Plane JOIN caom2.Observation AS Observation ON Plane.obsID = Observation.obsID WHERE Observation.collection = 'SDSS'` (then `'HSTHLA'`, `'XMM'`). When one answers that it carries on, `list_activity` at once, then every 30 s until it ends. | Its task, "Answering search_observations for an assistant", counts `seconds` from the call: 45 or more at the first look. If CADC gives up, it ends near 120 s, and "no reply in 2 minutes" is then true. If none takes 45 s, SKIPPED with each one's time. |

### FIX-7 · A view change keeps its `why`; a read says it takes none (74-S-5)

| # | Call | PASS if |
|---|---|---|
| 7a | `set_search_form` `{"target":"M101","why":"qa74 FIX-7: a view change with its reason"}` | Applied. In `get_session_log`, the call's entry has that `why`, and its line reads `Called set_search_form — answered, in …, because: qa74 FIX-7: a view change with its reason.` |
| 7b | `get_current_view` `{"why":"x"}` | `get_current_view: `why` is for a change, and get_current_view changes nothing — call it without one`. |

### FIX-8 · No name is not resolved (S-B1)

| # | Call | PASS if |
|---|---|---|
| 8a | `resolve_target` `{"name":""}`, then `"   "`. | `name is empty: give a target's name, as M31 or NGC 1234`; nothing sent. |
| 8b | `"  M31  "` | Resolved as M31. |

### FIX-9 · A note is a Research record's (74-R-1)

Download two small DAO spectra first (the first run used `dao_r122_1990_000646` and `…000647`, 11 KB each);
call them A and B by their publisher IDs.

| # | Call | PASS if |
|---|---|---|
| 9a | `bulk_update_observation_notes` items `[{A, "text":"qa74 one"}, {"publisher_id":"ivo://cadc.nrc.ca/QA74?not-a-real-observation/nope","text":"x"}]` | `items[1]: No Research record has this publisher_id (list_downloaded_observations lists them; save_observation_to_research keeps one): ivo://cadc.nrc.ca/QA74?not-a-real-observation/nope`, whole — the first run's sentence was cut at 200 characters before its end; nothing proposed; A's note unchanged. |
| 9b | Items `[{A, "qa74 one"}, {B, "rating":2}, {A, "qa74 twice"}]` | `items[0] and items[2] are one record: give each once, with all its changes — <A>`; nothing changes. |
| 9c | `update_observation_note` the made-up ID alone. | As 9a, without `items[1]: `. |
| 9d | `update_observation_note` with A's `downloaded_observation_id` (the UUID) as `publisher_id`, text `qa74 by id`. | Applied; `get_observation_notes` of A's publisher ID has it, and Research shows it on A. |
| 9e | `bulk_update_observation_notes` `[{A, "qa74 a"}, {B, "qa74 b"}]` | "Update notes on 2 observations"; each record has its own text. |

Deleting a record keeps its note, by design: the manual's Delete says notes come back when the observation is
kept again (03-research). A note read after its record is deleted is not a finding.

### FIX-10 · Tags as the Tags field keeps them (74-R-2)

| # | Call | PASS if |
|---|---|---|
| 10a | `update_observation_note` B, tags `[" , ", "", "x ", "a, b", " عربى"]` | `get_observation_notes`: `["x", "a", "b", "عربى"]`. **(person)** B's Tags field reads `x, a, b, عربى`. |

### FIX-11 · The last copy (74-R-3, R-B7) — (person) Results off

| # | Call | PASS if |
|---|---|---|
| 11a | The person turns Settings ▸ Storage ▸ Results off. Download a small DAO file; `get_downloaded_observation` says `places: mac`; `remove_research_file_from_mac` it. | Refused: `<file> has no other copy: removing this one would lose it.` Nothing in Pending. The person turns Results back on. |

### FIX-12 · The figure is what the plot shows (`d57ce7fa`)

| # | Call | PASS if |
|---|---|---|
| 12a | A spectrum open, not zoomed: `export_spectrum` `{"what":"figure"}`. | The proposal reads `Export the spectrum as its plot shows it in Spec Viewer as PNG to Downloads`; the figure is the whole spectrum. |
| 12b | `set_spec_view` a `range` a tenth of the spectrum and a `band` inside it; three marks with words within a few Å (`annotate_spectrum`); a line list on; `export_spectrum` figure again. | The figure is that range and its flux; the band is drawn and in the legend as "Band"; every mark's words are written. |
| 12c | **(person)** The Export sheet with the same view. | It begins on "View on screen"; its preview is 12b's figure. |
| 12d | Three **text** marks (`kind` text) 2 Å apart at one flux, `qa74 a`, `qa74 b`, `qa74 c`; export the figure of that 60 Å view. | Each word reads alone: `qa74 c` beside its dot, `qa74 b` a line above, `qa74 a` a line above that, each moved word with a leader from its dot to its lower-left corner; no word over another or over a dot, and no leader through a word. (Run 1 read "qa74qa74qa74 c"; run 2 "qa74 a qa74 c" on one line; run 3 had the words apart but the leaders ran up through them and went unseen.) On screen they stay where they were put. |

### FIX-13 · Projects and marks by identity (`bf6b7959`)

| # | Call | PASS if |
|---|---|---|
| 13a | `add_to_project` `{"product":"table"}`; `{"file":"qa74-not-a-file.fits"}` | `` `product` is a run's: give `run` with it ``; `` `file` names one of a Research record's files: give downloaded_observation_id with it ``. |
| 13b | A spectrum open from storage (`open_vospace_file` `viewer: "spec"` in `verbinal-qa-74/`); `annotate_spectrum` it; `remove_annotation` `{"viewer":"spec","target":"vos:<its path>","id":"<mark>"}`. | Removed. |
| 13c | `remove_annotation` with `target` `vos:verbinal-qa-74/not-open.csv`. | `No file “vos:verbinal-qa-74/not-open.csv” is open in Spec Viewer or Remote Analysis: open it, or give its file's path`. |

### FIX-14 · Records that keep no main file, and files that are not cubes (first fixes run)

The JCMT 16293 records keep no main file, only files fetched by name, and each file is one pointing:
1 × 1 × N, a spectrum, not a cube.

| # | Call | PASS if |
|---|---|---|
| 14a | `open_cube` and `open_fits_file` of a JCMT 16293 record (`get_downloaded_observation` lists its files), without `file`. | `The record keeps no main file on this Mac; its files here are … — name one with `file`.` — never `observationNotFound` for a record just listed. |
| 14b | `open_cube` of the same record with `file` one of its files. | `Invalid FITS: <file> holds one spectrum (1×1×N), not a cube: open it in Spec Viewer`. Then `open_spectrum` with the same id and `file` opens it there. |
| 14c | `open_fits_file` `file` a name the record does not have. | `The record keeps no file “…” on this Mac. It has: …`. |

### FIX-15 · The cut steppers are named (first fixes run)

| # | Call | PASS if |
|---|---|---|
| 15a | An image open in the FITS Viewer; `list_ui_targets`. | `unnamed: 0`; the steppers beside Min and Max are `Min cut step` and `Max cut step`. |

### FIX-16 · A sync's time and who asked for it (74-A-4, track A's run 2)

| # | Call | PASS if |
|---|---|---|
| 16a | `sync_storage` once, with a `why`; then `explain_log_entry` of its `logToken`. | The verdict names the slowest request the log lists for it, not the last: `CANFAR storage answered in <the longest request's time>…(the slowest of <n> requests)`. Run 2 read "answered in 0.2 s" of a call with a 20 s request. |
| 16b | `list_activity` after 16a, if the sync took over 10 s and so is on the bar. | Its task's `startedBy` is `assistant`, as the log's `Began: Syncing with your storage — by the assistant, because: <your why>`. Run 2's bar said `app`. If the sync was quicker than 10 s it is not on the bar: SKIPPED with its time. |

---

## Part 2 — The tracks

For each track: **what we want to know**, the cases to run first, what to have ready, and what to watch.
Steps and PASS lines are plan 74's.

### Track A — the assistant's surface (what is left)

**What we want to know:** that every screen and every Settings section is reachable and named for an
assistant; that hints point without touching; that proposals, permissions and the activity bar behave; and
that the log explains what happened.

- **Done:** every case but those in §2a's row A (A1–A9, A11, A-B1–A-B5, A-B9's empty why). Do not run them
  again.
- **Left:** A-B9's long and emoji why; A-B10; A-B11, the one that once hung every tool; A8's pause with the
  person's Sync Now (§2a); then delete `qa74-a9`.
- **(person):** A10; A-B6 needs a second client; A-B8 needs notes and saved things at Ask me for its length,
  then back.
- **Watch:** any `unnamed` above 0; a screen whose `capture_view` disagrees with `get_current_view`; a hint
  left on screen after `clear_ui_hints`.

### Track S — Search, ADQL and catalogues (what is left)

**What we want to know:** that a search finds what CADC has — across RA 0, at the pole, in any unit and
time format — and that what the form, the editor and the tools say about it agree.

- **First:** S-B2 (a cone across RA 0 — rows from both sides), S-B4 (dates), S-B5 (nm and Hz give the
  same rows), S2 (the data train narrowing, and a choice upstream clearing what no longer fits).
- **Then:** S4, S5, S6 (an SDSS row: `atCADC: false`), S7, S8, S10, S11 (export, then count the rows in
  the file), S12, S-B7, S-B8, S-B9.
- **(person):** S-B10, S-B11 (mirrors off, then back).
- **Watch:** a count on screen that differs from `get_current_view`; an exported file whose row count or
  units differ from the table; a refusal in the editor that the tool does not give, or the reverse.

### Track R — Research (what is left)

**What we want to know:** that a file is never lost between this Mac and storage, that a record and its
notes stay one thing whatever is done to them, and that cutouts are right.

- **First:** R-B4's two not run — a cutout across RA 0, and a cutout of a real 1D spectrum (an HST `_x1d`
  or an ESPaDOnS file; the DAO files are 2000 × 2 images); R6 with `move_research_files` (copy, then
  move); R7's round trip; R-B5 (a different file of the same name already in storage — make it with
  `upload_text_to_vospace` in `Verbinal-Results/research/` only if `storage_rules` allows, else SKIP).
- **Then:** R2 (confirm the selected row with `list_ui_targets`, since `show_research_observation` answers
  no body), R-B2's 2,000-character note (the person pastes the 50,000 and times the screen), R-B8 (delete your record while its file is open
  in the FITS Viewer), R-B10 with a real cube (track C's), R8 (`export_research_bundle` bundles all of Research: ask
  the person first, and where).
- **(person):** R-B6, R-B7 (Results off), R-B9.
- **Watch:** `places` that disagrees with `list_vospace_path`; a badge that disagrees with `places`; a
  file in neither place after any step.

### Track F — FITS Viewer

**What we want to know:** that what the viewer shows and says is the data: pixel values as FITS defines
them, sky positions as the WCS defines them, marks and figures where they belong.

- **Data (CADC first):** a small HST `drz` or `flc` image with SIP distortion; a CFHT MegaPrime
  multi-extension file (F-B4, the person's yes for its size); a 16-bit image with `BZERO 32768`; an `.fz`
  file; an HST `_x1d` (F10).
- **First:** F4 (the probe's RA/Dec against the resolver), F-B2 (corners against the footprint), F-B3
  (physical values), F8 with the DS9 round trip, F-B1, F-B5, F-B11.
- **Then:** every other F case.
- **(person):** F-B8, F-B12, and F-B4's memory in Activity Monitor.
- **Watch:** a probe value that is the raw value when `BSCALE`/`BZERO` are set; a position off by a pixel
  (0- or 1-based); a mark that moves when the stretch or zoom changes.

### Track C — Cube Viewer

**What we want to know:** that a cube's spectral axis and units are read right, that a pixel's and a
region's spectrum are the cube's own values, and that playback and tabs never leave it stuck.

- **Data:** two cubes from CADC — a JCMT HARP raster map and an ALMA cube, the smallest that suit — each
  checked with `get_fits_header` (NAXIS1 and NAXIS2 above 1, NAXIS3 the spectral axis); one with a Stokes
  axis if CADC has one small enough. Not the JCMT 16293 records: those are single spectra (FIX-14).
- **First:** C3 against `get_cube_channel_profile`, C6 (`open_spectrum` `fromViewer: "cube"` and a region's
  mean), C-B1, C-B2, C-B5.
- **Then:** every other C case.
- **(person):** C-B4.
- **Watch:** a spectrum in Spec Viewer whose units differ from the cube's; a region mean that includes
  pixels outside the cube.

### Track V — Spec Viewer

**What we want to know:** that every reader gives the right units, medium and frame; that every unit change
round-trips; and that what is exported is what is shown.

- **First:** V2 (one of each reader), V4 with V-B4 (Å → Hz → Å, values unchanged), V-B5 (velocity axes),
  V-B1 (the log-axis crash), V-B2, V-B7.
- **Then:** every other V case. V7's data half: export CSV and ECSV, open both again, compare values.
- **(person):** V7's sheet (FIX-12 covers most of it), V9.
- **Watch:** a unit change that moves the marks or the band off their features; an export whose values or
  units differ from `get_spectrum`.

### Track P — Remote Analysis

**What we want to know:** that each of the seven analyses gives a right answer with its σ on data that suits
it, refuses before running when it cannot, and that a project keeps its members whatever is done to them.

- **Allocation:** at most six new runs; a run with the same inputs answers the earlier one for free. Plan
  them before the first: Baseline then Line moments on 16293-2422, Fit line profile, Normalize continuum,
  Radial velocity (ESPaDOnS or SPIRou), Template redshift (a quasar of known z). Stack epochs only if a run
  is left.
- **First:** P-B1, P-B2, P-B3 (refusals cost nothing), P5, P6, P8, P-B7, P-B9.
- **Then:** every other P case, in `qa74-project`. 16293-2422 is read, never changed, unless a case says so
  and puts it back.
- **(person):** P-B10.
- **Watch:** a value without σ; a run that fails after starting where a refusal was due; a member that
  changes identity after a remove and Put It Back.

### Track T — Storage and the sync

**What we want to know:** that any name the person can give a file survives the trip, that nothing outside
the person's home can be reached, and that the sync never writes a change twice or loses one.

- **First:** T-B1 (names with spaces, accents, `#`, `%`, `?`, `+`, 255 characters, a leading dot), T-B5
  (`../` must never leave the home), T-B3, T-B4, T-B6, T7.
- **Then:** every other T case, all in `verbinal-qa-74/`.
- **(person):** T8, T-B8 (scrolling), T-B10 (second Mac), T-B11.
- **Watch:** a name that lists differently from how it was given; a size that differs from the node's.

### Track K — Portal, batch jobs, Image Discovery

**What we want to know:** that what the Portal's cards show is what the tools say; that a launch is refused
before anything starts when it cannot work; and that long lists stay usable.

- **Allocation:** one small notebook session `qa74-nb`, with the person's yes, deleted at the end. The
  standing rule `headless_jobs_rules` holds: no batch job unless the person directs it.
- **First:** K-B1, K-B3, K-B5, K-B6 (refusals cost nothing), K1 against the cards, K6's paging.
- **Then:** K2, K3, K4, K5, K7, K8 (its add and remove with the person's yes).
- **(person):** K-B7.
- **Watch:** a card and a tool that disagree; a launch refused after it started.

### Tracks X and W — Remote Compute; Workflows and the AI Guide

**X — what we want to know:** that code runs, fails and times out as the manual says, and that its output
comes back whole or says how much was cut.
- The compute session is the person's: ask before X4 (start, stop) and X-B2 (a loop that never ends).
- **First:** X-B1's exception and `sys.exit(3)`, X-B3, X-B4, X-B5, X1's other four tools, X2.

**W — what we want to know:** that a workflow copy never changes its template, and that a guide tool always
waits for the person.
- **First:** W-B1 (a script tag shown as text), W-B2, W-B3, W-B4; then W1, W2, W4.
- **(person):** W3, only on the person's word.

### Track Z — sweeps (last)

**What we want to know:** that the app keeps its own promises everywhere at once: every control has a tool,
every refusal helps, the log tells the whole story, nothing secret leaks, and one fact is the same wherever
it is shown.

- **First:** Z1 on every screen (the banner's button is one of them, FIX-3), Z2 (collect every refusal the
  other tracks met, and judge each by plan 74 §4), Z6 (export the log and read it whole).
- **Then:** Z3, Z7.
- **(person):** Z4, Z5.

### Track G — the Mac app (the person)

Plan 74's G, at the person's pace. **First:** G5 (sign-in and expiry), G6 (French, every screen), G-B1
(offline), G-B6 (`0,5` in every number field).

---

## 3. The report

Plan 74 §7, one report per track, and each session's own file written as you go (§2, rules 2 and 6),
ending with `Stopped at <case>` or `Track done`; the dev team folds each into its track's report. Part 1's adds, for each FIX row: PASS or
FAIL, the words the app gave when they differ from this handout's, and the `logToken`. A FIX row that fails
is reported as `75-FIX-<n>`, severity as plan 74 §7.
