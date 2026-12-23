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

A ``run`` may ask for the check too (``"check": true``): the first analysis
on a session not yet checked gets its check in the same request, with no
start of its own. The report goes to ``runs/<id>/check.json`` beside the
answer, and a recipe whose packages are missing, too old or broken is not
run: its answer names them (``needsPackages``).

Before either, the package checks its own files; and Verbinal's package
folder for this image, ``packagesFolder``, goes first on the path, so its
installs serve only these analyses. A recipe's own prints go to stderr:
stdout carries the answer alone.

Paths may start with ``~``, the person's home, as the app names them. When
the request names a ``result`` file (relative to ``workdir``), the answer is
also written there, whole and atomically — the session's output is capped
below what an answer may be, and a job has no output to read.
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
    if not isinstance(request, dict):
        _answer(out, envelope.envelope("?", "?", "invalidInput",
                                       problem=envelope.problem("badRequest", "The request is not a JSON object.",
                                                                input="request")))
        return 1
    for key in ("workdir", "packagesFolder"):
        if isinstance(request.get(key), str):
            request[key] = os.path.expanduser(request[key])
    folder = request.get("packagesFolder")
    if folder and os.path.isdir(folder) and folder not in sys.path:
        sys.path.insert(0, folder)
    report = integrity.check(root)
    command = request.get("command", "run")
    result = request.get("result")
    if isinstance(result, str) and not _inside_workdir(result):
        _answer(out, envelope.envelope(request.get("analysis", "?"), request.get("version", "?"), "invalidInput",
                                       problem=envelope.problem("badRequest", f"The result file is not in the run's folder: {result}",
                                                                input="result")))
        return 1
    if not report["intact"]:
        document = _package_changed(request, report)
    elif command == "check":
        document = check(request, report)
    elif command == "run":
        document = run(request, checked=_check_beside(request, report) if request.get("check") else None)
    else:
        document = envelope.envelope(request.get("analysis", "?"), request.get("version", "?"), "invalidInput",
                                     problem=envelope.problem("unknownCommand", f"There is no command {command}.",
                                                              input="command"))
    text = envelope.dumps(document)
    if isinstance(result, str):
        _keep_or_say(text, os.path.join(request.get("workdir") or os.getcwd(), result))
    out.write(text)
    out.write("\n")
    out.flush()
    return 0


def check(request, report):
    """The environment's report and the known answers, as one document."""
    environment_report = environment.check(request, report)
    missing = [p["name"] for p in environment_report["packages"] if p["status"] in ("missing", "broken")]
    with contextlib.redirect_stdout(sys.stderr):
        recipes.load_all()
        answers = known_answers.run(missing=missing)
    return {"check": "environment", "package": __version__, "environment": environment_report,
            "knownAnswers": answers}


def run(request, checked=None):
    """One analysis's envelope: what its recipe found, or why it found
    nothing, with the versions it ran with and how long it took. With the
    check's report (``checked``), a recipe whose packages are not usable is
    not run."""
    analysis = request.get("analysis", "?")
    version = request.get("version", "?")
    try:
        with contextlib.redirect_stdout(sys.stderr):
            recipe = recipes.find(analysis)
    except Exception as error:  # a module that will not import
        traceback.print_exc(file=sys.stderr)
        return envelope.envelope(analysis, version, "failed", problem=envelope.problem(
            "recipeFailed", f"The analysis could not be loaded: {type(error).__name__}."))
    if recipe is None:
        return envelope.envelope(analysis, version, "failed",
                                 problem=envelope.problem("unknownAnalysis",
                                                          f"This package ({__version__}) has no analysis {analysis}."))
    if getattr(recipe, "VERSION", None) != version:
        return envelope.envelope(analysis, version, "failed", problem=envelope.problem(
            "versionMismatch", f"The app asked for {analysis} {version}; this package has {getattr(recipe, 'VERSION', '?')}."))
    if checked is not None:
        unusable = unusable_needs(checked, getattr(recipe, "NEEDS", ()))
        if unusable:
            return envelope.envelope(analysis, version, "failed", problem=envelope.problem(
                "needsPackages", f"The compute image needs {', '.join(unusable)}.", input=",".join(unusable)))
        if analysis in recipes_wrong(checked):
            # Its own known answer came out wrong here: what it would give cannot be trusted.
            return envelope.envelope(analysis, version, "failed", problem=envelope.problem(
                "knownAnswerWrong", f"{analysis}'s own known answer came out wrong on this compute image: "
                                    f"its results here cannot be trusted. Verify the environment again, or choose another image."))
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


def _blamed(checked):
    """What the check's wrong answers blame, by each case's own word (plan 59 Q1)."""
    return {blamed for case in checked["knownAnswers"]["cases"] if case["status"] in ("wrong", "error")
            for blamed in case.get("blames") or known_answers.blames_of(case["name"])}


def unusable_needs(checked, needs):
    """The packages of ``needs`` the check found missing, too old or broken,
    or that a wrong known answer blames."""
    statuses = {p["name"]: p["status"] for p in checked["environment"]["packages"]}
    wrong = _blamed(checked)
    return [name for name in needs if statuses.get(name) in ("missing", "tooOld", "broken") or name in wrong]


def recipes_wrong(checked):
    """The recipes whose own known answer the check found wrong, in its order."""
    wrong = _blamed(checked)
    return [case["name"] for case in checked["knownAnswers"]["cases"]
            if case["name"] in wrong and recipes.find(case["name"]) is not None]


def _check_beside(request, report):
    """The check, kept beside the run's answer as ``check.json``."""
    document = check(request, report)
    result = request.get("result")
    if isinstance(result, str):
        _keep_or_say(envelope.dumps(document), os.path.join(request.get("workdir") or os.getcwd(),
                                                            os.path.dirname(result), "check.json"))
    return document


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


def _inside_workdir(result):
    """``result`` names a file below the run's folder."""
    return bool(os.path.basename(result)) and not os.path.isabs(result) and ".." not in result.split("/")


def _keep_or_say(text, path):
    """Keeps ``text``; a disk that will not take it is said in the log, and
    the answer still goes to stdout."""
    try:
        _keep(text, path)
    except OSError:
        traceback.print_exc(file=sys.stderr)


def _keep(text, path):
    """Writes ``text`` to ``path`` beside it first, then renames it there:
    on one filesystem a reader sees the whole answer or none of it."""
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    partial = f"{path}.partial-{os.getpid()}"
    try:
        with open(partial, "w", encoding="utf-8") as handle:
            handle.write(text)
            handle.write("\n")
        os.replace(partial, path)
    finally:
        if os.path.exists(partial):
            os.remove(partial)
