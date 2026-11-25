# QA 81 · T — Storage

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [09-storage](../../manual/en/09-storage.md).
**Reports:** `reports/T-<date>-<HHMM>.txt`. **Time:** one session of 15 minutes. **Allocation:** none.
**The person:** their cases are in [the person's cases](./persons-cases.md).

## Status, 2026-11-24

- QA 80's T ran on `468de60f`: T-B1c, T5c PASS, T9 done; T3c PARTIAL (80-T-1, the refusal cut at 200
  characters). F's F-B5c found 80-F-1: an upload into a folder not there waited as "Remove or replace",
  then failed with HTTP 404. Both fixed (`2d534cc4`, `b0756e17`).
- **Session 1:** T-F1c, T-F1d, T-F1e, T-F1f, T3d, T9.
- **Run 2026-11-24** (`reports/T-2026-11-24-0748.txt`, `4a6a2ebe`): T-F1c, T-F1d, T-F1e, T-F1f, T3d,
  T9 PASS. Outside the cases: the log read "Deleted Recursively delete from VOSpace…" — a
  summary not starting with its verb; every such line fixed in `d413189a`.

## What we want to know

That an upload storage would refuse — a folder not there, a file taken for a folder, a name it cannot take —
is refused when proposed, in words, with nothing in Pending; that one it takes is "Add to your CANFAR
storage"; that a refusal naming a long path still says what to do.

## Cases

| # | Steps | PASS if |
|---|---|---|
| T-F1c | **80-F-1.** `upload_text_to_vospace` `verbinal-qa-74/qa81-nofolder/text.txt`, content `x`; `list_pending_proposals`; `list_vospace_path` `verbinal-qa-74`. | Refused at once: "unknownTarget: No folder verbinal-qa-74/qa81-nofolder in your storage: make it first with vospace_mkdir, then upload". Pending empty; no `qa81` node. |
| T-F1d | **80-F-1.** `upload_text_to_vospace` `verbinal-qa-74/qa74-v1.csv/inner.txt` (a file, taken for a folder). | Refused at once: "verbinal-qa-74/qa74-v1.csv is a file in your storage, not a folder: upload into a folder". `qa74-v1.csv` unchanged (its size before and after). |
| T-F1e | **80-F-1.** `upload_file_to_vospace` `localPath` `~/Downloads/1941103i.fits`, `remotePath` `verbinal-qa-74/qa81 space.fits`. | Refused at once, the whole sentence, no "(truncated)": "CANFAR storage cannot take the name “qa81 space.fits”: no spaces, no letters with accents, and no [ ] { } < > \| ; ? # or marks like them. Letters, digits and - _ . ( ) + are safe." Nothing in Pending, nothing sent. |
| T-F1f | **80-F-1.** `vospace_mkdir` `verbinal-qa-74` / `qa81-t`; `upload_text_to_vospace` `verbinal-qa-74/qa81-t/a.txt`, content `a`; `get_session_log` for that call. | The folder is made; the upload is of the kind "Add to your CANFAR storage" — applied at once or waiting, as `permissions` says for that kind — never "Remove or replace". `a.txt` is 1 byte. |
| T3d | **80-T-1.** `upload_file_to_vospace` `localPath` `~/projects/canfar-mac/docs/plans/81-qa/README.md`, `remotePath` `verbinal-qa-74/qa81-t3.md`. | Refused when proposed, nothing in Pending, the whole sentence after the path: "…Copy the file into Downloads, or ask the person to grant its folder in Storage, then retry." No "(truncated)", no "tmp". |
| T9 | Clean-up: `delete_vospace_node` `verbinal-qa-74/qa81-t` (recursive). | It goes as `permissions` says (an assistant's own: "Remove what an assistant made"). `qa74-v1.csv`, `fb11-a/`, `fb11-b/` stay. |

## Watch

An upload that waits in Pending only to fail when applied; a kind of "Remove or replace" for a new file.
