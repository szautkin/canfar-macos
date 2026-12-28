# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Template redshift: which spectrum of a small library a spectrum looks
like, and at what redshift (plan 55, the CANFAR analyses).

The library is real spectra from CADC's archive, each at rest and citing the
product it came from (``templates/index.json``): quasars, galaxies and
stars, so it works with no download.

The spectrum and each template go on one logarithmic grid, where a redshift
is a shift in bins, their continua taken off by a moving mean wider than a
broad line. At each shift the template's best amplitude is fitted, weighted
by the spectrum's σ; the shift that explains most of the spectrum wins, an
amplitude below zero never does. A strong line is kept, not clipped, but
softened in both so that one line cannot outvote all the others.

Stars are only tried near rest, galaxies to z 1.5, quasars as far as asked.
What it gives: z with its σ, the correlation at the match, the template, the
next-best redshifts, and a warning when one of them is nearly as good.

It also says what it could not do. A redshift is tried only where a template
covers half of the spectrum, so on a far-ultraviolet one it stops early: when
that is short of what was asked, it says from where to where it went. And the
library is thin there, its nearby galaxies crossed by our own Galaxy's lines:
of its spectra moved to other redshifts and matched with the rest, 45 of 122
came out wrong on stretches of the ultraviolet shorter than a factor of two,
most with nothing to show it, and none of 11 from 1150 to 3000 Å. Such a
stretch is said to be one.

Each σ comes from the curvature of the fit, unless z differs between
stretches of the spectrum by well more than that explains; then it is that
scatter, and it says so, as Radial velocity does. To either is added what
the library itself allows: no template is the target's twin. On 14 spectra
from CADC outside the library the error was 230 km/s (rms), while the fit
alone claimed some 40.

