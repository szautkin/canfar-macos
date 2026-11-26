# QA 83 — QA 82's fixes to see, and the person's cases

**Date:** 2026-11-24. **Build:** branch `1_4_3` at `4aab686b` or later, built and launched by the person (later
commits that change only `docs/` need no rebuild).

QA 82 ([its README](../82-qa/README.md)) passed every agent case. Its session H, the agent guiding the
person, found five things, all fixed since:

| Finding | What was wrong | Fixed: what you should see | Case |
|---|---|---|---|
| 82-H-3 | the cutout editor of a 36-CCD file went past the screen, its buttons out of reach | the images list scrolls; Cancel and Download Cutout in sight | Q-H3 |
| — | "3 actifs" in Diagnostics, "2 assistants" on the bar | "Bridges connected: N, assistants: M", M the bar's | Q-DG |
| 82-H-2 | slowRead at 1.2 s on two Settings panes | said only from 2 s | Q-SR |
| — | 16293-2422 had 7 of its 8 sources | the eighth back, with your yes | Q-R8 |
| — | "Restart required" after restarting into French | only when a relaunch would change the language | Q-RB |
| 82-H-1 | English on a French Mac, on many screens | French | Q-G6 |

Then your cases, from G-B1.

## The part

One part, [H](./H-checks-and-persons.md): the agent runs the checks, then guides you through
[your cases](./persons-cases.md), as QA 82's session H did. A session is about 30 minutes; the next starts
where the report stops.

## Before the first session (the person)

1. **Quit every Verbinal first** (⌘Q until none is left in the Dock): after a Restart Now, Verbinal runs
   outside Xcode, and Run would start the new build beside the old one. Then build and launch from the
   commit above or later; sign in to CADC.
2. **Settings ▸ AI Agent ▸ Connected Assistants:** one assistant only, the QA one.
3. Pending empty.
4. Keep in Downloads `1941103i.fits` and `Betelgeuse_-150-150kms-20261113-073016.ecsv`; have the MegaPrime
   `745234p.fits.fz` in Research for Q-H3, or let the agent ask.

## Each session

Open a **new chat** in the QA client and paste the prompt the dev team gave for session H, with `82-qa`
changed to `83-qa`, or this:

> Read docs/plans/76-qa/rules.md, docs/plans/83-qa/rules.md and docs/plans/83-qa/H-checks-and-persons.md.
> Run the next session of that plan, guiding me where a case needs me. Write each case to your own new
> report file as soon as it ends. Stop after about 30 minutes.

## Reports

`docs/plans/83-qa/reports/H-<YYYY-MM-DD>-<HHMM>.txt`, one per session, never edited after.
