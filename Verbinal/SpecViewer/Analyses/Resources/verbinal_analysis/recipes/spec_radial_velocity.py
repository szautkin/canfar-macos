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

Each σ comes from Monte Carlo draws of the per-channel errors — from the
shape of the correlation when there are none, and it says so — unless the
velocity differs between stretches of the spectrum by well more than those
explain; then it is that scatter, and it says so (the person's rule: report
which, and prefer the conservative one). Photon noise alone says ±0.7 m/s
for two epochs of Betelgeuse whose stretches differ by 480 m/s. Both are
given. A stretch holds fewer lines than the whole, so its scatter runs above
the errors even with noise alone: hence "well more".
"""

import hashlib
import math

from .. import inputs
from ..envelope import InvalidInput, Result
from ..known_answers import case
from .spec_stack_epochs import same_units as in_first_units

ANALYSIS = "spec_radial_velocity"
VERSION = "1.0.0"
NEEDS = ["numpy", "scipy", "astropy"]

CORRECTIONS = ("auto", "none")
C_KMS = 299792.458
# Grid bins per pixel of the coarsest spectrum: the peak is found between bins.
OVERSAMPLE = 2
# The moving mean taken off as the continuum, wider than any line.
CONTINUUM_KMS = 500.0
# Further than this from a pixel of its own, in pixels, a bin is a gap.
GAP_PIXELS = 3.0
# Channels this many median deviations out are spikes (cosmic rays).
SPIKE = 20.0
# No channel counts for more than this many of the median one.
WEIGHT_CAP = 10.0
FEWEST_BINS = 32
# Below this, the correlation found little in common.
WEAK_PEAK = 0.3
# Bins each side of the peak its vertex is found from, and drawn around.
VERTEX = 2
# How far past the reach a poor match looks for a better one, at the least.
BEYOND_KMS = 1000.0
# A match out there this many times the one in reach is the real one.
BETTER_BEYOND = 1.5
# The spectrum is cut in this many stretches, each of at least so many bins;
# with fewer usable than the least, there is no scatter to speak of.
STRETCHES = 8
STRETCH_BINS = 200
FEWEST_STRETCHES = 4
# How far from the whole spectrum's peak a stretch's is looked for.
STRETCH_SEARCH_KMS = 20.0
# The scatter this many times the errors' σ is more than they explain: it
# becomes the σ, and is said.
MORE_THAN_ERRORS = 3.0
# In Å, where the atmosphere absorbs: O2 γ, B and A, and water.
TELLURIC = ((6270.0, 6340.0), (6860.0, 6960.0), (7150.0, 7350.0), (7590.0, 7720.0), (8120.0, 8350.0),
            (8950.0, 9850.0), (11000.0, 11600.0), (13400.0, 15000.0), (18000.0, 19500.0))
# A corrected axis moves them by up to the Earth's speed: widened by it.
TELLURIC_MARGIN_KMS = 32.0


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
                              draws=int(parameters.get("draws", 100)), seed=request.get("runID", ANALYSIS),
                              observations=[source.observation for source in sources])
    result = Result()
    for name, (value, sigma, unit) in measured(found, sources[0]).items():
        if value is not None:
            result.value(name, value, sigma, unit)
    order = sorted(range(found["count"]), key=lambda index: found["times"][index])
    result.add_series("velocities", [found["times"][i] for i in order], [found["rv"][i] for i in order])
    result.add_series("ccf", found["velocity"], found["ccfs"][-1])
    for code, text, args in found["warnings"]:
        result.warn(code, text, args)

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
    in the first one's units. Air is put in vacuum when both are there."""
    import astropy.units as u
    import numpy

    first = sources[0]
    if first.x_unit is None:
        raise InvalidInput("sources", f"{first.name} has no spectral unit: a velocity needs one.")
    xs, ys, sigmas = in_first_units(sources)
    media = {source.medium for source in sources}
    both = "air" in media and "vacuum" in media
    out_x, out_y, out_sigma = [], [], []
    for source, x, y, sigma in zip(sources, xs, ys, sigmas):
        angstrom = (numpy.asarray(x) * first.x_unit).to_value(u.AA, equivalencies=u.spectral())
        if both and source.medium == "air":
            angstrom = _air_to_vacuum(angstrom)
        order = numpy.argsort(angstrom, kind="stable")
        out_x.append(angstrom[order])
        out_y.append(y[order])
        out_sigma.append(None if sigma is None else sigma[order])
    return out_x, out_y, out_sigma


