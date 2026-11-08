# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""What the stub calls: one request in, one JSON document out.

The request (``runs/<id>/run.json`` for an analysis) says its
``command``:

- ``run``: an analysis, by its ``analysis`` id and ``version``, with its
  ``inputs``, ``band`` and ``parameters``, in ``workdir`` (the project's
  folder). The answer is its envelope.
- ``check``: the environment (layer 2) and the known answers (layer 3).

Before either, the package checks its own files; and Verbinal's package
folder for this image, ``packagesFolder``, goes first on the path, so its
installs serve only these analyses. A recipe's own prints go to stderr:
stdout carries the answer alone.
"""

import contextlib
import json
import os
import platform
import sys
import time
import traceback

from . import __version__, envelope, environment, integrity, known_answers, recipes

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main(request_path, out=None, root=ROOT):
    """Answers the request at ``request_path`` on ``out`` (stdout)."""
    out = out or sys.stdout
    try:
        with open(request_path, encoding="utf-8") as handle:
            request = json.load(handle)
    except (OSError, ValueError) as error:
        _answer(out, envelope.envelope("?", "?", "invalidInput",
                                       problem=envelope.problem("badRequest", f"The request could not be read: {error}",
                                                                input="request")))
        return 1
    folder = request.get("packagesFolder")
    if folder and os.path.isdir(folder) and folder not in sys.path:
        sys.path.insert(0, folder)
    report = integrity.check(root)
    command = request.get("command", "run")
    if not report["intact"]:
        _answer(out, _package_changed(request, report))
        return 0
    if command == "check":
        _answer(out, check(request, report))
    elif command == "run":
        _answer(out, run(request))
    else:
        _answer(out, envelope.envelope(request.get("analysis", "?"), request.get("version", "?"), "invalidInput",
                                       problem=envelope.problem("unknownCommand", f"There is no command {command}.",
                                                                input="command")))
    return 0


def check(request, report):
    """The environment's report and the known answers, as one document."""
    environment_report = environment.check(request, report)
    missing = [p["name"] for p in environment_report["packages"] if p["status"] in ("missing", "broken")]
    with contextlib.redirect_stdout(sys.stderr):
        answers = known_answers.run(missing=missing)
    return {"check": "environment", "package": __version__, "environment": environment_report,
            "knownAnswers": answers}


def run(request):
    """One analysis's envelope: what its recipe found, or why it found
    nothing, with the versions it ran with and how long it took."""
    analysis = request.get("analysis", "?")
    version = request.get("version", "?")
    recipe = recipes.find(analysis)
    if recipe is None:
        return envelope.envelope(analysis, version, "failed",
                                 problem=envelope.problem("unknownAnalysis",
                                                          f"This package ({__version__}) has no analysis {analysis}."))
    if getattr(recipe, "VERSION", None) != version:
        return envelope.envelope(analysis, version, "failed", problem=envelope.problem(
            "versionMismatch", f"The app asked for {analysis} {version}; this package has {getattr(recipe, 'VERSION', '?')}."))
    workdir = request.get("workdir") or os.getcwd()
    started = time.monotonic()
    env = versions(getattr(recipe, "NEEDS", ()))
    try:
        with contextlib.redirect_stdout(sys.stderr):
            result = recipe.run(request, workdir)
    except envelope.InvalidInput as refused:
        return envelope.envelope(analysis, version, "invalidInput",
                                 problem=envelope.problem("invalidInput", refused.text, input=refused.input),
                                 env=env, seconds=time.monotonic() - started)
    except envelope.Failure as failure:
        return envelope.envelope(analysis, version, "failed", problem=envelope.problem(failure.code, failure.text),
                                 env=env, seconds=time.monotonic() - started)
    except Exception as error:
        # The traceback is the log behind Details; the person reads the sentence.
        traceback.print_exc(file=sys.stderr)
        first = str(error).splitlines()[0] if str(error) else ""
        return envelope.envelope(analysis, version, "failed", problem=envelope.problem(
            "recipeFailed", f"The analysis stopped: {type(error).__name__}{': ' + first if first else ''}."),
            env=env, seconds=time.monotonic() - started)
    return envelope.envelope(analysis, version, "ok", result=result, env=env, seconds=time.monotonic() - started)


def versions(needs):
    """The interpreter's version and each needed package's, as run."""
    import importlib.metadata
    found = {"python": platform.python_version(), "verbinal_analysis": __version__}
    for name in needs:
        try:
            found[name] = importlib.metadata.version(name)
        except importlib.metadata.PackageNotFoundError:
            found[name] = "missing"
    return found


def _package_changed(request, report):
    return envelope.envelope(request.get("analysis", "environment"), request.get("version", __version__),
                             "packageChanged", problem=envelope.problem("packageChanged", integrity.describe(report)))


def _answer(out, document):
    out.write(envelope.dumps(document))
    out.write("\n")
    out.flush()