The template named is the closest in shape, not a classification: a Seyfert
can match a starburst and still give the right redshift.
"""

import json
import math
import os

from .. import inputs
from ..envelope import InvalidInput, Result
from ..known_answers import case
from ..frames import air_to_vacuum
from ..logspectrum import (C_KMS, FEWEST_BINS, VERTEX, WEAK_PEAK, clear_of_telluric, pixel_of, prepared,
                           stretch_spread, vertex)

ANALYSIS = "spec_template_redshift"
VERSION = "1.3.0"
NEEDS = ["numpy", "scipy", "astropy"]

KINDS = ("all", "galaxy", "quasar", "star")
# The library's grid: no finer is worth comparing it on.
TEMPLATE_KMS = 150.0
# Wider than a quasar's broad lines, which are the signal.
CONTINUUM_KMS = 15000.0
# Departures are softened beyond this many mean deviations. The mean, not the
# median: on a clean spectrum most bins depart by nothing at all.
SOFTEN = 10.0
# Of the spectrum's bins, what a template must cover to be believed.
FEWEST_SHARED = 0.5
# How far from rest each kind is tried.
STAR_REACH = 0.002
GALAXY_MOST = 1.5
LEAST_Z = -0.005
# Redshifts closer than this are one answer.
APART_KMS = 3000.0
ALTERNATIVES = 5
# The next answer this share of the best is nearly as good.
AMBIGUOUS = 0.9
# A spectrum that ends below this (Å) and spans less than this factor is a short stretch of the ultraviolet.
ULTRAVIOLET = 3200.0
SHORT_STRETCH = 2.0
# The scatter this many times the fit's σ is more than it explains.
MORE_THAN_FIT = 3.0
# What the library allows, measured on CADC spectra outside it.
LIBRARY_KMS = 250.0


def run(request, workdir):
    """Reads the source, compares it with the library, and keeps the
    candidates and the match as products."""
    parameters = request.get("parameters") or {}
    source = inputs.spectrum(request, workdir, 0)
    x, y, sigma = in_angstrom(source)
    try:
        zmax = float(parameters.get("zmax", 2.0))
    except (TypeError, ValueError):
        raise InvalidInput("zmax", "The largest redshift is a number above 0.")
    found = template_redshift(x, y, sigma, templates=parameters.get("templates", "all"), zmax=zmax, telluric=bool(parameters.get("telluric", True)),
                              medium=source.medium)
    result = Result()
    for name, (value, sigma_value, unit) in measured(found, source).items():
        if value is not None:
            result.value(name, value, sigma_value, unit)
    result.text("template", found["title"])
    if found["alternatives"]:
        result.text("alternatives", ", ".join(f"{item['z']:.4f}" for item in found["alternatives"]))
    result.add_series("score", found["score_z"], found["score"])
    result.add_series("spectrum", found["rest"], found["values"])
    result.add_series("match", found["rest"], found["model"])
    result.warn_all(found["warnings"])

    def meta():
        return {"analysis": ANALYSIS, "version": VERSION, "run": request.get("runID", ""), "source": source.name,
                "parameters": dict(parameters), "template": found["template"], "template_source": found["template_source"]}

    def write_candidates(path):
        from astropy.table import Table
        table = Table()
        table["z"] = [item["z"] for item in found["candidates"]]
        table["template"] = [item["template"] for item in found["candidates"]]
        table["kind"] = [item["kind"] for item in found["candidates"]]
        table["score"] = [item["score"] for item in found["candidates"]]
        table["peak"] = [item["peak"] for item in found["candidates"]]
        table.meta.update(meta())
        table.write(path, format="ascii.ecsv", overwrite=True)

    def write_match(path):
        import astropy.units as u
        import numpy
        from astropy.table import Table
        table = Table()
        table["rest_wavelength"] = numpy.asarray(found["rest"]) * u.AA
        table["spectrum"] = found["values"]
        table["template"] = found["model"]
        table.meta.update(meta())
        table.write(path, format="ascii.ecsv", overwrite=True)

    run_id = request.get("runID", "run")
    result.product("candidates", inputs.write_product(workdir, run_id, "candidates", "ecsv", write_candidates))
    result.product("comparison", inputs.write_product(workdir, run_id, "comparison", "ecsv", write_match))
    return result


def measured(found, source):
    """What ``template_redshift`` found, by name, as ``(value, σ, unit)``:
    the values a run answers, and its code as Python prints."""
    values = {"z": (found["z"], found["sigma"], None), "peak": (found["peak"], None, None)}
    if found["sigma_fit"] is not None:
        values["fitSigma"] = (found["sigma_fit"], None, None)
    if found["sigma_stretches"] is not None:
        values["stretchSigma"] = (found["sigma_stretches"], None, None)
    return values


def in_angstrom(source):
    """The source's axis in Å, ascending, with its flux and σ."""
    import astropy.units as u
    import numpy

    if source.x_unit is None:
        raise InvalidInput("sources", f"{source.name} has no spectral unit: a redshift needs one.")
    try:
        angstrom = (numpy.asarray(source.x) * source.x_unit).to_value(u.AA, equivalencies=u.spectral())
    except u.UnitConversionError:
        raise InvalidInput("sources", f"{source.name}'s axis ({source.x_unit}) is not a wavelength, frequency or "
                                      f"energy: a redshift needs one.")
    order = numpy.argsort(angstrom, kind="stable")
    return angstrom[order], source.flux[order], None if source.sigma is None else source.sigma[order]


def library(kinds="all"):
    """The templates of ``kinds``: each one's index entry, with its
    ``wavelength`` (Å, vacuum, at rest) and ``flux``."""
    import numpy
    from astropy.table import Table

    folder = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "templates")
    with open(os.path.join(folder, "index.json"), encoding="utf-8") as file:
        entries = json.load(file)["templates"]
    chosen = []
    for entry in entries:
        if kinds == "all" or entry["class"] == kinds:
            table = Table.read(os.path.join(folder, entry["id"] + ".ecsv"), format="ascii.ecsv")
            chosen.append(dict(entry, wavelength=numpy.asarray(table["wavelength"], dtype=float),
                               flux=numpy.asarray(table["flux"], dtype=float)))
    return chosen


