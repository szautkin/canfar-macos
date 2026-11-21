# QA 76 — the rules for every feature

For the QA assistant. Read this page, then your feature's plan: together they are all you need. The user
manual (`docs/manual/en/`) is the spec; read a chapter only when a case names it.

## Starting

1. **`describe_app` once.** Write down `buildCommit` (a `+` means uncommitted changes: say so) and
   `serverVersion`. The session log's header keeps the build the session opened on, so the build is
   `describe_app`'s.
2. **`start_session` once:** who you are, your model, and "QA 76, <feature>". It waits for the person to
   click **Allow** in Verbinal: tell them, and wait. Do not call it again; if it timed out, ask the person.
3. **The person's instructions hold**, those of the session and these, given before:
   - Verbinal and its tools only, with no other apps and no network connections outside Verbinal.
   - A link CADC's DataLink gives for a data file may be followed, even to another archive, and the file
     retrieved.
   - The recommended mirrors of VizieR and Sesame may be used.
   - Ask before anything destructive.
4. **The standing rules:** `describe_app` names them. Read each by name in your feature's first session and
   list them in its report. Later sessions on the same build do not read them again.
5. **Start where the last session stopped.** Read your plan's **Status**, then the newest report of your
   feature in `docs/plans/76-qa/reports/`. A case with a verdict is done: never run a PASS again, nor set up
   again what a report says is set up. Begin at the first case without a verdict; of a case stopped part
   way, run only the part not done.

## While you work

6. **Save as you go, in a file of your own.** Make a new file `docs/plans/76-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`,
   named for when the session began. Its first lines: the feature, build, server, session id, your model,
   and `get_current_view.permissions`. Append each case's line **as soon as the case ends, before the next
   case's first call**, and each finding as soon as it is sure. Never edit any other file, earlier reports
   included.
7. **Short sessions, each in a new chat.** About 40 calls or 45 minutes; then append
   `Stopped at <case>: <why>`, or `Feature done`, and end. A long chat sends everything it holds with every
   request, and its connection drops ("the connection was interrupted repeatedly"). After that message,
   do not press Retry: the person opens a new chat.
8. **Pictures only where a PASS line needs one:** `capture_view` with `maxPixels` 768, one at a time.
   `list_ui_targets` and the tools' answers say the rest in text.
9. **No argument longer than about 2,000 characters.** A case that needs more is the person's: they paste it.
10. **A call that timed out is not sent again at once.** Every call answers within 45 s, or says it carries
    on in Verbinal. Read `list_activity` and `get_session_log` first; send again only what did not happen.
11. **If Verbinal stops answering,** stop: write the time and the last call that answered, and tell the
    person. Do not keep calling to see if it is back. While it is held, the person runs in Terminal
    `sample Verbinal 10 -file ~/Desktop/verbinal-held.txt`, for the dev team.
    - An answer with `slowRead` is a finding: copy it whole. It names what was slow on that screen.
12. **One assistant at a time.** If the activity bar says "2 assistants", the person closes the other in
    Settings ▸ AI Agent ▸ Connected Assistants. Two take each other's screen and sheets.
13. **The person's data is theirs.**
    - What you make goes in the storage folder `verbinal-qa-74/` and is named `qa74-…`: queries,
      workflows, projects, marks' text, bookmarks, sessions.
    - Delete only what you made. Never clear, delete or overwrite anything else, even to break something.
    - Never call `clear_research_archive`, `clear_user_site`, `clear_recent_searches`,
      `clear_probe_failures`, `delete_session_logs` or `remove_analysis_package`.
14. **The allocation is the person's.** Ask before `launch_session`, `start_compute`, `run_code`, any
    `spec_*` analysis, `discover_image_packages` and `launch_headless_job`. Your plan says what you may use.
15. **CADC data first.** Look in CADC's collections, thoroughly, before anything else.
16. **Every write carries a `why`.** What applies at once is the person's choice, kind by kind
    (`get_current_view.permissions`); what waits in Pending is theirs to decide.
