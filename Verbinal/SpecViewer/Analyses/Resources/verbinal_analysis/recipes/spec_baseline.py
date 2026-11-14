# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Baseline: a polynomial through a spectrum's line-free channels, taken off
(plan 66 P2) — what a radio astronomer does before measuring a line.

The polynomial, of ``order`` 0 to 7, is fitted by least squares
(``numpy.polynomial.Polynomial.fit``) to the channels outside the line
windows ``exclude`` — or, given none, to those iterative clipping keeps: a
channel more than ``clip`` × the residuals' robust rms (1.4826 × their median
absolute deviation) from the fit is left out, and it is fitted again, until
none change. Each channel is weighted by 1/σ when the file has errors. A
band, when one is chosen, is the stretch fitted.

What it gives: the residuals' rms in the fitted channels, how many there
were, the polynomial, the baseline and the subtracted spectrum; and, as a
product, the subtracted spectrum with its σ — each channel's own, else the
rms — the spectrum, its baseline and which channels were fitted, carrying
what its source is so it opens as its source did.
"""

from .. import inputs
from ..envelope import InvalidInput, Result
from ..known_answers import case

ANALYSIS = "spec_baseline"
VERSION = "1.0.0"
NEEDS = ["numpy", "astropy"]

ORDERS = range(0, 8)


def run(request, workdir):
    """Reads the source, fits its baseline, and keeps the subtracted spectrum as a product."""
    parameters = request.get("parameters") or {}
    source = inputs.spectrum(request, workdir)
    order = int(parameters.get("order", 1))
    found = fit_baseline(source.x, source.flux, source.sigma, order=order, exclude=parameters.get("exclude") or [])
    result = Result()
    for name, (value, sigma, unit) in measured(found, source).items():
        result.value(name, value, sigma, unit)
    result.text("polynomial", said(found, source.x_said))
    result.add_series("baseline", source.x, found["baseline"])
    result.add_series("subtracted", source.x, found["subtracted"])
    result.warn_all(found["warnings"])

    def write(path):
        from astropy.table import Table
        table = Table()
        table[source.axis] = source.x
        table["flux"] = source.flux
        if source.sigma is not None:
            table["uncertainty"] = source.sigma
        table["baseline"] = found["baseline"]
        table["subtracted"] = found["subtracted"]
        table["subtracted_uncertainty"] = found["subtracted_sigma"]
        table["fitted"] = found["fitted"]
        if source.x_unit is not None:
            table[source.axis].unit = source.x_unit
        for name in ("flux", "uncertainty", "baseline", "subtracted", "subtracted_uncertainty"):
            if name in table.colnames and source.flux_unit is not None:
                table[name].unit = source.flux_unit
        # What its source is goes with it: it opens in Spec Viewer as its source did (plan 66 piece 0).
        table.meta.update(inputs.carried([source]))
        table.meta.update({"analysis": ANALYSIS, "version": VERSION, "run": request.get("runID", ""),
                           "source": source.name, "parameters": dict(parameters), "rms": found["rms"]})
        table.write(path, format="ascii.ecsv", overwrite=True)

    result.product("table", inputs.write_product(workdir, request.get("runID", "run"), "baseline", "ecsv", write))
    return result


def measured(found, source):
    """What ``fit_baseline`` found, by name, as ``(value, σ, unit)``: the
    residuals' rms in the fitted channels, in the flux's unit, and how many
    there were — the values a run answers, and its code as Python prints."""
    return {
        "rms": (found["rms"], None, source.flux_said),
        "channels": (found["channels"], None, None),
    }


def fit_baseline(x, y, sigma, order=1, exclude=(), clip=3.0, iterations=20):
    """The baseline of ``y`` against ``x``: a polynomial of ``order`` through
    the channels outside ``exclude`` ([from, to] pairs in ``x``'s unit) — or,
    with none, those clipping at ``clip`` × the robust rms keeps — weighted by
    1/``sigma`` when given. Answers the baseline, the subtracted spectrum and
    its σ, which channels were fitted, their rms and count, the polynomial
    about the fitted channels' middle, and what to warn of."""
    import numpy

    x = numpy.asarray(x, dtype=float)
    y = numpy.asarray(y, dtype=float)
    if order not in ORDERS:
        raise InvalidInput("order", f"The order is 0 to 7, not {order}.")
    usable = numpy.isfinite(x) & numpy.isfinite(y)
    weights = None
    if sigma is not None:
        sigma = numpy.asarray(sigma, dtype=float)
        usable &= numpy.isfinite(sigma) & (sigma > 0)
        weights = numpy.where(usable, 1.0 / numpy.where(sigma > 0, sigma, 1.0), 0.0)
    fitted = usable.copy()
    for window in exclude:
        low, high = sorted(float(end) for end in window)
        fitted &= ~((x >= low) & (x <= high))
    centre = float(numpy.mean(x[usable])) if usable.any() else 0.0

    def fit(keep):
        if keep.sum() <= order + 1:
            raise InvalidInput("exclude", f"{int(keep.sum())} channels are left to fit a polynomial of order {order}: "
                                          f"it takes at least {order + 2}. Narrow the windows, or lower the order.")
        return numpy.polynomial.Polynomial.fit(x[keep] - centre, y[keep], order,
                                               w=None if weights is None else weights[keep])

    warnings = []
    polynomial = fit(fitted)
    if not exclude:
        for _ in range(iterations):
            residuals = y - polynomial(x - centre)
            spread = 1.4826 * float(numpy.median(numpy.abs(residuals[fitted] - numpy.median(residuals[fitted]))))
            if spread <= 0:
                break
            kept = usable & (numpy.abs(residuals) <= clip * spread)
            if numpy.array_equal(kept, fitted):
                break
            fitted = kept
            polynomial = fit(fitted)
    baseline = polynomial(x - centre)
    subtracted = y - baseline
    left = subtracted[fitted]
    rms = float(numpy.sqrt(numpy.sum(left ** 2) / max(1, left.size - (order + 1))))
    if fitted.sum() < 0.2 * usable.sum():
        warnings.append(("fewFitted", f"Only {int(fitted.sum())} of {int(usable.sum())} channels are fitted: "
                                      "the baseline is drawn from little of the spectrum.", {}))
    subtracted_sigma = sigma if sigma is not None else numpy.full_like(y, rms)
    return {"baseline": baseline, "subtracted": subtracted, "subtracted_sigma": subtracted_sigma,
            "fitted": fitted, "rms": rms, "channels": int(fitted.sum()), "order": order,
            "coefficients": [float(c) for c in polynomial.convert().coef], "centre": centre, "warnings": warnings}


def said(found, unit):
    """The polynomial as a person reads it: "0.12 + 0.034 (x − 230.538) + …, x in GHz"."""
    terms = []
    for power, coefficient in enumerate(found["coefficients"]):
        value = f"{coefficient:.6g}"
        if power == 0:
            terms.append(value)
        else:
            terms.append(f"{value} (x − {found['centre']:.9g})" + ("" if power == 1 else _superscript(power)))
    return " + ".join(terms) + (f", x in {unit}" if unit else "")


def _superscript(power):
    return "".join("⁰¹²³⁴⁵⁶⁷⁸⁹"[int(digit)] for digit in str(power))


@case("spec_baseline", ["numpy", "astropy"],
      {"baseline_230.52": 0.3 + 0.8 * (230.52 - 230.53) - 2.0 * (230.52 - 230.53) ** 2},
      rel=1e-9)
def _known_answer():
    import numpy

    x = numpy.linspace(230.50, 230.56, 601)
    truth = 0.3 + 0.8 * (x - 230.53) - 2.0 * (x - 230.53) ** 2
    # The line's window ±10σ wide: its wings beyond are below 1e-20, as an exact known answer needs.
    line = 5.0 * numpy.exp(-0.5 * ((x - 230.538) / 0.001) ** 2)
    found = fit_baseline(x, truth + line, None, order=2, exclude=[[230.528, 230.548]])
    at = int(numpy.argmin(numpy.abs(x - 230.52)))
    return {"baseline_230.52": float(found["baseline"][at])}