# MARK: - The redshift, on arrays

def template_redshift(x, y, sigma, templates="all", zmax=2.0, telluric=True, medium="vacuum", seed=None, among=None):
    """The redshift of a spectrum, ``x`` in Å, by the template it fits best;
    see the module's words. ``among`` replaces the library; ``seed`` is taken
    as every recipe's is, and nothing here draws."""
    import numpy

    if templates not in KINDS:
        raise InvalidInput("templates", f"The templates are all, galaxy, quasar or star, not {templates}.")
    if not (zmax > 0 and math.isfinite(zmax)):
        raise InvalidInput("zmax", "The largest redshift is a number above 0.")
    x, y = numpy.asarray(x, dtype=float), numpy.asarray(y, dtype=float)
    if len(x) < FEWEST_BINS:
        raise InvalidInput("sources", "The spectrum has too few usable points to compare with a template.")
    if not (numpy.isfinite(x).all() and (x > 0).all() and numpy.isfinite(y).all()):
        raise InvalidInput("sources", "The spectrum's wavelengths are all to be above 0, and its flux finite.")
    if sigma is not None and not (numpy.isfinite(sigma).all() and (numpy.asarray(sigma) > 0).all()):
        raise InvalidInput("sources", "The spectrum's errors are all to be above 0.")
    warnings = []
    if medium == "air":
        x = air_to_vacuum(x)
    elif medium == "unknown":
        warnings.append(("mediumUnknown", "The spectrum does not say whether it is in air or vacuum: its redshift may be "
                                          "off by 0.0003.", {}))
    if sigma is None:
        warnings.append(("noErrorColumn", "The spectrum has no error column: every channel counts the same.", {}))
    step = max(pixel_of(x, float(numpy.min(x)), float(numpy.max(x))), math.log1p(TEMPLATE_KMS / C_KMS))
    first, spectrum = _on_grid(x, y, sigma, step, telluric)
    values, weights = spectrum[0], spectrum[1]
    bins = int((weights > 0).sum())
    fewest = max(FEWEST_BINS, int(FEWEST_SHARED * bins))
    among = library(templates) if among is None else among
    if not among:
        raise InvalidInput("templates", "No template of that kind is in the library.")

    fits = [_fit(values, weights, first, template, step, zmax, fewest) for template in among]
    fits = [item for item in fits if item is not None]
    if not fits:
        raise InvalidInput("sources", "The spectrum shares too little with any template in that range of redshifts: widen "
                                      "the range, or use a longer stretch.")
    tried = _short_of_asked(fits, among, zmax, step)
    if tried is not None:
        low, high = max(tried[0], 0.0), tried[1]
        warnings.append(("notAllTried", f"Only redshifts from {low:.3g} to {high:.3g} were tried: outside them, no template "
                                        f"covers half of this spectrum.", {"low": low, "high": high}))
    if templates != "star" and float(numpy.max(x)) < min(ULTRAVIOLET, SHORT_STRETCH * float(numpy.min(x))):
        warnings.append(("shortUltraviolet", "This is a short stretch of the ultraviolet, where the library is thin: in checks "
                                             "with its own spectra, more than one redshift in three was wrong. Confirm it with "
                                             "a line you know, or use a longer spectrum.", {}))
    candidates = _candidates(fits, step)
    if not candidates:
        raise InvalidInput("sources", "No template matches this spectrum at any redshift in the range.")
    best = candidates[0]
    fit = next(item for item in fits if item["template"]["id"] == best["template"])
    index = int(numpy.argmin(numpy.abs(fit["lags"] - best["lag"])))
    at_edge = index < VERTEX or index > len(fit["lags"]) - 1 - VERTEX
    if at_edge:
        warnings.append(("atEdge", f"The best match is at the edge of the range, z {best['z']:.4g}: widen it.", {"z": best["z"]}))
    centre = min(max(index, VERTEX), len(fit["lags"]) - 1 - VERTEX)
    window = slice(centre - VERTEX, centre + VERTEX + 1)
    lag, curvature = vertex(fit["lags"][window].astype(float), fit["score"][window])
    if at_edge and abs(lag - fit["lags"][index]) > 1:
        lag = float(fit["lags"][index])  # the window is not centred on the best shift: its top is another's
    z = math.expm1(lag * step)
    residual = max(fit["total"][index] - fit["score"][index], 0.0) / max(fit["shared"][index] - 1, 1)
    sigma_fit = (1 + z) * step * math.sqrt(2 * residual / -curvature) if curvature < 0 and residual > 0 else None

    model = _placed(fit["template_values"], fit["template_weights"], fit["first"], first, int(fit["lags"][index]), len(values))
    scatter = stretch_spread((values, weights, None), (model[0], model[1], None), 0, step)
    sigma_stretches = None if scatter is None else (1 + z) * step * scatter
    beyond_fit = sigma_stretches is not None and (sigma_fit is None or sigma_stretches > MORE_THAN_FIT * sigma_fit)
    measured_sigma = sigma_stretches if beyond_fit else sigma_fit
    library_sigma = (1 + z) * LIBRARY_KMS / C_KMS
    sigma_z = math.hypot(measured_sigma or 0.0, library_sigma)
    if beyond_fit and sigma_stretches > library_sigma:
        warnings.append(("scatterAcrossSpectrum",
                         f"The redshift differs across the spectrum by more than the fit allows: its σ includes that scatter, "
                         f"{sigma_stretches:.3g}.", {"scatter": sigma_stretches}))
    if best["peak"] < WEAK_PEAK:
        warnings.append(("weakMatch", f"The best template correlates weakly with the spectrum (peak {best['peak']:.2f}): "
                                      f"its redshift may mean little.", {"peak": best["peak"]}))
    alternatives = candidates[1:1 + ALTERNATIVES]
    if alternatives and alternatives[0]["score"] >= AMBIGUOUS * best["score"]:
        warnings.append(("ambiguous", f"Another redshift, z {alternatives[0]['z']:.4g}, fits nearly as well: look at both.",
                         {"z": alternatives[0]["z"]}))

    grid_rest = numpy.exp((first + numpy.arange(len(values)) + 0.5) * step) / (1 + z)
    shown = (weights > 0) & (model[1] > 0)
    amplitude = fit["amplitude"][index]
    score_z, score = _envelope(fits, step)
    return {"z": z, "sigma": sigma_z, "sigma_fit": sigma_fit, "sigma_stretches": sigma_stretches, "peak": best["peak"],
            "template": best["template"], "title": fit["template"]["title"], "kind": best["kind"],
            "template_source": fit["template"].get("publisherID", ""), "candidates": candidates[:1 + ALTERNATIVES],
            "alternatives": alternatives, "score_z": score_z, "score": score, "rest": grid_rest[shown].tolist(),
            "values": values[shown].tolist(), "model": (amplitude * model[0][shown]).tolist(), "warnings": warnings}


