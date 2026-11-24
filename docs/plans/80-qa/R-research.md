# QA 80 · R — Research (the person's)

**For:** the person, with an assistant for R8. **Manual:** [03-research](../../manual/en/03-research.md).
**Reports:** `reports/R-<date>-<HHMM>.txt`. **Allocation:** none.

## Status, 2026-11-21

- QA 79's R is done (`../79-qa/reports/R-2026-11-21-1537.txt`), no findings. **Settings ▸ Storage ▸ Results is
  still off from R6: turn it back on first.**
- **Left:** R8 with your yes; R-B2, R-B6, R-B9.
- **QA 80:** not run. Every case moves to QA 81's page of the person's cases.

## Cases

| # | Steps | PASS if |
|---|---|---|
| R8 | Ask the person first, and where: `export_research_bundle` exports all of Research. | Records, notes and files. Without a yes, SKIPPED. |
| R-B2 | **(person)** Paste 50,000 characters into a record's Notes field; set its tags to `" , ,, x "` with `update_observation_note` and read the Tags field. | Kept whole; the screen does not slow; the Tags field reads `x`. |
| R-B6 | **(person)** Quit Verbinal during a Move; open it again. | Each file is where it was or where it went, never in neither. |
| R-B9 | **(person)** Research's menu ▸ Move into the Database…, then Move Back to a File…. | Every record and note comes through each way; the backup is beside the file. |
