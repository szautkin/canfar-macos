# QA 80 · G — The Mac app (the person)

**For:** the person, at their own pace; an assistant only takes the pictures G4 asks for.
**Manual:** [01-getting-started](../../manual/en/01-getting-started.md), [14-settings](../../manual/en/14-settings.md),
[the menus](../../manual/en/a-shortcuts-and-menus.md). **Reports:** `reports/G-<date>.txt`, a line a case.

## Status, 2026-11-21

Not started in QA 79. **First:** G5, G6, G-B1, G-B6.
- **QA 80:** not run. Every case moves to QA 81's page of the person's cases.

## What we want to know

That the app itself — Settings, menus, windows, sign-in, language, accessibility — does what the manual
says, offline and online.

## Cases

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

## Watch

English on a French Mac; a control VoiceOver reads by no name. Old bugs: an expired session once did not ask
to sign in (G5); Home could not narrow below 900 points (G3).