def _binned(x, y, sigma, step):
    """Points averaged into bins of ``step`` in ln λ: (ln λ, flux, σ or None
    for each filled bin, the first bin's index, how many bins)."""
    import numpy

    ln_x = numpy.log(x)
    index = numpy.floor(ln_x / step).astype(int)
    first = int(index.min())
    index -= first
    count = int(index.max()) + 1
    weight = numpy.ones(len(x)) if sigma is None else 1.0 / sigma ** 2
    total = numpy.bincount(index, weight, count)
    filled = total > 0
    safe = numpy.where(filled, total, 1.0)
    mean_x = numpy.bincount(index, weight * ln_x, count) / safe
    mean_y = numpy.bincount(index, weight * y, count) / safe
    noise = None if sigma is None else 1.0 / numpy.sqrt(safe)
    return mean_x[filled], mean_y[filled], None if noise is None else noise[filled], first, count


def _on_grid(x, y, sigma, step, telluric):
    """A spectrum on the grid of ``step``, its continuum off and its strong
    departures softened: (the first bin's index, (values, weights))."""
    import numpy

    ln_x, flux, noise, first, count = _binned(x, y, sigma, step)
    grid = (first + numpy.arange(count) + 0.5) * step
    keep = clear_of_telluric(numpy.exp(grid)) if telluric else numpy.ones(count, dtype=bool)
    if keep.sum() < FEWEST_BINS:
        raise InvalidInput("sources", "The spectrum has too few usable points to compare with a template.")
    values, weights, _ = prepared(numpy.exp(ln_x), flux, noise, grid, step, step, keep,
                                  continuum_kms=CONTINUUM_KMS, spike=None)
    return first, (_softened(values, weights), weights)


