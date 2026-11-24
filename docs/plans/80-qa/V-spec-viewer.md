# QA 80 · V — Spec Viewer

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [17-spec-viewer](../../manual/en/17-spec-viewer.md).
**Reports:** `reports/V-<date>-<HHMM>.txt`. **Time:** one session of 5 minutes. **Allocation:** none.
**The person:** V7's sheet, V9.

## Status, 2026-11-21

- QA 79's V is done but for V-B1b, which no session ran, and the person's. V-B3 stays SKIPPED: CADC's SPIRou
  `s` products (`2572988s.fits`) are not read; a reader for them is the person's decision.
- **Session 1:** V-B1b. **(person):** V7's sheet, V9.
- **Run 2026-11-21** (`reports/V-2026-11-21-2052.txt`, `468de60f`): V-B1b PASS. V7, V9 move to QA 81;
  V-B3 stays the person's decision.

## Cases

| # | Steps | PASS if |
|---|---|---|
| V-B1b | V-B1's photometry table again, with one band drawn: `upload_text_to_vospace` `verbinal-qa-74/qa80-vb1b.csv` as V-B1 made it (100 nm 1.2 Jy band g; 200 nm 0; 400 nm −0.5); `open_vospace_file` viewer `spec`; `list_ui_targets`; then delete it. | The SED's name on screen: "The SED: 1 band". |
| V7 | **(person)** The Export sheet, zoomed in, with a band, close labelled marks and a line list on. | The sheet starts on View on screen; its preview is the zoom, flux too, the band in the legend, every label written. |
| V9 | **(person)** With 16293-2422 open in Remote Analysis: Spec Viewer's Add to Project, then Remove from Project in Remote Analysis. | In the project, then out; the file stays. |

## Clean-up

Close your sources; `qa80-vb1b.csv` deleted (V-B1b). `qa74-v1.csv` stays.
