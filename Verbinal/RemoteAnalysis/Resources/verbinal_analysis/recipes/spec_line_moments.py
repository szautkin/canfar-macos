# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Line moments: an emission line's integrated intensity, centroid and
dispersion over the window the band is, on a zero baseline (plan 66, P1) —
what a radio astronomer reports of a line, without assuming its shape. A
line over a continuum, or a normalized spectrum's, is measured with its
continuum: take the baseline or the continuum off first (Baseline, then run on
its Subtracted spectrum). When both ends of the window sit off zero on one
side, that is said (plan 68 T2).

Over the window's channels, with T the flux, x the axis and Δx each channel's
width — half the distance between its neighbours, at the ends to the one
neighbour:

- moment 0, the integrated intensity: Σ T Δx, in the flux unit times the
  axis's (K GHz; K km/s on a velocity axis, which the app says);
- moment 1, the centroid: Σ T x Δx / Σ T Δx;
- moment 2, the dispersion: √(Σ T (x − m1)² Δx / Σ T Δx); a Gaussian's FWHM
  is 2√(2 ln 2) of it, given beside;
- the peak, and where it is; how many channels; the S/N of moment 0.

With ``clip`` n above 0, moments 1 and 2 take only the channels whose flux is
above n times their σ, as is usual for a noisy line; moment 0 takes them all,
so it is not biased.

σ: each channel's from the file's errors, or ``rms`` when given (the scatter
of the line-free channels, which Baseline gives). The moments' σ follow by
first-order propagation:

    σ(m0)² = Σ σ² Δx²
    σ(m1)² = Σ σ² Δx² (x − m1)² / S²
    σ(m2)² = Σ σ² Δx² ((x − m1)² − m2²)² / (4 m2² S²)

with S = Σ T Δx over the channels used. With neither, the moments come
without σ, and that is said. With moment 0 within 3σ of nothing, moments 1
and 2 are not given: a centroid of noise is noise.

