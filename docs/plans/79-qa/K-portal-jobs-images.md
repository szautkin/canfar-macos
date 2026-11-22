# QA 79 · K — Portal, batch jobs, Image Discovery

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [06-portal-sessions](../../manual/en/06-portal-sessions.md),
[07-batch-jobs](../../manual/en/07-batch-jobs.md), [08-image-discovery](../../manual/en/08-image-discovery.md).
**Reports:** `reports/K-<date>-<HHMM>.txt`. **Time:** two sessions of 30 minutes.
**Allocation:** one small notebook session `qa79-nb`, with the person's yes, deleted at the end. No batch job:
the standing rule `headless_jobs_rules` holds. **The person:** K5's and K8's yes; K-B7.

## Status, 2026-11-21

- **Ran** on `e8deba26` (`reports/K-2026-11-21-1913.txt`, `reports/K-2026-11-21-1920.txt`): 79-K-1, 79-K-3, 79-K-4, 79-K-5 fixed; 79-K-2 was this plan's (CANFAR takes a one-character name). Checked in [QA 80 K](../80-qa/K-portal-images.md), with ended sessions.
- Not started.
- **Session 1, nothing launched:** K1–K4, K6, K-B1, K-B3, K-B5, K-B6. **Session 2:** K7, K8, K5 with the
  person's yes, K-B2, K-B4. **(person):** K-B7.

## What we want to know

That what the Portal's cards show is what the tools say; that a launch is refused before anything starts
when it cannot work; that long lists stay usable.

## Cases

| # | Steps | PASS if |
|---|---|---|
| K1 | `get_platform_load`; the cards (`list_ui_targets` on Portal; one picture at `maxPixels` 768). | The rings as the numbers; GPU says "Not reported" or its numbers. |
| K2 | `list_sessions`; `get_session`; `get_session_events`; `get_session_logs`. | Every session and its state; events and logs. |
| K3 | `list_session_types`; `list_session_images` by type and project; `list_recent_launches`. | As the cards show. |
| K4 | `show_launch_form` each tab, then with an `image`; `list_ui_targets`; a list longer than 12 (`open_ui`, `select_ui`). | The form, every control named; the searchable panel; nothing launches. |
| K6 | `list_headless_jobs` filtered by phase and by name, then `cursor`; `get_headless_job`; `get_headless_job_logs`; `get_headless_job_events`; `list_job_history` `failedOnly`. | Newest first; `total` and `counts` cover all; `next` while there is more; the history with why. |
| K-B1 | `launch_session` names of 1 character, 100, with spaces, with accents; cores and RAM past what CANFAR offers. | Refused before anything starts, each saying why. |
| K-B3 | `renew_session`, `get_session`, `delete_session` an unknown id. | Said. |
| K-B5 | `list_headless_jobs` with a made-up `cursor`; `contains` `".*["`. | Refused or none, said. |
| K-B6 | `find_images_with_packages` with no packages, twenty, a version constraint; `describe_image` an unknown image; `add_registry_image` an invalid name. | Each said. |
| K7 | `search_packages` "astropy"; `find_images_with_packages` astropy and numpy; `describe_image`; `get_image_manifest`; `list_probe_failures`; `get_probe_logs`. | Packages; images with both; versions; failures with reasons. |
| K8 | `search_image_registry` "astro"; `list_my_images`; with the person's yes `add_registry_image`, then `remove_registry_image`. | Found; listed; added in the Added tab; removed. |
| K5 | **(person's yes)** `launch_session` a small notebook `qa79-nb`; `renew_session`; `open_session` (ask); `delete_session`. | Launches, renews, opens, goes. |
| K-B2 | Only if the person is at the session limit already: `launch_session`. Else SKIPPED. | Refused: the limit, as the form shows it. |
| K-B4 | `delete_session` of a desktop app you launched in `qa79-nb`, if any. Else SKIPPED. | The app goes (a past bug left apps running and answered 200). |
| K-B7 | **(person)** Batch Jobs with many jobs: filter by typing, Show 500 More. | The sheet stays responsive (a past bug froze it with 10,000 jobs). |

## Clean-up

`qa79-nb` deleted; any registry image you added removed.

## Watch

A card and a tool that disagree; a launch refused after it started.
