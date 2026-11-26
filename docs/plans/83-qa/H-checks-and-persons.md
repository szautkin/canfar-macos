# QA 83 · H — The fixes of QA 82, then the person's cases

**For:** a QA assistant guiding the person, with [the rules](./rules.md). **Manual:** the chapter each case
names. **Reports:** `reports/H-<date>-<HHMM>.txt`. **Time:** sessions of about 30 minutes or 40 calls.
**Allocation:** none, unless a case of the person's asks for it. **The person:** at the Mac; their word,
their yes, their hands where a case says so.

## Status, 2026-11-24

- QA 82 ([its README](../82-qa/README.md)): every agent case passed; session H found 82-H-1 (English on a
  French Mac), 82-H-2 (slowRead at 1.2 s), 82-H-3 (the cutout editor past the screen), the "Restart
  required" banner after a restart, and "3 actifs" against "2 assistants". All fixed: `1b0c3f41`,
  `e24869ea`, `4cc42ade`, `18b23faa`, `4aab686b`.
- 16293-2422 has 7 of its 8 sources; the eighth is a velocity cut in `~/Downloads`.
- **Session 1:** Q-H3, Q-DG, Q-SR, Q-R8, then Q-RB and Q-G6 with the person. **Then:** the person's cases
  from G-B1, in [their page](./persons-cases.md)'s order.
- **Closed, 2026-11-25.** Sessions 1–3 ran every check and the person's G cases (reports `H-2026-11-25-*`);
  what they found is [plan 84](../84-qa-83-fixes.md). [QA 84](../84-qa/README.md) goes on from S-B3.

## Cases

| # | Steps | PASS if |
|---|---|---|
| Q-H3 | **82-H-3.** `show_cutout_editor` `publisherId` `ivo://cadc.nrc.ca/CFHT?745234/745234p`, `cutBy` local (the 36-CCD MegaPrime file; ask the person to download it first if Research has not got it). `list_ui_targets`; `list_ui_targets` `includeScrolled` true; close the editor. | Cancel and Download Cutout are listed, in sight. The images list shows about eight CCDs in sight and the rest `inSight: false`, scrolled in its own list. The sheet fits the window. |
| Q-DG | **"3 actifs".** `open_settings` agent; `list_ui_targets`; read the activity bar's assistants control. | Diagnostics reads "Bridges connected: N, assistants: M" and "Tools registered: T"; M is the activity bar's count; its hover says what a bridge is. |
| Q-SR | **82-H-2.** `open_settings` aiCompute, then storage; each `list_ui_targets` `kind` all, `includeScrolled` true. | No `slowRead` unless the read took 2 s or more — write the time if one is said. |
| Q-R8 | **16293-2422's eighth source, the person's yes first.** `open_project` 16293-2422 (storage); `add_to_project` `path` `~/Downloads/Betelgeuse_-150-150kms-20261113-073016.ecsv`; `list_projects`. | 8 sources, each once; `missing` empty; 22 runs; nothing else changed. |
| Q-RB | **The banner, with the person.** Ask them: Settings ▸ General ▸ Language ▸ Français, **Restart Now**. After the relaunch, `open_settings` general; `list_ui_targets`. Ask them to choose English, then Français again, reading the pane after each. | After the relaunch in French: no "Redémarrage requis". English chosen: the banner shows. Français again: it goes. |
| Q-G6 | **82-H-1, still in French.** Every screen (`navigate_to` each) and every Settings section (`open_settings` each): `list_ui_targets` `kind` all. Then the person chooses English and **Restart Now**. | No English where QA 82's G6 found it (its report lists each place); write any English still seen, with where — a name the person typed, a file's name or a tool's name is not a finding. Decimals French. English again at the end. |
| G-B1 … | **The person's cases**, from G-B1, in [their page](./persons-cases.md)'s order. For each: say in a line or two what to do; set up with your tools what a tool can; wait; check with your tools wherever you can; write the verdict. "Skip" from the person is SKIPPED. | As each case's row says. |

## Clean-up

What you made, named `qa83-…`, removed; any setting a case changed, put back; Pending empty. The language
English at the end, unless the person says otherwise.
