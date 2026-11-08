# Analyses on CANFAR: `verbinal_analysis`

The Python package Verbinal deploys to the person's CANFAR home
(`~/.verbinal/analysis/<version>/`) and runs on their Remote Compute session
(plan 55, tier 2). It ships whole as a folder resource of the Mac app;
`tests/` does not ship.

- `requirements.json` — the one list of packages and minimum versions: the
  app reads it for the image check and the install, the session for its
  live check. A CANFAR descriptor names its packages; only this file says
  their versions (a kit test holds the two together).
- `runner.py` — one request in, one JSON document out on stdout: `run` an
  analysis (its envelope) or `check` the environment (layer 2,
  `environment.py`) with the known answers (layer 3, `known_answers.py`).
- `integrity.py` — the package checks its files against the `manifest.json`
  the app writes when it deploys; an edited or stray file answers
  `packageChanged`, and the app deploys again.
- `envelope.py` — what a recipe returns (`Result`) and raises
  (`InvalidInput`, `Failure`), and the envelope `AnalysisEnvelope` reads.
- `recipes/` — one module per analysis, named as its descriptor's id, with
  that descriptor's `VERSION`.

Nothing imports numpy or astropy at module level, so a broken environment
is reported, never a traceback.

**Tests.** What needs only the standard library runs anywhere, without
writing bytecode into the bundle:

```sh
cd Verbinal/SpecViewer/Analyses && python3 -I -B -m unittest discover -s tests -t tests
```

The known answers that need numpy, astropy, specutils and photutils run
where the analyses run: on the compute image, through Verbinal (D9). The
Mac itself never runs Python for the person.