17. **Say what you are about to do** before you change what the person sees: `navigate_to`, `select_ui`,
    `open_ui`, opening a sheet.
18. **Signing in is the person's.** Never ask for a password.
19. **Hints are not marks.** Hints point at the interface; marks are data kept with a file.
20. **Keep the screen unlocked.** On a locked screen every on-screen tool says so; that is not a bug.

## What is a bug

A difference between what Verbinal does and any of these:

| Oracle | How |
|---|---|
| The manual | `docs/manual/en/<chapter>.md`. A difference is a bug in the app or in the manual: report it either way. |
| The tool's own description | `man <tool>`: what it takes, does, applies or proposes. |
| The screen | `list_ui_targets` (and a picture, where needed) against the tool's answer. |
| The data | CADC's record (`get_observation_caom2`, the FITS header, the storage node's size). |
| A round trip | Export then open; Å → Hz → Å; save, relaunch, read back. It comes back the same. |
| Two tools on one fact | The Storage card and `get_storage_quota`; `get_spec_view` and `get_spectrum`. |
| The log | Every call, every write with its `why`, every slow reply with a `timing` block. |
| The science | A known star's position, a known redshift, a header's units. |

Also a bug, whatever the oracle: a crash or a hang (say the last call); an answer that shows the code's
inside (`nil`, `Optional(`, `DecodingError`, a Swift type, a stack trace, a raw id where a name belongs); a
refusal naming the wrong screen or no tool that helps; a control with no name (`unnamed` above 0), clipped
or overlapping; English on a French Mac; anything of the person's changed without their say.

Not a bug, by design: signing in and out, writing Settings, Allow and Deny for a session, Clear Finished and
Clear History, the Terms, Welcome and About sheets, pan and pinch, a menu that waits for the person
(`open_ui` answers `waiting: true`), the Go menu (the Mac's menu bar).

## Inputs to throw at any field

| Kind | Try |
|---|---|
| Text | `""`, `" "`, 300 characters, `"  M31  "`, `"ω Cen"`, `"🌟 star"`, `"عربى"`, `"O'Brien \"x\""`, `"a/b"`, `"../x"`, a newline, a tab, `"%20"`, `"#1"` |
| Numbers | `0`, `-1`, `1e308`, `"NaN"`, `"1,5"`, a string where a number goes, min above max, min equal to max |
| Sky | RA `0`, `359.9999`, `360`, `-0.1`; Dec `90`, `-90`, `90.0001`; `"00:42:44.3 +41:16:09"`; radius `0`, `-1`, `180` |
| Time | ISO and MJD, a reversed range, a future date, `2024-02-29`, `2023-02-29` |
| Lists | an empty array, the same item twice, `limit` 0 and 1e9, a `cursor` never given |
| Files | 0 bytes, a truncated FITS, a text file named `.fits`, `.fz`, gzip, a name with spaces, `#`, `%` or accents, two files of one name in two folders |

## The report

- **Each case:** `<id>  PASS | FAIL | PARTIAL | BLOCKED | SKIPPED  <one line>`. FAIL and PARTIAL cite the
  call's `logToken`, and what `explain_log_entry` says when it was slow or failed. SKIPPED is for a
  **(person)** case when the person is away, an allocation not given, or a precondition the plan names.
- **Each finding:** `76-<letter>-<n>`, with:
  - its severity: **S1** a crash, a hang, data lost or wrong, a secret shown, the person's things changed
    unasked; **S2** a feature that fails, a wrong result, a tool and the screen disagreeing; **S3** words
    that mislead, a control with no name, a slow reply with no `timing`; **S4** clipping, a typo, a
    translation;
  - the case and the fewest steps that make it happen;
  - what was expected, and which oracle says so;
  - what happened: the answer (trimmed), the `logToken`, what `explain_log_entry` says;
  - how often: every time, n of m, or once.
- **Outside the cases**, anything else you noticed. **Clean-up:** what you made and whether it is gone;
  what waits in Pending stays for the person. **Stopped at**, or **Feature done**.
