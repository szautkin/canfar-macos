# QA 82 · T — Storage, and the log's words

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [09-storage](../../manual/en/09-storage.md),
[12-ai-assistant](../../manual/en/12-ai-assistant.md). **Reports:** `reports/T-<date>-<HHMM>.txt`. **Time:**
one session of 10 minutes. **Allocation:** none.

## Status, 2026-11-24

- QA 81's T: every case PASS. Outside the cases it read "Deleted Recursively delete from VOSpace…" in the
  session log: a summary that did not start with its verb was written after its kind's verb. About a dozen
  tools did so ("Made Create VOSpace folder…", "Deleted Terminate session…"). The log now takes the verb
  a summary starts with (`d413189a`).
- **Session 1:** T-L1, T9.
- **Run 2026-11-24** (`reports/T-2026-11-24-1939.txt`, `d9d0f4bb`): T-L1, T9 PASS — each change line one verb.

## Cases

| # | Steps | PASS if |
|---|---|---|
| T-L1 | **New.** `vospace_mkdir` `verbinal-qa-74` / `qa82-l`; `upload_text_to_vospace` `verbinal-qa-74/qa82-l/a.txt`, content `a`; `delete_vospace_node` `verbinal-qa-74/qa82-l`, `recursive` true (it waits or applies as `permissions` says). `get_session_log` `only` changes, for this session. | The three change lines read "Created VOSpace folder: …", "Uploaded 1-byte text to VOSpace: …" and "Deleted from VOSpace, with all it holds: verbinal-qa-74/qa82-l/ …" — one verb each, at the start. The recursive delete's summary in Pending (or the log's decision) says "with all it holds" and the cap. |
| T9 | Clean-up: what T-L1 made is gone. | `qa74-v1.csv`, `fb11-a/`, `fb11-b/` stay. |
