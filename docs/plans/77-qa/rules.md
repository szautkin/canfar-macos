# QA 77 — the rules

For the QA assistant. QA 76's rules hold: read [them](../76-qa/rules.md) first, then this page, then your
part's plan. These are the differences.

1. **The build first.** `describe_app`'s `buildCommit` must have the fixes: `c7904446`, or a later one. If
   it is one of these, or one a QA 76 report names, it is older: stop at once, and tell the person to
   rebuild.
   `4b8a5315` `25a1e184` `cd9c30b8` `f974c4e5` `a58c855a` `6d8d2202` `e2cafa7e` `81010463` `f01848ca`
   `a2323d8b` `eb53bc06` `a7c90682` `7afc2520` `4392ead8` `81731938` `3c59916a` `906fd89e` `e5c8cd3b`
   `dd302589`.
2. **Reports** go to `docs/plans/77-qa/reports/<letter>-<YYYY-MM-DD>-<HHMM>.txt`, and findings are named
   `77-<letter>-<n>`. Start where the newest report of your part stops (QA 76 rule 5).
3. **`start_session`** says "QA 77, <part>".
4. **The standing rules** are read in the first QA 77 session (part A is first) and listed in its report.
   Later sessions on the same build do not read them again.
5. **Every case checks a fix,** and its PASS line quotes what Verbinal must say. Copy what it said into the
   case's line, whole, beside the verdict:
   - the same words: PASS;
   - other words that mean the same: PARTIAL, with both;
   - words that mean something else, or the old message the fix replaced: FAIL, a finding.
6. **What you make** goes in `verbinal-qa-74/`, named `qa77-…`, and is removed at the end (QA 76 rule 13).
7. **Nothing of these sessions needs the allocation:** no `run_code`, no `spec_*`, no session.
