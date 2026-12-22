# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""What the correlating recipes share: a spectrum on a logarithmic grid,
where a shift in velocity is a shift in bins, its continuum taken off; the
weighted correlation; the peak between bins; and the scatter between
stretches of the spectrum.
"""

import math

from .envelope import InvalidInput
from .frames import air_to_vacuum  # noqa: F401  (one formula: the kit's, plan 59 Q4)

C_KMS = 299792.458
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
# The spectrum is cut in this many stretches, each of at least so many bins;
# with fewer usable than the least, there is no scatter to speak of.
STRETCHES = 8
STRETCH_BINS = 200
FEWEST_STRETCHES = 4
# How far from the whole spectrum's peak a stretch's is looked for.
STRETCH_SEARCH_KMS = 20.0
# Past this many lags the correlation's sums are taken by FFT: the same numbers, sooner.
FFT_LAGS = 256
# By FFT, a variance below this share of its sum of squares is rounding: the channels are flat.
FFT_FLAT = 1e-10
# In Å, where the atmosphere absorbs: O2 γ, B and A, and water.
TELLURIC = ((6270.0, 6340.0), (6860.0, 6960.0), (7150.0, 7350.0), (7590.0, 7720.0), (8120.0, 8350.0),
            (8950.0, 9850.0), (11000.0, 11600.0), (13400.0, 15000.0), (18000.0, 19500.0))
# A corrected axis moves them by up to the Earth's speed: widened by it.
TELLURIC_MARGIN_KMS = 32.0


def pixel_of(x, lower, upper):
    """A spectrum's typical pixel, in ln λ, over the stretch shared: order
    overlaps repeat a wavelength, so only true steps count."""
    import numpy

    _positive(x)
    inside = numpy.log(x[(x >= lower) & (x <= upper)])
    steps = numpy.diff(inside)
    steps = steps[steps > 0]
    if len(steps) == 0:
        raise InvalidInput("sources", "A spectrum has too few points in the stretch they share.")
    return float(numpy.median(steps))


def _positive(x):
    """A logarithmic grid takes wavelengths above 0."""
    import numpy

    if not numpy.all(numpy.asarray(x) > 0):
        raise InvalidInput("sources", "A spectrum's wavelengths are not all above 0.")


def clear_of_telluric(angstrom):
    """Which bins are clear of the atmosphere's bands."""
    import numpy

    clear = numpy.ones(len(angstrom), dtype=bool)
    margin = TELLURIC_MARGIN_KMS / C_KMS
    for low, high in TELLURIC:
        clear &= (angstrom < low * (1 - margin)) | (angstrom > high * (1 + margin))
    return clear


def prepared(x, y, sigma, grid, step, pixel, keep, continuum_kms=CONTINUUM_KMS, spike=SPIKE):
    """One spectrum on the grid, its continuum taken off and scaled to it:
    (values, each bin's weight, each bin's σ or None). ``continuum_kms`` is
    the moving mean's width, wider than any line to keep; ``spike``, how
    many median deviations out a bin is thrown away, None to keep them all —
    a strong emission line is the very thing a redshift is measured from."""
    import numpy
    from scipy.ndimage import uniform_filter1d

    _positive(x)
    if len(x) < 2:
        raise InvalidInput("sources", "A spectrum has too few points in the stretch they share.")
    ln_x = numpy.log(x)
    flux = numpy.interp(grid, ln_x, y)
    right = numpy.clip(numpy.searchsorted(ln_x, grid), 1, len(ln_x) - 1)
    near = numpy.minimum(numpy.abs(grid - ln_x[right - 1]), numpy.abs(ln_x[right] - grid)) <= GAP_PIXELS * pixel
    valid = near & keep & numpy.isfinite(flux)
    if valid.sum() < FEWEST_BINS:
        raise InvalidInput("sources", "A spectrum has too few usable points in the stretch they share.")
    width = max(int(round(math.log1p(continuum_kms / C_KMS) / step)) | 1, 5)
    share = uniform_filter1d(valid.astype(float), width, mode="nearest")
    level = uniform_filter1d(numpy.where(valid, flux, 0.0), width, mode="nearest") / numpy.maximum(share, 1e-9)
    scale = float(numpy.median(numpy.abs(level[valid])))
    if not scale > 0:
        raise InvalidInput("sources", "A spectrum has no continuum to measure against.")
    values = numpy.where(valid, (flux - level) / scale, 0.0)
    deviation = float(numpy.median(numpy.abs(values[valid])))
    if spike is not None and deviation > 0:
        valid &= numpy.abs(values) <= spike * deviation
        values = numpy.where(valid, values, 0.0)
        if valid.sum() < FEWEST_BINS:
            raise InvalidInput("sources", "A spectrum has too few usable points once its spikes are left out.")
    if sigma is None:
        return values, valid.astype(float), None
    noise = numpy.interp(grid, ln_x, sigma) / scale
    usable = valid & (noise > 0)
    if not usable.any():
        raise InvalidInput("sources", "A spectrum has no usable errors in the stretch they share.")
    typical = float(numpy.median(noise[usable]))
    weights = numpy.where(usable, numpy.minimum((typical / numpy.where(noise > 0, noise, typical)) ** 2, WEIGHT_CAP), 0.0)
    return numpy.where(usable, values, 0.0), weights, numpy.where(usable, noise, 0.0)


