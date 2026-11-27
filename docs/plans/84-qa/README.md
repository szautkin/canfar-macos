# QA 84 — plan 84's fixes to see, and the person's cases from S-B3

**Date:** 2026-11-25. **Build:** branch `1_4_3` at `3a70e4c6` or later, built and launched by the person
(later commits that change only `docs/` need no rebuild).

QA 83 ([its README](../83-qa/README.md)) saw QA 82's fixes pass. Its session H, the agent guiding the
person, found 83-H-1 to 83-H-9; [plan 84](../84-qa-83-fixes.md) says what each was. Fixed since, and the
person's decisions built — D5 and D6 by [plan 85](../85-half-screen-and-export-all.md), before this round
started:

| Finding | What was wrong | Fixed: what you should see | Case |
|---|---|---|---|
| 83-H-5 | Go ▸ Image Discovery… did nothing from Home | Portal, then the sheet | Q-F1 |
| D3 | ⌘8 opened Image Discovery | ⌘8 opens Remote Analysis | Q-D3 |
| 83-H-7 | the last FITS tab could not be closed; a lone cube had no tab | every tab has its × | Q-F2 |
| 83-H-6 | Help ▸ Verbinal Help opened GitHub; ⌘? beeped | docs.verbinal.com; ⌘? is macOS's (the Finder too) | Q-F3 |
| 83-H-2 | Endpoints said "re-checked daily" | "every 6 hours", as it is | Q-F4 |
| 83-H-4 | Settings opened on the other display, then flashed there | Settings by the main window, no flash | Q-F5 |
| D7 | About ▸ Features… opened over Settings | on the main window | Q-D7 |
| D4, 83-H-8 | four tiles a line; Addons out of sight | five a line, Addons in sight | Q-D4 |
| D8 | an old Verbinal answered, unseen | Diagnostics and `describe_app` say another copy runs | Q-D8 |
| D5 | Home narrowed to 460, the rest stopped at 900 | 720 on every screen: half a laptop's screen | Q-D5, Q-D5b, Q-D5c |
| D6 | Export All… wrote Research and Search only | everything that is yours, each with its count | Q-D6, Q-D6b |
| 83-H-1, D2 | English on a French Mac: conflicts, session types, dates, templates | French | Q-F6 |
| 83-H-3 | Show in Finder opened two windows | seen once more, with you | R1 |
| 83-H-9 | Tab did not move through Launch Session | seen with Keyboard navigation on | R2 |
| 84-H-1 | Search at 720: four columns of 93 points, words and pop-ups cut | two a line, each whole | 84-H-1b |
| 84-H-2 | Research at 720: the list 180 points, names cut to a letter | the list never under 260; the name first | 84-H-2b |
| 84-H-4 | Spec Viewer, Remote Analysis at 720: Export… over Mark Line | apart | 84-H-4b |
| 84-H-3 | the banner's words over one another | one line, changed in place | 84-H-3b |
| notes | Cube's Close tab said no file; Features by name showed behind Settings | "Close <file>"; Settings closes | 84-N1b, 84-N2b |

Then your cases, from S-B3. The 84-H rows are this round's own findings, from its first three sessions,
fixed by [plan 86](../86-qa-84-fixes.md): seen next, then the checklist the second session left for you.

## The part

One part, [H](./H-checks-and-persons.md): the agent runs the checks, then guides you through
[your cases](./persons-cases.md), as QA 83's session H did. A session is about 30 minutes; the next starts
where the report stops.

## Before the first session (the person)

1. **Quit every Verbinal first** (⌘Q until none is left in the Dock): after a Restart Now, Verbinal runs
   outside Xcode, and Run would start the new build beside the old one. Then build and launch from the
   commit above or later; sign in to CADC.
2. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one.
3. Pending empty.
4. Keep `1941103i.fits` in Downloads (Q-F2).

## Each session

Open a **new chat** in the QA client and paste:

> Read docs/plans/76-qa/rules.md, docs/plans/84-qa/rules.md and docs/plans/84-qa/H-checks-and-persons.md.
> Run the next session of that plan, guiding me where a case needs me. Write each case to your own new
> report file as soon as it ends. Stop after about 30 minutes.

## Reports

`docs/plans/84-qa/reports/H-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