What σ covers (plan 68 T3): the channels' noise, taken as independent — not
the correlation between the channels of a smoothed or regridded product, and
never the calibration's. A baseline taken off moves every channel of the
window alike, by its own error; given how many channels it was fitted on
(``baselineChannels``, N_base, which Baseline gives), σ(m0) is widened by
√(1 + N/N_base), N the window's channels — exact for a baseline of order 0,
the usual estimate for others. σ(m1) and σ(m2) are not: such an offset moves
them at second order only, for a window symmetric about the line. The result
says which (``sigmaCovers``).
"""

import math

from .. import inputs
from ..envelope import InvalidInput, Result
from ..known_answers import case
from ..stats import FWHM_PER_SIGMA

ANALYSIS = "spec_line_moments"
VERSION = "1.2.0"
NEEDS = ["numpy", "astropy"]

#: Channels a window needs.
FEWEST_CHANNELS = 3
#: Moment 0 below this many σ: no line, and no centroid or dispersion.
DETECTED = 3.0
#: The first or last channel above this many σ: the window cuts the line.
CUT = 3.0
#: Both ends of the window this many σ of their median from zero, one side: not on zero.
OFF_ZERO = 3.0


def run(request, workdir):
    """Reads the source, cut to the window, and measures its moments."""
    parameters = request.get("parameters") or {}
    source = inputs.spectrum(request, workdir)
    rms = parameters.get("rms")
    channels = parameters.get("baselineChannels")
    found = line_moments(source.x, source.flux, source.sigma, clip=float(parameters.get("clip", 0.0)),
                         rms=float(rms) if rms is not None else None,
                         baselineChannels=int(channels) if channels is not None else None, unit=source.flux_said)
    result = Result()
    for name, (value, sigma, unit) in measured(found, source).items():
        if value is not None:
            result.value(name, value, sigma, unit)
    if found["sigma_covers"] is not None:
        result.text("sigmaCovers", found["sigma_covers"])
    result.add_series("flux", source.x, source.flux)
    result.add_series("used", found["x"], found["used_flux"])
    result.warn_all(found["warnings"])
    return result


def measured(found, source):
    """What ``line_moments`` found, by name, as ``(value, σ, unit)`` — the
    values a run answers, and its code as Python prints."""
    x_unit = source.x_said
    return {
        "m0": (found["m0"], found["m0_sigma"], source.line_flux_said),
        "m1": (found["m1"], found["m1_sigma"], x_unit),
        "m2": (found["m2"], found["m2_sigma"], x_unit),
        "fwhm": (found["fwhm"], found["fwhm_sigma"], x_unit),
        "peak": (found["peak"], found["peak_sigma"], source.flux_said),
        "peakAt": (found["peak_at"], None, x_unit),
        "snr": (found["snr"], None, None),
        "channels": (found["channels"], None, None),
        "channelsUsed": (found["channels_used"], None, None),
    }


# MARK: - The moments, on arrays

def channel_widths(x):
    """Each channel's width along ``x``: half the distance between its
    neighbours; at the ends, the distance to the one neighbour."""
    import numpy

    x = numpy.asarray(x, dtype=float)
    widths = numpy.empty_like(x)
    widths[1:-1] = (x[2:] - x[:-2]) / 2.0
    widths[0] = x[1] - x[0]
    widths[-1] = x[-1] - x[-2]
    return numpy.abs(widths)


def line_moments(x, y, sigma, clip=0.0, rms=None, baselineChannels=None, seed=None, unit=None):
    """The moments of ``y`` over ``x`` (see the module's words): a dict of
    each value and its σ (None without σ), the channels counted and used, the
    flux of the channels used (NaN elsewhere), what σ covers, and warnings as
    ``(code, text, args)``. ``unit``, the flux's, is said in a warning. It
    draws nothing at random: ``seed`` is taken, as every recipe's is, and
    unused."""
    import numpy

    x = numpy.asarray(x, dtype=float)
    y = numpy.asarray(y, dtype=float)
    keep = numpy.isfinite(x) & numpy.isfinite(y)
    if rms is not None:
        # The rms stands for every channel's σ: the file's errors are not read, nor channels dropped for them.
        sigma = None
    if sigma is not None:
        sigma = numpy.asarray(sigma, dtype=float)
        keep &= numpy.isfinite(sigma) & (sigma > 0)
    x, y = x[keep], y[keep]
    if sigma is not None:
        sigma = sigma[keep]
    if len(x) < FEWEST_CHANNELS:
        raise InvalidInput("band", f"The window holds {len(x)} channels; moments need at least {FEWEST_CHANNELS}.")
    if not (clip >= 0 and math.isfinite(clip)):
        raise InvalidInput("clip", "The clip is a number of σ, 0 or more.")
    if rms is not None and not (rms > 0 and math.isfinite(rms)):
        raise InvalidInput("rms", "The rms is a flux above 0.")
    if baselineChannels is not None and not baselineChannels >= 2:
        raise InvalidInput("baselineChannels", "The baseline's channels are how many it was fitted on: 2 or more.")
    order = numpy.argsort(x, kind="stable")
    x, y = x[order], y[order]
    warnings = []
    if rms is not None:
        sigma = numpy.full_like(y, rms)
    elif sigma is not None:
        sigma = sigma[order]
    else:
        warnings.append(("noErrorColumn", "The spectrum has no error column and no rms was given: the moments come "
                                          "without σ. Give the channel rms.", {}))
    dx = channel_widths(x)

    m0 = float(numpy.sum(y * dx))
    m0_sigma = float(numpy.sqrt(numpy.sum((sigma * dx) ** 2))) if sigma is not None else None
    sigma_covers = None
    if m0_sigma is not None:
        if baselineChannels is not None:
            # The baseline's error, alike in every channel of the window: Var = σ²ΣΔx² (1 + N/N_base).
            m0_sigma *= math.sqrt(1.0 + len(x) / baselineChannels)
            # A fixed sentence, which the app says in the person's language; the count is the run's parameter.
            sigma_covers = "the channels' noise and the baseline's"
        else:
            sigma_covers = "the channels' noise alone"

    used = numpy.ones_like(y, dtype=bool)
    if clip > 0 and sigma is not None:
        used = y > clip * sigma
    elif clip > 0:
        warnings.append(("clipWithoutSigma", "The clip needs each channel's σ: every channel is used.", {}))
    channels_used = int(numpy.count_nonzero(used))

    peak_index = int(numpy.argmax(y))
    found = {
        "m0": m0, "m0_sigma": m0_sigma,
        "m1": None, "m1_sigma": None, "m2": None, "m2_sigma": None, "fwhm": None, "fwhm_sigma": None,
        "peak": float(y[peak_index]), "peak_sigma": float(sigma[peak_index]) if sigma is not None else None,
        "peak_at": float(x[peak_index]),
        "snr": abs(m0) / m0_sigma if m0_sigma else None,
        "channels": int(len(x)), "channels_used": channels_used, "x": x,
        "used_flux": numpy.where(used, y, numpy.nan),
        "sigma_covers": sigma_covers,
        "warnings": warnings,
    }

    if sigma is not None:
        level = off_zero(y, sigma)
        if level is not None:
            # A continuum under the window, not a cut line: said once, as what helps (plan 68 T2).
            shown = f"{level:.3g}" + (f" {unit}" if unit else "")
            warnings.append(("notOnZero", f"The window's ends are at about {shown}, not at zero: the moments are of a "
                                          "line on a zero baseline. Take the baseline or the continuum off first "
                                          "(Baseline; then run on its Subtracted spectrum).",
                             {"level": level, "unit": unit or ""}))
        elif y[0] > CUT * sigma[0] or y[-1] > CUT * sigma[-1]:
            warnings.append(("lineCut", "The window's first or last channel is above 3σ: the window cuts the line, "
                                        "and the moments miss its wing. Widen the band.", {}))
        if m0_sigma and abs(m0) < DETECTED * m0_sigma:
            warnings.append(("notDetected", f"Moment 0 is {abs(m0) / m0_sigma:.1f}σ: no line is detected at 3σ, "
                                            "and its centroid and dispersion are not given.",
                             {"snr": round(abs(m0) / m0_sigma, 1)}))
            return found

    if m0 < 0:
        warnings.append(("absorptionLine", "Moment 0 is negative: this looks like an absorption feature. "
                                           "Line moments is for emission lines; Peak and clip target positive flux.", {}))

    s = float(numpy.sum(y[used] * dx[used]))
    if channels_used < 2 or s == 0:
        warnings.append(("noCentroid", "Too few channels are above the clip for a centroid.", {}))
        return found
    m1 = float(numpy.sum(y[used] * x[used] * dx[used]) / s)
    second = float(numpy.sum(y[used] * (x[used] - m1) ** 2 * dx[used]) / s)
    if sigma is not None:
        # The centroid's σ asks nothing of the spread.
        found.update(m1_sigma=math.sqrt(float(numpy.sum((sigma[used] * dx[used] * (x[used] - m1)) ** 2))) / abs(s))
    if second <= 0:
        warnings.append(("noDispersion", "The weighted spread is not positive: the noise in the window's wings outweighs "
                                         "the line. Narrow the band, or set a clip.", {}))
        found.update(m1=m1)
        return found
    m2 = math.sqrt(second)
    found.update(m1=m1, m2=m2, fwhm=FWHM_PER_SIGMA * m2)
    if sigma is not None:
        su, du, xu = sigma[used], dx[used], x[used]
        m2_sigma = math.sqrt(float(numpy.sum((su * du * ((xu - m1) ** 2 - second)) ** 2))) / (2.0 * m2 * abs(s))
        found.update(m2_sigma=m2_sigma, fwhm_sigma=FWHM_PER_SIGMA * m2_sigma)
    return found


def off_zero(y, sigma):
    """Where the window's ends sit, when both are off zero on the same side:
    the median of the first and of the last k channels, k = max(3, n // 20),
    each more than ``OFF_ZERO`` × its σ/√k from zero, one sign — their mean;
    else None. A window too short for two such ends says nothing."""
    import numpy

    n = len(y)
    k = max(3, n // 20)
    if n < 2 * k:
        return None
    ends = []
    for part in (slice(0, k), slice(n - k, n)):
        level = float(numpy.median(y[part]))
        error = float(numpy.sqrt(numpy.mean(sigma[part] ** 2))) / math.sqrt(k)
        if abs(level) <= OFF_ZERO * error:
            return None
        ends.append(level)
    if (ends[0] > 0) != (ends[1] > 0):
        return None
    return (ends[0] + ends[1]) / 2.0


# MARK: - Its known answer

# A Gaussian of peak 2 K, centre 230.54 GHz and σ 0.001 GHz on a fine grid,
# without noise, its window ±10σ: moment 0 is 2·σ·√(2π), moment 1 the centre,
# moment 2 the σ.
@case("spec_line_moments", ["numpy", "astropy"],
      {"m0": 2.0 * 0.001 * math.sqrt(2.0 * math.pi), "m1": 230.54, "m2": 0.001},
      rel=1e-6)
def _known_answer():
    import numpy

    x = numpy.linspace(230.53, 230.55, 4001)
    y = 2.0 * numpy.exp(-0.5 * ((x - 230.54) / 0.001) ** 2)
    found = line_moments(x, y, numpy.full_like(x, 0.01))
    return {"m0": found["m0"], "m1": found["m1"], "m2": found["m2"]}
