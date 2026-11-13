# Plan 60: the analyses' code as notebooks the person reviews, changes and runs

**Status: draft; D1–D6 decided by the person 2026-11-12, two points open (below). Nothing built. After plan 59.**

## What the person asked

2026-11-11, during plan 59: the Python code should not be stored as `.py` files, but as an artefact people
review, change and run with CANFAR Remote Compute. Asked which code and in what form, they chose:

- **each run's code**: the script Show Code makes for a run, the recipe called on the run's own spectrum
  with its values and seed;
- **the recipes themselves**: Verbinal's analysis package, deployed to `.verbinal/analysis/<version>/`;
- as **Jupyter notebooks** (`.ipynb`, JSON), which also open in a CANFAR notebook session.

## What there is now

- The package ships in the app (`Verbinal/SpecViewer/Analyses/Resources/verbinal_analysis`), and is
  deployed to the person's storage as `.py` files with a `manifest.json` of their hashes
  (`AnalysisPackage.swift`). The manifest's hash is the package's identity in a run's provenance. An
  edited copy in the person's home is replaced at the next run.
- The runner finds a recipe by name and imports it (`recipes/__init__.py`, `importlib`). Each recipe
  registers its known answer.
- Show Code (`AnalysisCode.swift`, `get_analysis_code`) shows the recipe read-only, and for a run a Python
  script (`AnalysisPython.script`) that gives the run's numbers again. **Open in Remote Compute** puts that
  script in Remote Compute's editor (`set_compute_snippet`). Remote Compute runs Python or Bash text, not
  notebooks.
- A run is kept in the project's `runs/<id>/`: `request.json`, the spectra, `result.json`, `run.json`.

## The idea, to be decided

**A. A run's notebook.** Each run keeps `runs/<id>/run.ipynb`, made from its record: a first Markdown cell
with what it is (analysis, version, the sources with their checksums, band, every value, the facts said,
the seed); a cell that reads the run's own spectra from its folder; a cell that calls the recipe; a cell
that prints and plots what it found. Show Code shows it; **Open in Remote Compute** opens it.

**B. The recipes as notebooks.** Each recipe is a notebook: Markdown cells for its method and references,
code cells for its code. The package's loader reads a notebook with the standard library's `json` and runs
its code cells as the module — nothing new needed on the image. The manifest hashes the notebooks, so the
package's identity and the known answers hold as now.

**C. Remote Compute runs a notebook.** Its code cells, as one Python program on the session (D3, D5); what
it prints and the files it writes come back as any run's do.

**D. The person's own version of a recipe.** An edited recipe is kept apart from Verbinal's, and a run made
with it says so in its provenance and is never confused with a run of Verbinal's.

## Decisions, the person's (2026-11-12)

**Keeping is not running.** Code is kept as JSON a notebook can open, everywhere; it is run as Python, on
Remote Compute, where nobody interacts with it while it runs: the result comes back.

| # | Decided |
|---|---|
| D1 | Always kept as JSON, notebook-compatible (`.ipynb`): in the repository, in the app and in the person's storage. **No `.py` file in the repository or the app**, nor anything an App Store reviewer could take for the app's own code. An original never changes: to work on a recipe, a person or an assistant copies it and makes their own |
| D2 | A recipe of one's own is an artefact like an observation: kept on this Mac or in the person's VOSpace |
| D3 | Code runs as Python: Verbinal takes a notebook's code cells, in order, and runs them as one Python program. The notebook form is for keeping it, and for a person to save it and open it as a notebook elsewhere |
| D4 | A run's code is run as Python; it is kept as a notebook holding the code (its results stay in the run's `result.json`, not written into the notebook) — **to confirm** |
| D5 | No running cell by cell: Remote Compute runs it as Python, all at once |
| D6 | No notebook sessions |

## What follows from them (proposed)

- **One loader, standard library only.** It reads a notebook with `json` and runs its code cells, in
  order, as one module; Markdown cells and outputs are skipped. Nothing new is needed on the image. The
  first piece that loads the rest is the short Python text Verbinal already sends to the session through
  Remote Compute, kept in the app's Swift, not as a file.
- **Identity from the code, not the file.** A notebook's identity (manifest, run provenance, cache key)
  is the hash of its code cells' source. Jupyter rewrites a notebook's metadata, counts and outputs when it
  saves it; a hash of the whole file would call a recipe changed when only that changed.
- **A copy says what it came from.** A recipe of one's own records the original's analysis, version and
  code hash; a run made with it records the copy's, and is never mistaken for a run of Verbinal's.
- **The App Store.** Code never runs on the device: it runs on the person's CANFAR account. That is what
  App Review is told, in the review notes; the JSON form keeps the bundle free of scripts that an
  automated scan would flag, but is not itself the reason the app is acceptable.

## Open

- The Python tests (`tests/*.py`) never ship. Are they notebooks too, run by the same loader, or do they
  stay `.py` outside the app? "No `.py` in the repository" says notebooks.
- D4: as read above?

## Rules

As plan 59's: branch from what plan 59 leaves; each change starts with a failing test; recipes never run on
the Mac (standard-library tests locally, the rest on the compute image through `run_code`); every text has
its French; every UI change is seen on screen; commit only on the person's word.
