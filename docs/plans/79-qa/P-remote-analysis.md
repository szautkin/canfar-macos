# QA 79 · P — Remote Analysis: projects and analyses

**For:** a QA assistant, with [the rules](./rules.md). **Manual:** [18-remote-analysis](../../manual/en/18-remote-analysis.md).
**Reports:** `reports/P-<date>-<HHMM>.txt`. **Time:** three sessions of 30 minutes.
**Allocation:** at most six new runs, with the person's yes. A run with the same inputs answers the earlier
one for free. **The person:** the yes for the runs; P-B10.

## Status, 2026-11-21

- **Ran** on `e8deba26` (`reports/P-2026-11-21-1927.txt`): 79-P-1, 79-P-2, 79-P-4 to 79-P-8 fixed; 79-P-3 open, the person's. Checked in [QA 80 P](../80-qa/P-remote-analysis.md).
- Not started as a feature. FIX-13 passed before: `add_to_project` with `product` or `file` alone says what
  goes with it; the mark tools take a `vos:`/`caom:` identity.
- **Session 1, no runs:** P1–P5, P-gz, P-B1–P-B4, P-B8. **Session 2, the runs:** P6, P7, P8, P-B9.
  **Session 3:** P-B5–P-B7, P9, P10. **(person):** P-B10.

## What we want to know

That each of the seven analyses gives a right answer with its σ on data that suits it, and refuses before
running when it cannot; that a project keeps its members whatever is done to them.

## Before you start

Settings ▸ AI Compute has the compute image (`get_compute_env`). Storage project **16293-2422** is there:
read it, never change it, unless a case says so and puts it back. Your project is `qa79-project`. Plan the
six runs before the first: Baseline then Line moments on 16293-2422's product; Fit line profile; Normalize
continuum; Radial velocity (ESPaDOnS or SPIRou epochs); Template redshift (a quasar of known z from CADC).
Stack epochs only if a run is left.

## Cases

| # | Steps | PASS if |
|---|---|---|
| P1 | `list_projects`; `create_project` `qa79-project` on this Mac; `open_project`; `update_project` its notes. | Made, open, changed; the screen agrees. |
| P2 | `add_to_project` a `path`, a `downloaded_observation_id`, a `source` open in Spec Viewer. | Each a member, said by the bar. |
| P3 | `get_analysis_view`; `set_analysis_view` `panel`, `analysesPart`, a unit. | The panes and the view as on screen. |
| P4 | `get_compute_env`; `verify_compute_env`; `suggest_analysis_images`; `list_analyses`. | The image and its state; the seven analyses. |
| P5 | `check_analysis` each analysis on a source that suits it. | Ready, or what is missing with the calls that fix it. |
| P-gz | `add_to_project` `path` `~/Downloads/1941103i.fits`: CADC's ESPaDOnS product, gzip under its `.fits` name. `check_analysis` Normalize continuum on it. | A member, read as Spec Viewer reads it (four choices, 213,758 points); Normalize continuum ready, or what is missing with the calls that fix it. A run on it only if one of the six is left. |
| P-B1 | Each analysis with a band outside the spectrum, of zero width, in the wrong units. | Refused before any run, saying why. |
| P-B2 | Baseline with exclude windows that hold no channels. | Refused (invalidArgument), not a failed job. |
| P-B3 | Stack epochs of one air and one vacuum spectrum; Radial velocity with one spectrum. | Air put in vacuum, said; one spectrum refused. |
| P-B4 | `create_project` titled `""`, 300 characters, `"a/b"`, `"🌟"`, and one a storage project already has. | Refused or kept, said; never a clash with the existing one. |
| P-B8 | `set_analysis_view` `source` a title two sources share. | Refused, naming both and "Remote Analysis". |
| P6 | **(person's yes)** The planned runs. | Each result as the manual says, each value with its σ; Template redshift within a few σ of the known z. |
| P7 | `list_analysis_runs`; `get_analysis_run`; `get_analysis_code`; `export_analysis_table`; `export_analysis_run`. | The runs; one in full; its code; the files. |
| P8 | `add_to_project` `run` a product; call it again. | One member, selected the second time. |
| P-B9 | A storage product open in Spec Viewer by `open_vospace_file`, then `add_to_project` `run` of the same product. | One member; Spec Viewer's source still works. |
| P-B5 | A member whose file you delete (yours), then `open_project` again; `add_to_project` `missing` to find it. | Shown as missing; found again. |
| P-B6 | `close_project` while a run of it is going (one of the six, if left). | The run ends and is kept with its project. |
| P-B7 | Remove from Project, then the bar's Put It Back. | The member returns as it was: id, choice, facts. |
| P9 | `copy_project_to_storage` `qa79-project`; `remove_project_from_mac` its Mac copy. | In storage; gone from this Mac, still in storage. |
| P10 | Clean-up: `delete_analysis_run` your runs in `qa79-project`; `delete_project` it. | As `permissions` says; nothing of 16293-2422 touched. |
| P-B10 | **(person)** Sign out while a run is going; sign in again. | The tile locks; the run finishes or stops, said; nothing lost. |

## Watch

A value without σ; a run that fails after starting where a refusal was due; a member that changes identity
after a remove and Put It Back. Old bugs: a run's storage product was once added twice (P8, P-B9);
Baseline's empty windows once failed the job (P-B2).