def aligned(n, lag):
    """The slices of two arrays of ``n`` that line up at ``lag``: empty at
    a lag as long as they are."""
    lag = max(-n, min(n, lag))
    return (slice(0, n - lag), slice(lag, n)) if lag >= 0 else (slice(-lag, n), slice(0, n + lag))


def correlation(a, wa, b, wb, lags):
    """The weighted correlation of ``b`` shifted by each lag against ``a``:
    1 for the same shape; NaN where they share no channels."""
    import numpy

    if len(lags) > FFT_LAGS:
        return _correlation_by_fft(a, wa, b, wb, lags)
    curve = numpy.full(len(lags), numpy.nan)
    for index, lag in enumerate(lags):
        left, right = aligned(len(a), int(lag))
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


def _correlation_by_fft(a, wa, b, wb, lags):
    """``correlation``, its sums over every lag taken at once: each is a
    cross-correlation of one spectrum's weights, or weighted values or
    squares, with the other's."""
    import numpy

    n = len(a)
    lags = numpy.asarray(lags).astype(int)
    curve = numpy.full(len(lags), numpy.nan)
    within = numpy.abs(lags) < n
    if not within.any():
        return curve
    wanted = lags[within]
    # Long enough that no lag wraps around.
    size = 1 << int(n + numpy.abs(wanted).max()).bit_length()

    def transforms(v, w):
        return [numpy.fft.rfft(term, size) for term in (w, w * v, w * v * v, (w > 0).astype(float))]

    first, second = transforms(a, wa), transforms(b, wb)

    def summed(p, q):
        return numpy.fft.irfft(numpy.conj(p) * q, size)[wanted % size]

    total = summed(first[0], second[0])
    sum_a, sum_b = summed(first[1], second[0]), summed(first[0], second[1])
    square_a, square_b = summed(first[2], second[0]), summed(first[0], second[2])
    # Which lags share a channel is a count: rounding cannot make one of none.
    shared = (summed(first[3], second[3]) > 0.5) & (total > 0)
    safe = numpy.where(shared, total, 1.0)
    variance_a = square_a - sum_a ** 2 / safe
    variance_b = square_b - sum_b ** 2 / safe
    covariance = summed(first[1], second[1]) - sum_a * sum_b / safe
    good = shared & (variance_a > FFT_FLAT * square_a) & (variance_b > FFT_FLAT * square_b)
    found = numpy.full(len(wanted), numpy.nan)
    found[good] = covariance[good] / numpy.sqrt(variance_a[good] * variance_b[good])
    curve[within] = found
    return curve


def vertex(lags, values):
    """The peak between bins, from a parabola through them: (lag, its
    second derivative there); the middle lag and 0 when they show none —
    a bin without a value, or a top outside them."""
    import numpy

    centre = float(lags[len(lags) // 2])
    if not numpy.isfinite(values).all():
        return centre, 0.0
    a, b, _ = numpy.polyfit(lags - centre, values, 2)
    if a >= 0 or not abs(b / (2 * a)) <= (lags[-1] - lags[0]) / 2:
        return centre, 0.0
    return centre - b / (2 * a), 2 * a


def stretch_spread(reference, target, top, step):
    """The σ, in bins, of the mean of the velocities found in separate
    stretches of the spectrum: what the spectrum itself says of the
    velocity's uncertainty — lines formed at different depths, a wavelength
    scale's drift — which per-channel errors cannot. None with too few
    stretches that show a peak of their own."""
    import numpy

    a, wa, _ = reference
    b, wb, _ = target
    n = len(a)
    left, right = aligned(n, top)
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
        curve = correlation(a[start:end], only, b[start:end], wb[start:end], lags)
        if not numpy.isfinite(curve).any():
            continue
        best = int(numpy.nanargmax(curve))
        if best < VERTEX or best > len(lags) - 1 - VERTEX or curve[best] < WEAK_PEAK:
            continue
        window = slice(best - VERTEX, best + VERTEX + 1)
        if not numpy.isfinite(curve[window]).all():
            continue
        found.append(vertex(lags[window], curve[window])[0])
    if len(found) < FEWEST_STRETCHES:
        return None
    return float(numpy.std(found, ddof=1) / math.sqrt(len(found)))