# MARK: - The velocities, on arrays

def radial_velocities(xs, ys, sigmas, reach=200.0, correction="auto", telluric=True, draws=100, seed="", observations=None):
    """Each spectrum's velocity against the first, ``xs`` in Å, by weighted
    cross-correlation on a logarithmic grid; see the module's words."""
    import numpy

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
    prepared = [_prepared(x, y, sigma, grid, step, pixel, keep) for x, y, sigma, pixel in zip(xs, ys, sigmas, pixels)]

    span = int(math.ceil(math.log1p(reach / C_KMS) / step))
    span = max(min(span, len(grid) // 2 - 1), VERTEX + 1)
    lags = numpy.arange(-span, span + 1)
    velocity = C_KMS * numpy.expm1(lags * step)
    with_errors = all(item[2] is not None for item in prepared)
    if not with_errors:
        warnings.append(("noErrorColumn", "A spectrum has no error column: each σ comes from the shape of its "
                                          "correlation.", {}))
    rng = numpy.random.default_rng(int(hashlib.sha256(str(seed).encode()).hexdigest()[:16], 16))

    corrections, frames, missing = [], [], []
    for index, observation in enumerate(observations):
        value, frame = _correction(observation, correction)
        if value is None:
            missing.append(index + 1)
            value, frame = 0.0, "as observed"
        corrections.append(value)
        frames.append(frame)
    for index in missing:
        warnings.append(("notCorrected", f"Spectrum {index} has no barycentric correction: its time, position or "
                                         f"observatory is not known.", {"spectrum": index}))
    if len({frame for frame in frames if frame != "as observed"}) > 1:
        warnings.append(("mixedFrames", "The spectra are in different frames: heliocentric and barycentric differ by "
                                        "up to 13 m/s.", {}))

    rv, sigma_rv, peaks, ccfs = [0.0], [None], [1.0], []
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
        if at_edge or (peak < WEAK_PEAK and _better_beyond(reference, target, span, peak, reach, step)):
            warnings.append(("peakAtEdge", f"Spectrum {index + 1}'s best match is at or beyond the edge of the reach: "
                                           f"widen it.", {"spectrum": index + 1}))
        top = min(max(top, VERTEX), len(lags) - 1 - VERTEX)
        if peak < WEAK_PEAK:
            warnings.append(("weakPeak", f"Spectrum {index + 1} correlates weakly with the first (peak {peak:.2f}): "
                                         f"its velocity may mean little.", {"spectrum": index + 1, "peak": peak}))
        window = slice(top - VERTEX, top + VERTEX + 1)
        lag, curvature = _vertex(lags[window], curve[window])
        measured_kms = C_KMS * math.expm1(lag * step)
        if with_errors and draws > 0:
            spread = _drawn_spread(reference, target, int(lags[top]), draws, rng)
        else:
            spread = _shape_spread(peak, curvature, _shared(reference[1], target[1], int(lags[top])) / OVERSAMPLE)
        errors_kms = spread * step * C_KMS
        scatter = _stretch_spread(reference, target, int(lags[top]), step)
        stretches_kms = None if scatter is None else scatter * step * C_KMS
        beyond_errors = stretches_kms is not None and stretches_kms > MORE_THAN_ERRORS * errors_kms
        sigma_kms = stretches_kms if beyond_errors else errors_kms
        if beyond_errors:
            warnings.append(("scatterAcrossSpectrum",
                             f"Spectrum {index + 1}'s velocity differs across the spectrum by more than its errors allow: "
                             f"its σ is from that scatter, {stretches_kms:.3g} km/s, not the errors' {errors_kms:.3g}.",
                             {"spectrum": index + 1, "scatter": stretches_kms, "errors": errors_kms}))
        sigma_errors.append(errors_kms)
        sigma_stretches.append(stretches_kms)
        # Velocities add to first order: v + c + v c / speed of light.
        rv.append(measured_kms + corrections[index] - corrections[0] + measured_kms * corrections[index] / C_KMS)
        sigma_rv.append(sigma_kms)
        peaks.append(peak)

    highest, lowest = int(numpy.argmax(rv)), int(numpy.argmin(rv))
    span_sigma = math.hypot(sigma_rv[highest] or 0.0, sigma_rv[lowest] or 0.0)
    times = [_time(observation) for observation in observations]
    timed = all(time is not None for time in times)
    return {"count": count, "rv": rv, "sigma": sigma_rv, "sigma_errors": sigma_errors, "sigma_stretches": sigma_stretches,
            "peak": peaks, "span": float(rv[highest] - rv[lowest]),
            "span_sigma": span_sigma, "correction": corrections, "frame": frames,
            "times": times if timed else [float(i) for i in range(1, count + 1)], "timed": timed,
            "velocity": velocity, "ccfs": ccfs, "lower": lower, "upper": upper, "warnings": warnings}


def _pixel(x, lower, upper):
    """A spectrum's typical pixel, in ln λ, over the stretch shared: order
    overlaps repeat a wavelength, so only true steps count."""
    import numpy

    inside = numpy.log(x[(x >= lower) & (x <= upper)])
    steps = numpy.diff(inside)
    steps = steps[steps > 0]
    if len(steps) == 0:
        raise InvalidInput("sources", "A spectrum has too few points in the stretch they share.")
    return float(numpy.median(steps))


def _clear_of_telluric(angstrom):
    """Which bins are clear of the atmosphere's bands."""
    import numpy

    clear = numpy.ones(len(angstrom), dtype=bool)
    margin = TELLURIC_MARGIN_KMS / C_KMS
    for low, high in TELLURIC:
        clear &= (angstrom < low * (1 - margin)) | (angstrom > high * (1 + margin))
    return clear


def _air_to_vacuum(angstrom):
    """Air wavelengths in vacuum (Morton 2000; its index at the air
    wavelength, within 1e-9 of the vacuum one's)."""
    s2 = (1e4 / angstrom) ** 2
    return angstrom * (1 + 8.34254e-5 + 2.406147e-2 / (130 - s2) + 1.5998e-4 / (38.9 - s2))


def _prepared(x, y, sigma, grid, step, pixel, keep):
    """One spectrum on the grid, its continuum taken off and scaled to it:
    (values, each bin's weight, each bin's σ or None)."""
    import numpy
    from scipy.ndimage import uniform_filter1d

    ln_x = numpy.log(x)
    flux = numpy.interp(grid, ln_x, y)
    right = numpy.clip(numpy.searchsorted(ln_x, grid), 1, len(ln_x) - 1)
    near = numpy.minimum(numpy.abs(grid - ln_x[right - 1]), numpy.abs(ln_x[right] - grid)) <= GAP_PIXELS * pixel
    valid = near & keep & numpy.isfinite(flux)
    if valid.sum() < FEWEST_BINS:
        raise InvalidInput("sources", "A spectrum has too few usable points in the stretch they share.")
    width = max(int(round(math.log1p(CONTINUUM_KMS / C_KMS) / step)) | 1, 5)
    share = uniform_filter1d(valid.astype(float), width, mode="nearest")
    level = uniform_filter1d(numpy.where(valid, flux, 0.0), width, mode="nearest") / numpy.maximum(share, 1e-9)
    scale = float(numpy.median(numpy.abs(level[valid])))
    if not scale > 0:
        raise InvalidInput("sources", "A spectrum has no continuum to measure against.")
    values = numpy.where(valid, (flux - level) / scale, 0.0)
    deviation = float(numpy.median(numpy.abs(values[valid])))
    if deviation > 0:
        valid &= numpy.abs(values) <= SPIKE * deviation
        values = numpy.where(valid, values, 0.0)
    if sigma is None:
        return values, valid.astype(float), None
    noise = numpy.interp(grid, ln_x, sigma) / scale
    usable = valid & (noise > 0)
    typical = float(numpy.median(noise[usable]))
    weights = numpy.where(usable, numpy.minimum((typical / numpy.where(noise > 0, noise, typical)) ** 2, WEIGHT_CAP), 0.0)
    return numpy.where(usable, values, 0.0), weights, numpy.where(usable, noise, 0.0)


def _aligned(n, lag):
    """The slices of two arrays of ``n`` that line up at ``lag``."""
    return (slice(0, n - lag), slice(lag, n)) if lag >= 0 else (slice(-lag, n), slice(0, n + lag))


def _correlation(a, wa, b, wb, lags):
    """The weighted correlation of ``b`` shifted by each lag against ``a``:
    1 for the same shape; NaN where they share no channels."""
    import numpy

    curve = numpy.full(len(lags), numpy.nan)
    for index, lag in enumerate(lags):
        left, right = _aligned(len(a), int(lag))
        w = wa[left] * wb[right]
        total = w.sum()
        if total <= 0:
            continue
        da = a[left] - (w * a[left]).sum() / total
        db = b[right] - (w * b[right]).sum() / total
        denominator = math.sqrt((w * da * da).sum() * (w * db * db).sum())
        if denominator > 0:
            curve[index] = (w * da * db).sum() / denominator
    return curve


def _stretch_spread(reference, target, top, step):
    """The σ, in bins, of the mean of the velocities found in separate
    stretches of the spectrum: what the spectrum itself says of the
    velocity's uncertainty — lines formed at different depths, a wavelength
    scale's drift — which per-channel errors cannot. None with too few
    stretches that show a peak of their own."""
    import numpy

    a, wa, _ = reference
    b, wb, _ = target
    n = len(a)
    left, right = _aligned(n, top)
    shared = numpy.flatnonzero((wa[left] > 0) & (wb[right] > 0)) + (left.start or 0)
    count = min(STRETCHES, len(shared) // STRETCH_BINS)
    if count < FEWEST_STRETCHES:
        return None
    search = max(int(math.ceil(math.log1p(STRETCH_SEARCH_KMS / C_KMS) / step)), VERTEX + 1)
    lags = numpy.arange(top - search, top + search + 1)
    margin = abs(top) + search
    found = []
    for piece in numpy.array_split(shared, count):
        low, high = int(piece[0]), int(piece[-1]) + 1
        start, end = max(low - margin, 0), min(high + margin, n)
        only = numpy.zeros(end - start)
        only[low - start:high - start] = wa[low:high]
        curve = _correlation(a[start:end], only, b[start:end], wb[start:end], lags)
        if not numpy.isfinite(curve).any():
            continue
        best = int(numpy.nanargmax(curve))
        if best < VERTEX or best > len(lags) - 1 - VERTEX or curve[best] < WEAK_PEAK:
            continue
        window = slice(best - VERTEX, best + VERTEX + 1)
        found.append(_vertex(lags[window], curve[window])[0])
    if len(found) < FEWEST_STRETCHES:
        return None
    return float(numpy.std(found, ddof=1) / math.sqrt(len(found)))


def _better_beyond(reference, target, span, peak, reach, step):
    """Whether a far better match lies past the reach: asked only of a poor
    one, since a velocity out of reach leaves only noise inside it."""
    import numpy

    n = len(reference[0])
    farthest = min(int(math.ceil(math.log1p(max(BEYOND_KMS, 3 * reach) / C_KMS) / step)), n // 2 - 1)
    if farthest <= span:
        return False
    outside = numpy.concatenate([numpy.arange(-farthest, -span), numpy.arange(span + 1, farthest + 1)])
    curve = _correlation(reference[0], reference[1], target[0], target[1], outside)
    if not numpy.isfinite(curve).any():
        return False
    return float(numpy.nanmax(curve)) > max(WEAK_PEAK, BETTER_BEYOND * peak)


def _shared(wa, wb, lag):
    """How many channels two spectra share at ``lag``."""
    left, right = _aligned(len(wa), lag)
    return int(((wa[left] > 0) & (wb[right] > 0)).sum())


def _vertex(lags, values):
    """The peak between bins, from a parabola through them: (lag, its
    second derivative there)."""
    import numpy

    centre = float(lags[len(lags) // 2])
    a, b, _ = numpy.polyfit(lags - centre, values, 2)
    if a >= 0:
        return centre, 0.0
    return centre - b / (2 * a), 2 * a


def _drawn_spread(reference, target, top, draws, rng):
    """The spread, in bins, of the peak over draws of both spectra's
    per-channel errors: what the errors allow (the person's rule: σ comes
    from the error array)."""
    import numpy

    a, wa, sa = reference
    b, wb, sb = target
    n = len(a)
    window = numpy.arange(top - VERTEX, top + VERTEX + 1)
    aligned = [_aligned(n, int(lag)) for lag in window]
    found = []
    for _ in range(draws):
        da = (a + rng.standard_normal(n) * sa) * wa
        db = (b + rng.standard_normal(n) * sb) * wb
        values = numpy.array([float(numpy.dot(da[left], db[right])) for left, right in aligned])
        found.append(_vertex(window, values)[0])
    return float(numpy.std(found, ddof=1))


def _shape_spread(peak, curvature, bins):
    """The peak's σ, in bins, from the correlation's own shape, for spectra
    without errors (Zucker 2003): σ² = −[N (C″/C) C²/(1 − C²)]⁻¹."""
    if not 0 < peak < 1 or curvature >= 0 or bins <= 0:
        return 0.0
    return math.sqrt(-1.0 / (bins * (curvature / peak) * (peak ** 2 / (1 - peak ** 2))))


def _correction(observation, correction):
    """A spectrum's velocity correction to add, in km/s, and the frame it
    is then in: 0 for one already in a frame; None when it needs one that
    cannot be computed."""
    frame = observation.get("frame")
    if frame:
        return 0.0, str(frame)
    if correction == "none":
        return 0.0, "as observed"
    value = _barycentric(observation)
    return (None, None) if value is None else (value, "barycentric")


def _barycentric(observation):
    """astropy's barycentric correction at the exposure's middle, in km/s;
    None without its time, position and observatory. IERS's own bundled
    table: a session need not reach out, and it changes this by far less
    than a m/s."""
    time = _time(observation)
    needed = [observation.get(key) for key in ("ra", "dec", "latitude", "longitude")]
    if time is None or any(value is None for value in needed):
        return None
    import astropy.units as u
    from astropy.coordinates import EarthLocation, SkyCoord
    from astropy.time import Time
    from astropy.utils import iers

    ra, dec, latitude, longitude = needed
    middle = time + float(observation.get("exposure") or 0.0) / 2 / 86400
    place = EarthLocation.from_geodetic(longitude * u.deg, latitude * u.deg, float(observation.get("elevation") or 0.0) * u.m)
    with iers.conf.set_temp("auto_download", False), iers.conf.set_temp("auto_max_age", None), \
            iers.conf.set_temp("iers_degraded_accuracy", "ignore"):
        sky = SkyCoord(ra * u.deg, dec * u.deg, frame="icrs")
        value = sky.radial_velocity_correction(kind="barycentric", obstime=Time(middle, format="mjd", scale="utc"), location=place)
    return float(value.to_value(u.km / u.s))


def _time(observation):
    """When it was observed, as an MJD; None when only a day is known: the
    Earth's speed along a line of sight changes by 0.5 km/s in a day."""
    mjd = observation.get("mjd")
    if mjd is not None:
        return float(mjd)
    date = observation.get("date_obs")
    if date and "T" in str(date):
        from astropy.time import Time
        return float(Time(str(date), scale="utc").mjd)
    return None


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
