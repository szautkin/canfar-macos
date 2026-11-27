# Plan 86 — QA 84's findings: half a laptop's screen, as seen

**Date:** 2026-11-26. **Branch:** `1_4_3`. **From:** QA 84's session H, its first three sessions
([`H-2026-11-26-0645`](./84-qa/reports/H-2026-11-26-0645.txt),
[`H-2026-11-26-0720`](./84-qa/reports/H-2026-11-26-0720.txt),
[`H-2026-11-26-1924`](./84-qa/reports/H-2026-11-26-1924.txt)), on build `1629dda2`; "check other reports?"
(the person, 2026-11-26).

## Status, 2026-11-26

- **Built:** 84-H-1 to 84-H-4 and the two notes, with their tests; the gates green (the Mac suite, the kit,
  iOS). `3a70e4c6`.
- **Seen on screen:** in QA 84, its cases 84-H-1b to 84-N2b, then the person's checklist the second session
  left ([`H-2026-11-26-0720`](./84-qa/reports/H-2026-11-26-0720.txt), "Consolidated User-Dependent
  Checklist").

## What QA 84 found

The three sessions ran every case a tool can run, and left the rest for the person: the menu bar, the
keyboard, System Settings, the language, quitting and reopening, and what needs their word. Q-D5 failed on two
screens; Q-D5b found a third; one finding was outside the cases. The third session found nothing new: D6's
bundle, its rows and the manual all as planned; every main-window sheet within 720; the three findings still
there on the same build. `export_research_bundle` with `modules: []` exports Research, as without `modules`:
as made (`ExportAllTests`).

| Finding | What was wrong | Why | What was done |
|---|---|---|---|
| 84-H-1 (S2) | Search at 720: the four constraint columns 93 points each, words wrapped mid-word ("Observa-tion"), pop-ups cut to "S ↕" | four a line whatever the width, beside the 280-point side panel | the columns flow 4, 3, 2, then 1 a line, each at least 180 (`SearchFormView.columnMin`): two a line at 720, four at 1178 |
| 84-H-2 (S2) | Research at 720: the downloads list 180 points, "Downl/oads", a record's name cut to one letter or none | a quarter of the window, whatever the width; the size and badges before the name | the list a quarter, and never under 260 (`ResearchPanes`); the name before its size, which says how many files only where there is room |
| 84-H-4 (S2) | Spec Viewer and Remote Analysis at 720: the drag picker's Mark Line 18 points under Export… | the toolbar's `FlowLayout` kept a view wider than the row at its own ideal, and told what stood beside it that it needed no more than its room | a view wider than the row is offered the row's width, so the picker takes its short words ("Band", "Line") where the long do not fit; the width the widest needs is reported |
| 84-H-3 (S4) | the "AI agent is working…" banner: the last tool's name over the new count | each call animated the banner, so the old words faded out over the new; `capture_view` is a call itself, so every capture caught it | the banner springs in and out once a burst; a call changes its words in place |
| note | Cube Viewer's Close tab had no "Close <file>", as FITS Viewer's has | — | the same hint |
| note | `open_ui` "Features" opened the sheet behind Settings; Settings ▸ About ▸ Features… closes Settings first (D7) | the name and the button took two paths | by name, as the button: Settings closes; the button says it opens Features |

## Why plan 85's test did not see them

`HalfScreenLayoutTests` read the window's views: AppKit's controls, split views and scroll views. SwiftUI draws
its pop-ups, checkboxes, menus and words itself, with no view of their own, and a control cut inside its pane
is not past its edge. Now the same test also reads each screen at 720 as `list_ui_targets` does, through the
accessibility tree (`LaidOut.overlapping`, `LaidOut.wordsCut`): no control over another, and no word drawn in
less room than it takes at the app's smallest size. Before the fixes it found what QA 84 found, at the same
points — Mark Line `[335,200 83×20]` under Export… `[400,200 33×21]`, Search's Resolver and Preset,
Research's names — and nothing on the other screens. Research is laid out with three downloads, one an
assistant kept; Search's first two columns are on one line, each whole.

The banner's fade has no test: it is seen on screen (84-H-3b).

## Order

1. The fixes and their tests, a commit, gates green.
2. QA 84 sees them (84-H-1b to 84-N2b), at `3a70e4c6` or later, then goes on with the person's checklist.
