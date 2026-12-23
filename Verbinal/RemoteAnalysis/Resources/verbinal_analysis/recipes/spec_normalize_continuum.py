# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Normalize continuum: the continuum under a spectrum, and the spectrum
divided by it (plan 55, the CANFAR analyses).

The continuum is a cubic spline with knots spaced every ``spacing`` points,
or a running median over ``spacing`` points, fitted to the points that are
continuum. They are found first against a running median, which narrow
lines barely move; then, iteratively, the points more than ``low`` σ below
the continuum (absorption) or ``high`` σ above it (emission) are left out
and it is fitted again, until none change. σ is the larger of a point's
error and the scatter of the continuum points about the fit (1.4826 × their
median absolute deviation): a fit's own small misses are not lines. Without
an error column it is that scatter alone, and the answer says so. A band,
when one is chosen, is the stretch normalized.

What it gives: the continuum and the normalized spectrum, with the
normalized σ; the scatter of the continuum points about 1 — robust, 1.4826 ×
their median absolute deviation, widened for the tails the clipping cut: the
σ of the normal whose part between the limits has the kept points' quartiles
— and the S/N that makes; how much of the spectrum was taken as continuum.

The spline is a least-squares cubic spline on fixed knots (scipy's
``LSQUnivariateSpline``), not a smoothing spline: its knots, not a
smoothing factor, say how closely it follows.
"""

import math

from .. import inputs
from ..envelope import InvalidInput, Result
from ..known_answers import case
from ..stats import MAD_PER_SIGMA
from .spec_stack_epochs import _merge_duplicates

ANALYSIS = "spec_normalize_continuum"
VERSION = "1.5.0"
NEEDS = ["numpy", "scipy", "astropy"]

METHODS = ("spline", "median")
#: Points a continuum needs to be fitted at all.
FEWEST_POINTS = 20
#: Fewer continuum points than this share of the spectrum is said.
FEW_CONTINUUM = 0.3
#: A normal distribution's interquartile range per σ.
IQR_PER_SIGMA = 1.34898


def run(request, workdir):
    """Reads the source, normalizes it, and keeps the normalized spectrum."""
    parameters = request.get("parameters") or {}
    source = inputs.spectrum(request, workdir)
    found = normalize_continuum(source.x, source.flux, source.sigma,
                                method=parameters.get("method", "spline"),
                                spacing=int(parameters.get("spacing", 100)),
                                low=float(parameters.get("low", 2.0)),
                                high=float(parameters.get("high", 3.0)),
                                iterations=int(parameters.get("iterations", 10)),
                                seed=request.get("runID", ANALYSIS))
    result = Result()
    for name, (value, sigma, unit) in measured(found, source).items():
        if value is not None:
            result.value(name, value, sigma, unit)
    # The flux too: each series is binned on its own, so the chart draws the data from its own.
    result.add_series("flux", source.x, source.flux)
    result.add_series("continuum", source.x, found["continuum"])
    result.add_series("normalized", source.x, found["normalized"])
    result.warn_all(found["warnings"])

    def write(path):
        from astropy.table import Table
        table = Table()
        table[source.axis] = source.x
        table["flux"] = source.flux
        if source.sigma is not None:
            table["uncertainty"] = source.sigma
        table["continuum"] = found["continuum"]
        table["normalized"] = found["normalized"]
        if found["normalized_sigma"] is not None:
            table["normalized_uncertainty"] = found["normalized_sigma"]
        table["continuum_point"] = found["continuum_points"]
        if source.x_unit is not None:
            table[source.axis].unit = source.x_unit
        for name in ("flux", "uncertainty", "continuum"):
            if name in table.colnames and source.flux_unit is not None:
                table[name].unit = source.flux_unit
        # What its source is goes with it: it opens in Spec Viewer as its source did (plan 66 piece 0).
        table.meta.update(inputs.carried([source]))
        table.meta.update({"analysis": ANALYSIS, "version": VERSION, "run": request.get("runID", ""),
                           "source": source.name, "medium": source.medium, "parameters": dict(parameters),
                           "iterations": found["iterations"]})
        table.write(path, format="ascii.ecsv", overwrite=True)

    result.product("table", inputs.write_product(workdir, request.get("runID", "run"), "normalized", "ecsv", write))
    return result


def measured(found, source):
    """What ``normalize_continuum`` found, by name, as ``(value, σ, unit)``:
    the continuum points' scatter about 1, the S/N it makes, and the share
    of the spectrum taken as continuum — the values a run answers, and its
    code as Python prints."""
    return {
        "rms": (found["rms"], None, None),
        "snr": (found["snr"], None, None),
        "continuumFraction": (found["continuum_fraction"], None, None),
    }


# MARK: - The continuum, on arrays

def normalize_continuum(x, y, sigma, method="spline", spacing=100, low=2.0, high=3.0, iterations=10, seed=""):
    """The continuum of ``y`` over ``x`` by ``method``, the points more than
    ``low`` σ below it or ``high`` σ above it left out until none change (at
    most ``iterations`` times), and ``y`` divided by it: the continuum, the
    normalized spectrum and its σ, which points are continuum, their
    scatter about 1 and the S/N, and warnings as ``(code, text)``. It draws
    nothing at random: ``seed`` is taken, as every recipe's is, and unused."""
    import numpy

    if method not in METHODS:
        raise InvalidInput("method", f"The method is spline or median, not {method}.")
    x = numpy.asarray(x, dtype=float)
    y = numpy.asarray(y, dtype=float)
    count = len(x)
    if count < FEWEST_POINTS:
        raise InvalidInput("band", f"The spectrum holds {count} points; a continuum needs at least {FEWEST_POINTS}.")
    if not 5 <= spacing <= count // 2:
        raise InvalidInput("spacing", f"The spacing is from 5 to {count // 2} points for {count} points, not {spacing}.")
    for name, limit in (("low", low), ("high", high)):
        if not (limit > 0 and math.isfinite(limit)):
            raise InvalidInput(name, "A clipping limit is a positive number of σ.")
    if not 1 <= iterations <= 50:
        raise InvalidInput("iterations", "It iterates from 1 to 50 times.")
    errors = None if sigma is None else numpy.asarray(sigma, dtype=float)
    if not (numpy.isfinite(x).all() and numpy.isfinite(y).all()):
        raise InvalidInput("sources", "The spectrum has points that are not numbers.")
    if numpy.any(numpy.diff(x) < 0):
        raise InvalidInput("sources", "The spectrum's axis is not in order.")
    warnings = []

    # First, against a running median: narrow lines barely move it.
    from scipy.ndimage import median_filter
    keep = numpy.ones(count, dtype=bool)
    keep = _within(y - median_filter(y, size=spacing | 1, mode="nearest"), errors, keep, low, high)
    if keep.sum() < max(FEWEST_POINTS // 2, int(0.05 * count)):
        keep = numpy.ones(count, dtype=bool)
    continuum = _fit(x, y, errors, keep, method, spacing)
    done = 0
    for done in range(1, iterations + 1):
        changed = _within(y - continuum, errors, keep, low, high)
        if changed.sum() < max(FEWEST_POINTS // 2, int(0.05 * count)):
            warnings.append(("tooFewContinuumPoints",
                             "Clipping would leave too few points to fit: the continuum is the one before it.", {}))
            break
        if numpy.array_equal(changed, keep):
            break
        keep = changed
        continuum = _fit(x, y, errors, keep, method, spacing)
    if errors is None:
        warnings.append(("noErrorColumn", "The spectrum has no error column: the clipping σ is the scatter of "
                                          "the continuum points.", {}))

    positive = continuum > 0
    with numpy.errstate(divide="ignore", invalid="ignore"):
        normalized = numpy.where(positive, y / continuum, numpy.nan)
        normalized_sigma = None if errors is None else numpy.where(positive, errors / continuum, numpy.nan)
    if not positive.all():
        warnings.append(("continuumNotPositive",
                         f"The continuum is zero or negative at {int((~positive).sum())} points: the normalized "
                         f"spectrum is left out there.", {"points": int((~positive).sum())}))
    fraction = float(keep.mean())
    if fraction < FEW_CONTINUUM:
        warnings.append(("fewContinuumPoints",
                         f"Only {fraction:.0%} of the spectrum was taken as continuum: lines may fill the band, "
                         f"or the spacing may be too fine.", {"fraction": fraction}))
    used = keep & positive
    # The continuum points are what clipping kept, their tails cut: their plain spread ran some 7 % under
    # the noise, their MAD some 4 % at the limits 2 and 3, and the S/N over either (plan 59 S8).
    rms = None
    if used.sum() > 1:
        rms = _robust_sigma(normalized[used]) * _unclipped(_clip_units(y - continuum, errors, keep)[used], low, high)
    snr = 1.0 / rms if rms else None
    return {"continuum": continuum, "normalized": normalized, "normalized_sigma": normalized_sigma,
            "continuum_points": keep, "rms": rms, "snr": snr, "continuum_fraction": fraction,
            "iterations": done, "warnings": warnings}


def _within(residual, errors, keep, low, high):
    """The points whose ``residual`` is within ``low`` σ below and ``high``
    σ above (``_clip_units``)."""
    z = _clip_units(residual, errors, keep)
    return (z > -low) & (z < high)


def _clip_units(residual, errors, keep):
    """Each ``residual`` in the clipping's σ: the larger of its error and
    the scatter of the ``keep`` points' residuals."""
    import numpy

    floor = _robust_sigma(residual[keep])
    scale = numpy.full(len(residual), floor) if errors is None else numpy.maximum(errors, floor)
    return residual / scale


def _unclipped(z, low, high):
    """How much wider the noise is than the robust spread of ``z`` shows —
    the kept points' residuals in the clipping's σ, which cut them at −``low``
    and ``high``: the σ of the normal whose part between the limits has
    their quartiles, over their own robust σ (plan 59 S8). 1 with too few
    points, or when no such normal is found."""
    import numpy
    from scipy.optimize import least_squares
    from scipy.stats import truncnorm

    z = z[(z > -low) & (z < high)]
    naive = _robust_sigma(z) if len(z) >= FEWEST_POINTS else 0.0
    q25, q50, q75 = numpy.percentile(z, [25, 50, 75]) if naive > 0 else (0.0, 0.0, 0.0)
    if not q75 > q25:
        return 1.0
    start = math.log((q75 - q25) / IQR_PER_SIGMA)

    def gap(p):
        middle, spread = p[0], math.exp(p[1])
        return truncnorm.ppf([0.25, 0.75], (-low - middle) / spread, (high - middle) / spread,
                             loc=middle, scale=spread) - (q25, q75)

    fit = least_squares(gap, [min(max(q50, -low / 2), high / 2), start],
                        bounds=([-low, start - 1.0], [high, start + 2.0]))
    if not fit.success or not numpy.all(numpy.isfinite(fit.fun)) or numpy.max(numpy.abs(fit.fun)) > 1e-3 * (q75 - q25):
        return 1.0
    return math.exp(fit.x[1]) / naive


def _fit(x, y, errors, keep, method, spacing):
    """The continuum through the ``keep`` points, over all of ``x``."""
    import numpy

    xs, ys = x[keep], y[keep]
    if method == "median":
        from scipy.ndimage import median_filter
        smooth = median_filter(ys, size=min(spacing | 1, len(ys)), mode="nearest")
        return numpy.interp(x, xs, smooth)
    from scipy.interpolate import LSQUnivariateSpline
    errs = None if errors is None else errors[keep]
    # Overlapping echelle orders can repeat wavelengths; LSQUnivariateSpline requires strictly increasing xs.
    xs, ys, errs = _merge_duplicates(xs, ys, errs)
    merged = numpy.isfinite(ys)
    xs, ys, errs = xs[merged], ys[merged], None if errs is None else errs[merged]
    if len(xs) < 4:
        raise InvalidInput("band", f"The continuum points are at {len(xs)} wavelengths; a spline needs at least 4.")
    weights = None if errs is None else 1.0 / numpy.where(errs > 0, errs, numpy.inf)
    if weights is not None and not numpy.all(numpy.isfinite(weights)):
        weights = None
    spline = LSQUnivariateSpline(xs, ys, _knots(x, xs, spacing), w=weights, k=3)
    return spline(x)


def _knots(x, xs, spacing):
    """Interior knots every ``spacing`` points of the whole spectrum, each
    with enough of the continuum points ``xs`` on both sides — a knot in a
    stretch of lines, with none, is dropped."""
    import numpy

    candidates = x[spacing:-spacing:spacing] if len(x) > 2 * spacing else x[[]]
    knots = []
    last = xs[0]
    for knot in candidates:
        between = numpy.searchsorted(xs, knot) - numpy.searchsorted(xs, last, side="right")
        if between >= 4:
            knots.append(knot)
            last = knot
    while knots and len(xs) - numpy.searchsorted(xs, knots[-1], side="right") < 4:
        knots.pop()
    return numpy.asarray(knots, dtype=float)


def _robust_sigma(values):
    """The scatter of ``values`` as a normal σ, from their median absolute
    deviation: lines left in it barely move it."""
    import numpy

    deviation = numpy.median(numpy.abs(values - numpy.median(values)))
    return float(MAD_PER_SIGMA * deviation) or float(numpy.std(values)) or 1e-12


# MARK: - Its known answer

# A continuum 2 + 0.3 sin(2π (x − 5000) / 700) under three absorption lines,
# without noise: the spline through what is left of it gives the continuum
# back where no line is.
@case("spec_normalize_continuum", ["numpy", "scipy", "astropy"],
      {"continuum_5500": 2.0 + 0.3 * math.sin(2 * math.pi * 500 / 700),
       "normalized_5500": 1.0},
      rel=1e-3)
def _known_answer():
    import numpy

    x = numpy.linspace(5000.0, 6000.0, 2001)
    continuum = 2.0 + 0.3 * numpy.sin(2 * numpy.pi * (x - 5000.0) / 700.0)
    lines = sum(0.6 * numpy.exp(-0.5 * ((x - centre) / 1.5) ** 2) for centre in (5200.0, 5450.0, 5800.0))
    y = continuum * (1.0 - lines)
    found = normalize_continuum(x, y, numpy.full_like(x, 0.001), spacing=100)
    at = int(numpy.argmin(numpy.abs(x - 5500.0)))
    return {"continuum_5500": float(found["continuum"][at]), "normalized_5500": float(found["normalized"][at])}