def _softened(values, weights):
    """Departures past ``SOFTEN`` mean deviations bent towards it: the line
    stays, and cannot outvote the rest by its height alone."""
    import numpy

    used = values[weights > 0]
    deviation = float(numpy.mean(numpy.abs(used))) if len(used) else 0.0
    if not deviation > 0:
        return values
    limit = SOFTEN * deviation
    return limit * numpy.tanh(values / limit)


def _reach(kind, z_max):
    """The redshifts a template of ``kind`` is tried at."""
    if kind == "star":
        return -STAR_REACH, min(z_max, STAR_REACH)
    if kind == "galaxy":
        return LEAST_Z, min(z_max, GALAXY_MOST)
    return LEAST_Z, z_max


def _fit(values, weights, first, template, step, z_max, fewest):
    """A template against the spectrum at every shift in its reach: at each,
    the best amplitude and how much of the spectrum it explains. None when
    no shift shares enough, or the template has too little on this grid."""
    import numpy
    from scipy.signal import correlate

    try:
        template_first, prepared_template = _on_grid(template["wavelength"], template["flux"], None, step, False)
    except InvalidInput:  # its own shortness at this step, not the spectrum's: the others are still tried
        return None
    t, valid = prepared_template
    used = (weights > 0).astype(float)
    wf = weights * values
    # At shift s, bin j of the template lies on bin j + s of the spectrum.
    a = correlate(wf, t, mode="full", method="fft")
    b = correlate(weights, t * t, mode="full", method="fft")
    f = correlate(wf * values, valid, mode="full", method="fft")
    n = correlate(used, valid, mode="full", method="fft")
    shifts = numpy.arange(len(a)) - (len(t) - 1)
    lags = shifts + first - template_first
    low, high = _reach(template["class"], z_max)
    inside = (lags >= math.floor(math.log1p(low) / step)) & (lags <= math.ceil(math.log1p(high) / step))
    inside &= numpy.rint(n) >= fewest
    inside &= b > 1e-9
    if inside.sum() < 2 * VERTEX + 1:
        return None
    a, b, f, n, lags = a[inside], b[inside], f[inside], numpy.rint(n[inside]), lags[inside]
    amplitude = a / b
    score = numpy.where(amplitude > 0, a * a / b, 0.0)
    peak = numpy.where(amplitude > 0, a / numpy.sqrt(b * numpy.maximum(f, 1e-30)), 0.0)
    return {"template": template, "lags": lags, "score": score, "peak": peak, "amplitude": amplitude, "total": f, "shared": n,
            "first": template_first, "template_values": t, "template_weights": valid}


