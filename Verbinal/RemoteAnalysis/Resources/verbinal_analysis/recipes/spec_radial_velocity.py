# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Radial velocity: each spectrum's velocity against the first, by
cross-correlation (plan 55, the CANFAR analyses).

Every spectrum is put in Å and in one medium — air against vacuum alone is
83 km/s — then onto one logarithmic grid over the stretch all of them
cover, where a shift in velocity is a shift in bins. Telluric bands are left
out: they stay at rest at the observatory, and between epochs corrected to
the Sun they would pull the peak to the difference of the corrections. The
continuum is taken off, and each is correlated with the first, each channel
weighted by its σ.

A spectrum not yet in a frame gets its barycentric correction from astropy,
from its time, position and observatory; one its file says is corrected —
an ESPaDOnS product — is never corrected again.

What it gives: each epoch's velocity against the first, in km/s; the height
of each correlation's peak; the span between the extremes. Velocities are
relative: the first is 0 by definition.

Each σ comes from Monte Carlo draws of the per-channel errors, made on
each spectrum's own pixels lightly smoothed (a fraction of its lines' σ, so
that the data's own noise is not counted twice) and measured as the data
are — from the shape of the correlation when there are none, and it says
so — unless the
velocity differs between stretches of the spectrum by well more than those
explain; then it is that scatter, and it says so (the person's rule: report
which, and prefer the conservative one). Photon noise alone says ±0.7 m/s
for two epochs of Betelgeuse whose stretches differ by 480 m/s. Both are
given. A stretch holds fewer lines than the whole, so its scatter runs above
the errors even with noise alone: hence "well more".
"""

import math

from .. import inputs
from ..envelope import InvalidInput, Result, remedy
from ..known_answers import case
from .. import frames
from ..stats import seeded_rng
# Its tests' names for what moved to frames (plan 59 1.3: its test file passes unchanged).
from ..frames import air_to_vacuum as _air_to_vacuum, observation_time as _time  # noqa: F401
from ..logspectrum import (C_KMS, FEWEST_BINS, VERTEX, WEAK_PEAK, OnGrid, aligned as _aligned,
                           clear_of_telluric as _clear_of_telluric, correlation as _correlation, pixel_of as _pixel,
                           stretch_spread as _stretch_spread, vertex as _vertex)
from .spec_stack_epochs import in_first_units

ANALYSIS = "spec_radial_velocity"
VERSION = "1.4.0"
NEEDS = ["numpy", "scipy", "astropy"]

CORRECTIONS = ("auto", "none")
#: Where each σ comes from (plan 59 1.4).
SIGMA_FROM = ("auto", "errors", "scatter")
# Grid bins per pixel of the coarsest spectrum: the peak is found between bins.
OVERSAMPLE = 2
# How far past the reach a poor match looks for a better one, at the least.
BEYOND_KMS = 1000.0
# A match out there this many times the one in reach is the real one.
BETTER_BEYOND = 1.5
# The scatter this many times the errors' σ is more than they explain: it
# becomes the σ, and is said.
MORE_THAN_ERRORS = 3.0
#: The widest reach the descriptor takes, km/s.
REACH_MOST = 3000.0
#: The errors are drawn on each spectrum smoothed by a Gaussian of its lines'
#: σ over this (plan 59 S4): it barely widens them, and takes most noise out.
MODEL_SMOOTHING = 4.0


def run(request, workdir):
    """Reads every source, measures them against the first, and keeps the
    velocities and the correlations as products."""
    parameters = request.get("parameters") or {}
    count = len(request.get("inputs") or [])
    sources = [inputs.spectrum(request, workdir, index) for index in range(count)]
    xs, ys, sigmas = same_units(sources)
    found = radial_velocities(xs, ys, sigmas, reach=float(parameters.get("reach", 200.0)),
                              correction=parameters.get("correction", "auto"),
                              telluric=bool(parameters.get("telluric", True)),
                              draws=int(parameters.get("draws", 100)), sigmaFrom=parameters.get("sigmaFrom", "auto"),
                              seed=request.get("runID", ANALYSIS),
                              observations=[source.observation for source in sources])
    result = Result()
    for name, (value, sigma, unit) in measured(found, sources[0]).items():
        if value is not None:
            result.value(name, value, sigma, unit)
    order = sorted(range(found["count"]), key=lambda index: found["times"][index])
    result.add_series("velocities", [found["times"][i] for i in order], [found["rv"][i] for i in order])
    result.add_series("ccf", found["velocity"], found["ccfs"][-1])
    result.warn_all(found["warnings"], lambda code: remedies(code, parameters, request, found))

    def meta():
        return {"analysis": ANALYSIS, "version": VERSION, "run": request.get("runID", ""),
                "sources": [source.name for source in sources], "parameters": dict(parameters)}

    def write_table(path):
        import astropy.units as u
        import numpy
        from astropy.table import Table
        table = Table()
        table["epoch"] = numpy.arange(1, found["count"] + 1)
        table["name"] = [source.name for source in sources]
        table["date_obs"] = [source.observation.get("date_obs") or "" for source in sources]
        table["time"] = found["times"]
        table["velocity"] = numpy.asarray(found["rv"]) * u.km / u.s
        for column, key in (("sigma", "sigma"), ("sigma_errors", "sigma_errors"), ("sigma_stretches", "sigma_stretches")):
            table[column] = numpy.asarray([math.nan if s is None else s for s in found[key]]) * u.km / u.s
        table["correction"] = numpy.asarray(found["correction"]) * u.km / u.s
        table["frame"] = found["frame"]
        table["ccf_peak"] = found["peak"]
        table.meta.update(meta())
        table.meta["time_is"] = "MJD" if found["timed"] else "the epoch's place in the list"
        table.write(path, format="ascii.ecsv", overwrite=True)

    def write_ccfs(path):
        import astropy.units as u
        import numpy
        from astropy.table import Table
        table = Table()
        table["velocity"] = numpy.asarray(found["velocity"]) * u.km / u.s
        for index, ccf in enumerate(found["ccfs"], start=2):
            table[f"ccf_{index}"] = ccf
        table.meta.update(meta())
        table.write(path, format="ascii.ecsv", overwrite=True)

    run_id = request.get("runID", "run")
    result.product("table", inputs.write_product(workdir, run_id, "velocities", "ecsv", write_table))
    result.product("ccfs", inputs.write_product(workdir, run_id, "ccfs", "ecsv", write_ccfs))
    return result


def measured(found, source):
    """What ``radial_velocities`` found, by name, as ``(value, σ, unit)``:
    how many epochs, each one's velocity and its correlation's peak, the
    span — the values a run answers, and its code as Python prints."""
    values = {"epochs": (float(found["count"]), None, None)}
    for index, (rv, sigma) in enumerate(zip(found["rv"], found["sigma"]), start=1):
        values[f"rv_{index}"] = (rv, sigma, "km / s")
    for index, peak in enumerate(found["peak"], start=1):
        values[f"peak_{index}"] = (peak, None, None)
    for index, (errors, stretches) in enumerate(zip(found["sigma_errors"], found["sigma_stretches"]), start=1):
        # The first has none, being the reference; a short band, no stretches.
        if errors is not None:
            values[f"errorSigma_{index}"] = (errors, None, "km / s")
        if stretches is not None:
            values[f"stretchSigma_{index}"] = (stretches, None, "km / s")
    values["span"] = (found["span"], found["span_sigma"], "km / s")
    return values


def same_units(sources):
    """Each source's axis in Å and in one medium, ascending; its flux and σ
    in the first one's units. Air is put in vacuum when both are there, by
    the stack's step, once: done here again as well, an air spectrum among
    vacuum ones was moved twice, 83 km/s too far (plan 59 1.3)."""
    import astropy.units as u
    import numpy

    if len(sources) < 2:
        raise InvalidInput("sources", "A radial velocity takes 2 spectra or more: each is measured against the first.")
    for source in sources:
        if source.x_unit is None:
            raise InvalidInput("sources", f"{source.name} has no spectral unit: a velocity needs one.")
    first = sources[0]
    # Each continuum is divided out, so a flux's unit on one and not another changes nothing.
    xs, ys, sigmas = in_first_units(sources, one_flux=False)
    out_x, out_y, out_sigma = [], [], []
    for x, y, sigma in zip(xs, ys, sigmas):
        try:
            angstrom = (numpy.asarray(x) * first.x_unit).to_value(u.AA, equivalencies=u.spectral())
        except u.UnitConversionError:
            raise InvalidInput("sources", f"{first.name}'s axis ({first.x_unit}) is not a wavelength, frequency or "
                                          f"energy: a velocity needs one.")
        order = numpy.argsort(angstrom, kind="stable")
        out_x.append(angstrom[order])
        out_y.append(y[order])
        out_sigma.append(None if sigma is None else sigma[order])
    return out_x, out_y, out_sigma


# MARK: - What the person can do about a warning (plan 59 M3)

def remedies(code, parameters, request, found=None):
    """The changes that answer the warning ``code`` of this run. A peak at
    the edge widens the reach to take the best match in (``reach_needed``),
    else to twice the reach."""
    reach = float(parameters.get("reach", 200.0))
    if code == "peakAtEdge" and reach < REACH_MOST:
        needed = (found or {}).get("reach_needed")
        wider = min(needed if needed and needed > reach else 2.0 * reach, REACH_MOST)
        return [remedy("widenReach", f"Widen to {wider:g} km/s and run again", args={"reach": wider},
                       set={"reach": wider}, run=True)]
    if code == "weakPeak" and request.get("band"):
        return [remedy("useWholeSpectrum", "Use the whole spectrum", band="whole")]
    return []


# MARK: - The velocities, on arrays

def radial_velocities(xs, ys, sigmas, reach=200.0, correction="auto", telluric=True, draws=100, sigmaFrom="auto", seed="", observations=None):
    """Each spectrum's velocity against the first, ``xs`` in Å, by weighted
    cross-correlation on a logarithmic grid; see the module's words.
    ``sigmaFrom``: ``auto``, the scatter between stretches when it is well
    beyond the errors', else the errors'; ``errors``; ``scatter``, between
    stretches whenever there are enough (plan 59 1.4)."""
    import numpy

    if sigmaFrom not in SIGMA_FROM:
        raise InvalidInput("sigmaFrom", f"σ comes from auto, errors or scatter, not {sigmaFrom}.")
    count = len(xs)
    if count < 2:
        raise InvalidInput("sources", "A radial velocity takes 2 spectra or more: each is measured against the first.")
    if correction not in CORRECTIONS:
        raise InvalidInput("correction", f"The correction is automatic or none, not {correction}.")
    if not reach > 0:
        raise InvalidInput("reach", "The reach is a velocity above 0.")
    observations = list(observations) if observations else [{} for _ in xs]
    warnings = []
    media = {observation.get("medium", "unknown") for observation in observations}
    if "unknown" in media and len(media) > 1:
        warnings.append(("mediumUnknown", "Some spectra do not say whether they are in air or vacuum, and others do: "
                                          "their velocities may be off by 83 km/s.", {}))

    lower = max(float(numpy.min(x)) for x in xs)
    upper = min(float(numpy.max(x)) for x in xs)
    if not lower < upper:
        raise InvalidInput("sources", "The spectra share no stretch of the axis: there is nothing to correlate.")
    pixels = [_pixel(x, lower, upper) for x in xs]
    step = max(pixels) / OVERSAMPLE
    grid = numpy.arange(math.log(lower), math.log(upper), step)
    if len(grid) < FEWEST_BINS:
        raise InvalidInput("sources", "The spectra share too few points to correlate.")
    keep = _clear_of_telluric(numpy.exp(grid)) if telluric else numpy.ones(len(grid), dtype=bool)
    if keep.sum() < FEWEST_BINS:
        raise InvalidInput("telluric", "Telluric bands cover this stretch: turn Leave out telluric bands off, or choose another.")
    onto = [OnGrid(x, sigma, grid, step, pixel, keep) for x, sigma, pixel in zip(xs, sigmas, pixels)]
    # A cosmic ray is left out once, of the spectrum and so of every draw on it.
    ys = [place.without_spikes(y) for place, y in zip(onto, ys)]
    prepared = [place(y) for place, y in zip(onto, ys)]

    span = int(math.ceil(math.log1p(reach / C_KMS) / step))
    span = max(min(span, len(grid) // 2 - 1), VERTEX + 1)
    lags = numpy.arange(-span, span + 1)
    velocity = C_KMS * numpy.expm1(lags * step)
    with_errors = all(item[2] is not None for item in prepared)
    if not with_errors:
        warnings.append(("noErrorColumn", "A spectrum has no error column: each σ comes from the shape of its "
                                          "correlation.", {}))
    rng = seeded_rng(seed)

    corrections, frames_in, missing = [], [], []
    for index, observation in enumerate(observations):
        value, frame = frames.correction(observation, correction)
        if value is None:
            missing.append(index + 1)
            value, frame = 0.0, frames.OBSERVED
        corrections.append(value)
        frames_in.append(frame)
    for index in missing:
        warnings.append(("notCorrected", f"Spectrum {index} has no barycentric correction: its time, position or "
                                         f"observatory is not known.", {"spectrum": index}))
    if len({frame for frame in frames_in if frame != frames.OBSERVED}) > 1:
        warnings.append(("mixedFrames", "The spectra are in different frames: heliocentric and barycentric differ by "
                                        "up to 13 m/s.", {}))

    rv, sigma_rv, peaks, ccfs = [0.0], [None], [1.0], []
    reach_needed = 0.0
    sigma_errors, sigma_stretches = [None], [None]
    reference = prepared[0]
    for index in range(1, count):
        target = prepared[index]
        curve = _correlation(reference[0], reference[1], target[0], target[1], lags)
        ccfs.append(curve)
        if not numpy.isfinite(curve).any():
            raise InvalidInput("sources", f"Spectrum {index + 1} shares no usable channels with the first.")
        top = int(numpy.nanargmax(curve))
        peak = float(curve[top])
        at_edge = top < VERTEX or top > len(lags) - 1 - VERTEX
        outside, beyond = None, None
        if at_edge or peak < WEAK_PEAK:
            outside, beyond = _beyond(reference, target, span, reach, step)
        if at_edge or (peak < WEAK_PEAK and _better(beyond, peak)):
            needed = _reach_needed(lags, curve, outside, beyond, span, step)
            reach_needed = max(reach_needed, needed)
            warnings.append(("peakAtEdge", f"The best match of Spectrum {index + 1} is at or beyond the edge of the reach: "
                                           f"widen it.", {"spectrum": index + 1, "reach": needed}))
        top = min(max(top, VERTEX), len(lags) - 1 - VERTEX)
        if peak < WEAK_PEAK:
            warnings.append(("weakPeak", f"Spectrum {index + 1} correlates weakly with the first (peak {peak:.2f}): "
                                         f"its velocity may mean little.", {"spectrum": index + 1, "peak": peak}))
        window = slice(top - VERTEX, top + VERTEX + 1)
        lag, curvature = _vertex(lags[window], curve[window])
        measured_kms = C_KMS * math.expm1(lag * step)
        if not numpy.isfinite(curve[window]).all():
            # No shape around the best bin to read a σ from.
            spread = None
        elif with_errors and draws > 0:
            # The peak's own width, in bins: a Gaussian peak of s bins is that of lines √2 narrower.
            width = _peak_width(peak, curvature, span)
            models = {i: _model(ys[i], width * step / math.sqrt(2) / pixels[i] / MODEL_SMOOTHING) for i in (0, index)}

            def again(i):
                # A draw of the errors on the spectrum's own pixels, made ready as the data were (plan 59 S4).
                y = models[i]
                return onto[i](y + rng.standard_normal(len(y)) * sigmas[i])
            spread = _drawn_spread(lambda: again(0), lambda: again(index), int(lags[top]),
                                   max(VERTEX + 1, int(math.ceil(width))), draws)
        else:
            spread = _shape_spread(peak, curvature, _shared(reference[1], target[1], int(lags[top])) / OVERSAMPLE)
        errors_kms = None if spread is None else spread * step * C_KMS
        scatter = _stretch_spread(reference, target, int(lags[top]), step)
        stretches_kms = None if scatter is None else scatter * step * C_KMS
        beyond_errors = stretches_kms is not None and (errors_kms is None or stretches_kms > MORE_THAN_ERRORS * errors_kms)
        use_scatter = stretches_kms is not None and (sigmaFrom == "scatter" or (sigmaFrom == "auto" and beyond_errors))
        sigma_kms = stretches_kms if use_scatter else errors_kms
        if use_scatter and sigmaFrom == "auto":
            warnings.append(("scatterAcrossSpectrum",
                             f"The velocity of Spectrum {index + 1} differs across the spectrum by more than its errors allow: "
                             f"its σ is from that scatter, {stretches_kms:.3g} km/s, not the errors' {errors_kms or 0:.3g}.",
                             {"spectrum": index + 1, "scatter": stretches_kms, "errors": errors_kms or 0.0}))
        if sigma_kms is None:
            warnings.append(("noSigma", f"rv_{index + 1} has no usable σ: its correlation's peak is not one a σ can be "
                                        f"read from.", {"name": f"rv_{index + 1}"}))
        sigma_errors.append(errors_kms)
        sigma_stretches.append(stretches_kms)
        # Exact Doppler ratio: (1 + v_meas/c) * (1 + b_i/c) / (1 + b_0/c) - 1,
        # so equal barycentric corrections b_i == b_0 cancel identically.
        rv.append(C_KMS * ((1.0 + measured_kms / C_KMS) * (1.0 + corrections[index] / C_KMS)
                           / (1.0 + corrections[0] / C_KMS) - 1.0))
        sigma_rv.append(sigma_kms)
        peaks.append(peak)

    highest, lowest = int(numpy.argmax(rv)), int(numpy.argmin(rv))
    span_sigma = _span_sigma(sigma_rv, highest, lowest)
    times = [_time(observation) for observation in observations]
    timed = all(time is not None for time in times)
    return {"count": count, "rv": rv, "sigma": sigma_rv, "sigma_errors": sigma_errors, "sigma_stretches": sigma_stretches,
            "peak": peaks, "span": float(rv[highest] - rv[lowest]),
            "span_sigma": span_sigma, "correction": corrections, "frame": frames_in,
            "times": times if timed else [float(i) for i in range(1, count + 1)], "timed": timed,
            "velocity": velocity, "ccfs": ccfs, "lower": lower, "upper": upper, "warnings": warnings,
            "reach_needed": reach_needed or None}


def _beyond(reference, target, span, reach, step):
    """The lags past the reach, out to where a poor match is looked for, and
    the correlation at each: the same number of them either side."""
    import numpy

    n = len(reference[0])
    farthest = min(int(math.ceil(math.log1p(max(BEYOND_KMS, 3 * reach) / C_KMS) / step)), n // 2 - 1)
    outside = numpy.concatenate([numpy.arange(-farthest, -span), numpy.arange(span + 1, farthest + 1)])
    return outside, _correlation(reference[0], reference[1], target[0], target[1], outside)


def _better(beyond, peak):
    """Whether a far better match lies past the reach: asked only of a poor
    one, since a velocity out of reach leaves only noise inside it."""
    import numpy

    return bool(numpy.isfinite(beyond).any() and float(numpy.nanmax(beyond)) > max(WEAK_PEAK, BETTER_BEYOND * peak))


def _reach_needed(lags, curve, outside, beyond, span, step):
    """The reach that takes in the best match past the edge, in whole km/s:
    1.5 times its velocity, and at least twice the window searched — under a
    few bins the search keeps its fewest, wider than the reach asked, so
    twice the reach searched the same window again (seen live, 2026-11-12) —
    at most ``REACH_MOST``."""
    import numpy

    searched = C_KMS * math.expm1(span * step)
    below = len(outside) // 2
    every = numpy.concatenate([outside[:below], lags, outside[below:]])
    values = numpy.concatenate([beyond[:below], curve, beyond[below:]])
    best = abs(C_KMS * math.expm1(float(every[int(numpy.nanargmax(values))]) * step)) if numpy.isfinite(values).any() else 0.0
    return float(min(REACH_MOST, math.ceil(max(2.0 * searched, 1.5 * best))))


def _peak_width(peak, curvature, most):
    """The correlation peak's width in bins, from its height and second
    derivative; never past the reach searched (``most``): a top that is
    nearly flat would ask the draws for lags longer than the spectra."""
    if not (curvature < 0 and peak > 0):
        return 0.0
    return min(math.sqrt(-peak / curvature), float(most))


def _span_sigma(sigma_rv, highest, lowest):
    """The σ of the span, the two extremes' in quadrature; the first's is 0,
    being the reference. None when an extreme has no σ, or both are one
    epoch: never an exactness that was not measured."""
    if highest == lowest:
        return None
    ends = [0.0 if index == 0 else sigma_rv[index] for index in (highest, lowest)]
    return None if None in ends else math.hypot(*ends)


def _shared(wa, wb, lag):
    """How many channels two spectra share at ``lag``."""
    left, right = _aligned(len(wa), lag)
    return int(((wa[left] > 0) & (wb[right] > 0)).sum())


def _drawn_spread(draw_reference, draw_target, top, search, draws):
    """The spread, in bins, of the peak over draws of both spectra's
    per-channel errors: what the errors allow (the person's rule: σ comes
    from the error array). Plan 59 S4, three faults found against the truth:
    each draw is made on each spectrum's own pixels, and made ready as the
    data were (``draw_reference``, ``draw_target``) — drawn bin by bin on the
    oversampled grid, the noise was too little, and the claimed σ ran 0.7 of
    the truth at high S/N; each draw finds its own peak within ``search``
    bins of ``top``, as the measurement does in its reach — held to the
    data's five bins, a draw's peak at S/N 10 fell outside them; and the
    draws are made on a model (``_model``), not on the data. None when no
    draw could be made."""
    import numpy

    near = numpy.arange(top - search, top + search + 1)
    # The peak is some search / 3 bins at its half: looked at every so many, then each beside the best.
    stride = max(1, search // 3)
    found = []
    for _ in range(draws):
        try:
            a, wa, _ = draw_reference()
            b, wb, _ = draw_target()
        except InvalidInput:
            continue
        values = numpy.full(len(near), numpy.nan)
        values[::stride] = _correlation(a, wa, b, wb, near[::stride])
        if not numpy.isfinite(values).any():
            continue
        best = int(numpy.nanargmax(values))
        for reach in (stride - 1, VERTEX):
            beside = numpy.arange(max(best - reach, 0), min(best + reach, len(near) - 1) + 1)
            beside = beside[numpy.isnan(values[beside])]
            values[beside] = _correlation(a, wa, b, wb, near[beside])
            best = min(max(int(numpy.nanargmax(values)), VERTEX), len(near) - 1 - VERTEX)
        window = slice(best - VERTEX, best + VERTEX + 1)
        if numpy.isfinite(values[window]).all():
            found.append(_vertex(near[window], values[window])[0])
    return float(numpy.std(found, ddof=1)) if len(found) > 1 else None


def _model(y, width):
    """The spectrum ``y`` with most of its noise taken out, for the errors to
    be drawn on (plan 59 S4): drawn on the data themselves, the noise is in
    twice, the data's and the draw's, and the part of the correlation that
    is noise against noise came in three times where a measurement has it
    once — the claimed σ ran 1.5 times the truth at S/N 20 to 50. Smoothed by
    a Gaussian of ``width`` pixels, a fraction of its lines' σ: the lines
    barely widen, and what noise is left hardly correlates. A gap stays a
    gap."""
    import numpy
    from scipy.ndimage import gaussian_filter1d

    y = numpy.asarray(y, dtype=float)
    finite = numpy.isfinite(y)
    if not width > 0 or finite.sum() < 2:
        return y
    index = numpy.arange(len(y))
    filled = numpy.where(finite, y, numpy.interp(index, index[finite], y[finite]))
    return numpy.where(finite, gaussian_filter1d(filled, width, mode="nearest"), numpy.nan)


def _shape_spread(peak, curvature, bins):
    """The peak's σ, in bins, from the correlation's own shape, for spectra
    without errors (Zucker 2003): σ² = −[N (C″/C) C²/(1 − C²)]⁻¹. None when
    the peak is not one a σ can be read from — never 0 (plan 59 S7)."""
    if not 0 < peak < 1 or curvature >= 0 or bins <= 0:
        return None
    return math.sqrt(-1.0 / (bins * (curvature / peak) * (peak ** 2 / (1 - peak ** 2))))


# MARK: - Its known answer

# A spectrum of lines, moved by 12.34 km/s: the velocity comes back.
@case("spec_radial_velocity", ["numpy", "scipy", "astropy"], {"rv": 12.34}, rel=2e-3)
def _known_answer():
    import numpy

    centres = numpy.linspace(6510.0, 6610.0, 21)

    def spectrum(x):
        return 1.0 - sum(0.5 * numpy.exp(-0.5 * ((x - c) / 0.4) ** 2) for c in centres)

    x = numpy.linspace(6500.0, 6620.0, 4801)
    shifted = spectrum(x / (1 + 12.34 / C_KMS))
    found = radial_velocities([x, x], [spectrum(x), shifted], [None, None], draws=0, correction="none", seed="known")
    return {"rv": found["rv"][1]}
