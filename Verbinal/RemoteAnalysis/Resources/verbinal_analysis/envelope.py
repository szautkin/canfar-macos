# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""The result envelope, as Verbinal's ``AnalysisEnvelope`` reads it.

A recipe gives a :class:`Result`; the runner wraps it with the analysis,
version, status, environment and timing. What a recipe refuses it raises
as :class:`InvalidInput`, what fails as :class:`Failure`: the person reads
the sentence, never a traceback.
"""

import json
import math

#: The most the app reads of an answer (run_code's result file cap).
MAX_BYTES = 1024 * 1024
#: The most points a series starts with before it is binned.
SERIES_POINTS = 4000


class InvalidInput(Exception):
    """An input or parameter the recipe refuses: which one, and why."""

    def __init__(self, input, text):
        super().__init__(text)
        self.input = input
        self.text = text


class Failure(Exception):
    """The analysis ran and could not finish; ``code`` names why."""

    def __init__(self, code, text):
        super().__init__(text)
        self.code = code
        self.text = text


class Result:
    """What a recipe found: values with σ and unit, words, series, products,
    warnings."""

    def __init__(self):
        self.values = {}
        self.texts = {}
        self.series = {}
        self.products = {}
        self.warnings = []

    def value(self, name, value, sigma=None, unit=None):
        value = float(value)
        if not math.isfinite(value):
            raise Failure("notFinite", f"{name} came out as {value}.")
        entry = {"value": value}
        if sigma is not None:
            sigma = float(sigma)
            if math.isfinite(sigma) and sigma >= 0:
                entry["sigma"] = sigma
            else:
                self.warn("noSigma", f"{name} has no usable σ ({sigma}).", {"name": name})
        if unit:
            entry["unit"] = str(unit)
        self.values[name] = entry
        return self

    def text(self, name, value):
        """A result in words, such as which template matched."""
        self.texts[name] = str(value)
        return self

    def add_series(self, name, x, y, points=SERIES_POINTS):
        self.series[name] = binned(x, y, points)
        return self

    def product(self, name, path):
        parts = path.split("/") if isinstance(path, str) else []
        if (len(parts) < 2 or parts[0] != "products" or "\\" in path or "\x00" in path
                or any(part in ("", ".", "..") for part in parts)):
            raise Failure("badProduct", f"{name} would be written outside products/: {path}")
        self.products[name] = path
        return self

    def warn(self, code, text, args=None, remedies=None):
        """A warning: its code, its English for tools, the numbers in it by
        name, so the app says it in the person's language, and what the
        person can do about it (:func:`remedy`)."""
        entry = {"code": code, "text": text}
        if args:
            entry["args"] = dict(args)
        offered = [one for one in remedies or [] if one is not None]
        if offered:
            entry["remedies"] = offered
        self.warnings.append(entry)
        return self

    def warn_all(self, warnings, remedies=None):
        """Each of a recipe's warnings, ``(code, text, args)``, with what
        ``remedies(code)`` gives for it, when it gives any."""
        for code, text, args in warnings:
            self.warn(code, text, args, remedies(code) if remedies else None)
        return self


def remedy(code, text, args=None, set=None, band=None, run=False):
    """A change that answers a warning (plan 59 M3), as the app reads it:
    parameters to ``set`` by name, a ``band`` (``"whole"`` or ``(lower,
    upper, unit)``), and whether it runs (``run``) again at once. The app's
    contract refuses one that names a parameter the analysis does not have.
    None, which :meth:`Result.warn` leaves out, when the band has no finite
    ends: a remedy without its band would change something else."""
    entry = {"code": code, "text": text, "run": bool(run)}
    if args:
        entry["args"] = dict(args)
    if set:
        entry["set"] = dict(set)
    if band is not None:
        if band != "whole":
            lower, upper = float(band[0]), float(band[1])
            if not (math.isfinite(lower) and math.isfinite(upper)):
                return None
            band = {"lower": lower, "upper": upper, "unit": str(band[2])}
        entry["band"] = band
    return entry


def binned(x, y, points=SERIES_POINTS):
    """``x`` and ``y`` with the non-finite pairs left out (JSON has no NaN),
    and, when longer than ``points``, each bin's lowest and highest point
    kept in order, so a narrow line or a spike is never binned away."""
    pairs = []
    for a, b in zip(x, y):
        a, b = float(a), float(b)
        if math.isfinite(a) and math.isfinite(b):
            pairs.append((a, b))
    count = len(pairs)
    if count > points:
        bins = max(1, points // 2)
        kept = []
        for index in range(bins):
            # Whole-number bounds: the last bin ends at the last point, which a float step could miss.
            start, stop = index * count // bins, (index + 1) * count // bins
            if start == stop:
                continue
            low = high = start
            for i in range(start + 1, stop):
                if pairs[i][1] < pairs[low][1]:
                    low = i
                if pairs[i][1] > pairs[high][1]:
                    high = i
            kept.extend(pairs[i] for i in sorted({low, high}))
        pairs = kept
    return {"x": [a for a, _ in pairs], "y": [b for _, b in pairs]}


def envelope(analysis, version, status="ok", result=None, problem=None, env=None, seconds=None):
    """The envelope, as a dict."""
    out = {"analysis": analysis, "version": version, "status": status}
    if result is not None:
        out["values"] = result.values
        out["texts"] = result.texts
        out["series"] = result.series
        out["products"] = result.products
        out["warnings"] = result.warnings
    if problem is not None:
        out["problem"] = problem
    if env:
        out["env"] = env
    if seconds is not None:
        out["timing"] = {"seconds": round(float(seconds), 3)}
    return out


def problem(code, text, input=None):
    out = {"code": code, "text": text}
    if input is not None:
        out["input"] = input
    return out


def dumps(document):
    """``document`` as one line of JSON, within :data:`MAX_BYTES`: series
    are binned further until it fits, and an answer that still cannot fit
    says so instead of being cut."""
    def encoded(value):
        return json.dumps(value, allow_nan=False, separators=(",", ":"), ensure_ascii=False)

    def failed(code, why):
        return encoded(envelope(document.get("analysis", "?"), document.get("version", "?"), "failed",
                                problem=problem(code, why)))

    try:
        text = encoded(document)
    except ValueError:
        return failed("notFinite", "The answer holds a number that is not finite.")
    size = len(text.encode("utf-8"))
    points = SERIES_POINTS
    while size > MAX_BYTES and document.get("series") and points > 16:
        points //= 2
        smaller = dict(document)
        smaller["series"] = {name: binned(s["x"], s["y"], points) for name, s in document["series"].items()}
        smaller["warnings"] = list(document.get("warnings", [])) + [
            {"code": "seriesBinned", "text": f"Each curve is binned to {points} points, so the answer fits.",
             "args": {"points": points}}]
        text = encoded(smaller)
        size = len(text.encode("utf-8"))
    if size > MAX_BYTES:
        return failed("tooLarge", "The answer is larger than 1 MB.")
    return text