def _short_of_asked(fits, among, z_max, step):
    """The redshifts tried, (lowest, highest), when they stop short of those
    asked by more than ``APART_KMS``; None when they do not. Stars are only
    ever tried near rest: they say nothing of the rest of the range."""
    far = [template["class"] for template in among if template["class"] != "star"]
    if not far:
        return None
    lags = [fit["lags"] for fit in fits if fit["template"]["class"] != "star"] or [fit["lags"] for fit in fits]
    low, high = min(int(own.min()) for own in lags) * step, max(int(own.max()) for own in lags) * step
    most = max(_reach(kind, z_max)[1] for kind in far)
    apart = math.log1p(APART_KMS / C_KMS)
    if low - math.log1p(LEAST_Z) <= apart and math.log1p(most) - high <= apart:
        return None
    return math.expm1(low), math.expm1(high)


def _candidates(fits, step):
    """The best redshifts over every template, best first, none closer to a
    better one than ``APART_KMS``."""
    import numpy

    found = []
    for fit in fits:
        score = fit["score"]
        # The ends of the reach count when they are a match: one beyond it rises to an end, and is said to be at
        # the edge. Chance rises to one as often: a galaxy among stars alone was given z -0.0025, of 0.07 alike.
        ends = fit["peak"][[0, -1]] >= WEAK_PEAK
        rises = numpy.concatenate([ends[:1], score[1:] > score[:-1]])
        holds = numpy.concatenate([score[:-1] >= score[1:], ends[1:]])
        tops = numpy.flatnonzero(rises & holds)
        for index in tops[numpy.argsort(score[tops])[::-1][:10]]:
            found.append({"lag": int(fit["lags"][index]), "z": math.expm1(int(fit["lags"][index]) * step),
                          "template": fit["template"]["id"], "kind": fit["template"]["class"],
                          "score": float(score[index]), "peak": float(fit["peak"][index])})
    found.sort(key=lambda item: item["score"], reverse=True)
    apart = math.log1p(APART_KMS / C_KMS) / step
    kept = []
    for item in found:
        if item["score"] > 0 and all(abs(item["lag"] - other["lag"]) >= apart for other in kept):
            kept.append(item)
    return kept


def _placed(values, valid, template_first, first, lag, count):
    """A template laid on the spectrum's bins at ``lag``: (values, valid)."""
    import numpy

    out, weight = numpy.zeros(count), numpy.zeros(count)
    offset = template_first + lag - first
    low, high = max(offset, 0), min(offset + len(values), count)
    if low < high:
        out[low:high] = values[low - offset:high - offset]
        weight[low:high] = valid[low - offset:high - offset]
    return out, weight


def _envelope(fits, step):
    """The best score at each redshift over every template, for the chart."""
    import numpy

    low = min(int(fit["lags"].min()) for fit in fits)
    high = max(int(fit["lags"].max()) for fit in fits)
    best = numpy.zeros(high - low + 1)
    for fit in fits:
        place = fit["lags"] - low
        best[place] = numpy.maximum(best[place], fit["score"])
    top = float(best.max())
    return numpy.expm1(numpy.arange(low, high + 1) * step).tolist(), (best / top if top > 0 else best).tolist()


# Lines at a known redshift against a template of the same lines: z comes back.
@case("spec_template_redshift", ["numpy", "scipy", "astropy"], {"z": 0.1234}, rel=2e-3)
def _known_answer():
    import numpy

    centres = numpy.linspace(3600.0, 7200.0, 25)

    def spectrum(x):
        return 1.0 + sum(2.0 * numpy.exp(-0.5 * ((x - c) / 4.0) ** 2) for c in centres * (1 + 0.013 * numpy.sin(centres)))

    rest = numpy.exp(numpy.arange(math.log(3000.0), math.log(9000.0), 2e-4))
    template = {"id": "lines", "title": "lines", "class": "quasar", "wavelength": rest, "flux": spectrum(rest)}
    x = numpy.exp(numpy.arange(math.log(4000.0), math.log(8500.0), 2e-4))
    found = template_redshift(x, spectrum(x / 1.1234), None, telluric=False, zmax=1.0, among=[template])
    return {"z": found["z"]}
