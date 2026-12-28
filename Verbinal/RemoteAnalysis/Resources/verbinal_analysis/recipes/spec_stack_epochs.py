# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Stack epochs: several spectra of one source on one grid, combined (plan
55, the CANFAR analyses).

Every spectrum is put in the first one's units (astropy, with the spectral
equivalencies; a flux that cannot be is refused, naming it), then onto one
grid over the stretch all of them cover — the coarsest one's points there,
so nothing is made finer than it was measured — by flux-conserving
resampling: each new bin's flux is the mean of what falls in it, its σ
carried through. Each may be scaled to the first by the median ratio where
they overlap — of means over as many points as it takes for both to stand
out of their noise. Where they do not, as a radio line's epochs on a zero
baseline, that ratio is one noise over the other's, not a brightness: they
are stacked as they are, and it is said. They are combined by their
inverse-variance weighted mean (their plain mean without σ), or their
median.

Before any of that they are put in one medium and one frame (plan 59 1.3,
A2): air in vacuum when both are there, and each epoch not yet in a frame
in the barycentric one, as Radial velocity puts them (``frames``) — unless
asked to stack them as they are. One that cannot be corrected (its time,
position or observatory is not known) is stacked as it is, and named.

What it gives: the stack and its σ, the number of epochs, the stretch, the
median S/N; each epoch as resampled beside the stack in the product.
"""

from .. import inputs
from ..envelope import InvalidInput, Result
from ..frames import OBSERVED, air_to_vacuum, correction, media, shifted
from ..known_answers import case
from ..stats import MAD_PER_SIGMA

ANALYSIS = "spec_stack_epochs"
VERSION = "1.6.0"
NEEDS = ["numpy", "scipy", "astropy"]

COMBINES = ("mean", "median")
GRIDS = ("coarsest", "first")
FRAMES = ("correct", "asTheyAre")
# A ratio is taken of points, or means of points, this many σ from nothing...
RATIO_SNR = 5.0
# ...in at least so many of them, and never of a spectrum whose typical point is under this many σ: a leftover
# baseline's level is no brightness.
FEWEST_RATIOS = 8
FAINTEST = 0.3
# A step this many times the ones about it is a gap: nothing was measured there. One channel missing is not.
GAP_STEPS = 2.5
# The share of a spectrum the stack may leave out before it is said.
LEFT_OUT = 0.01


def run(request, workdir):
    """Reads every source, stacks them, and keeps the stack as a product."""
    parameters = request.get("parameters") or {}
    count = len(request.get("inputs") or [])
    _enough(count)
    sources = [inputs.spectrum(request, workdir, index) for index in range(count)]
    xs, ys, sigmas = same_units(sources)
    found = stack_epochs(xs, ys, sigmas, combine=parameters.get("combine", "mean"),
                         grid=parameters.get("grid", "coarsest"), scale=bool(parameters.get("scale", True)),
                         frames=parameters.get("frames", "correct"), seed=request.get("runID", ANALYSIS),
                         observations=[source.observation for source in sources])
    first = sources[0]
    result = Result()
    for name, (value, sigma, unit) in measured(found, first).items():
        if value is not None:
            result.value(name, value, sigma, unit)
    result.add_series("stack", found["x"], found["flux"])
    result.warn_all(found["warnings"])

    def write(path):
        from astropy.table import Table
        table = Table()
        table[first.axis] = found["x"]
        table["flux"] = found["flux"]
        if found["sigma"] is not None:
            table["uncertainty"] = found["sigma"]
        table["epochs"] = found["used"]
        for index, epoch in enumerate(found["epochs"], start=1):
            table[f"epoch_{index}"] = epoch
        if first.x_unit is not None:
            table[first.axis].unit = first.x_unit
        for name in ["flux", "uncertainty"] + [f"epoch_{i}" for i in range(1, len(found["epochs"]) + 1)]:
            if name in table.colnames and first.flux_unit is not None:
                table[name].unit = first.flux_unit
        # What its epochs all are goes with it (plan 66 piece 0), in the medium and frame it put them in:
        # vacuum when both were there; the frame it put them all in, when it corrected them.
        table.meta.update(inputs.carried(sources))
        _, both = media([source.observation for source in sources])
        if both:
            table.meta["medium"] = "vacuum"
        in_one = set(found["frames"])
        if len(in_one) == 1 and OBSERVED not in in_one:
            table.meta["frame"] = in_one.pop()
            # In that frame: nothing it carries invites a second correction (plan 68 T6).
            for key in inputs.WHEN_AND_WHERE:
                table.meta.pop(key, None)
        table.meta.update({"analysis": ANALYSIS, "version": VERSION, "run": request.get("runID", ""),
                           "sources": [source.name for source in sources], "scales": found["scales"],
                           "corrections_kms": found["corrections"], "frames": found["frames"],
                           "parameters": dict(parameters)})
        if first.flux_unit_text:
            table.meta["flux_unit_text"] = first.flux_unit_text
        table.write(path, format="ascii.ecsv", overwrite=True)

    result.product("table", inputs.write_product(workdir, request.get("runID", "run"), "stack", "ecsv", write))
    return result


def measured(found, source):
    """What ``stack_epochs`` found, by name, as ``(value, σ, unit)``: how
    many epochs, the stretch stacked, the median S/N — the values a run
    answers, and its code as Python prints."""
    unit = source.x_said
    return {
        "epochs": (float(found["count"]), None, None),
        "lower": (found["lower"], None, unit),
        "upper": (found["upper"], None, unit),
        "snr": (found["snr"], None, None),
    }


def _enough(count):
    if count < 2:
        raise InvalidInput("sources", "Stacking takes 2 spectra or more.")


def same_units(sources):
    """Each source's axis, flux and σ in the first one's units, and in one
    medium: air put in vacuum when both are there; a flux that does not
    convert is refused, naming its source — as is one without a unit beside
    one with."""
    return in_first_units(sources)


def in_first_units(sources, one_flux=True):
    """``same_units``; without ``one_flux`` a flux with a unit beside one
    without is taken as it is, for a caller its scale does not matter to."""
    import astropy.units as u
    import numpy

    _enough(len(sources))
    first = sources[0]
    _, both = media([source.observation for source in sources])
    xs, ys, sigmas = [], [], []
    for source in sources:
        x, flux, sigma = source.x, source.flux, source.sigma
        # Without a unit its numbers cannot be put in the first's: taken as they are, they were other numbers.
        if (source.x_unit is None) != (first.x_unit is None):
            raise InvalidInput("sources", f"{source.name} and {first.name}: only one says its axis's unit.")
        if one_flux and (source.flux_unit is None) != (first.flux_unit is None):
            raise InvalidInput("sources", f"{source.name} and {first.name}: only one says its flux's unit.")
        if both and source.medium == "air" and source.x_unit is None:
            raise InvalidInput("sources", f"{source.name} is in air and its axis has no unit: it cannot be put in "
                                          f"vacuum beside the others.")
        if both and source.medium == "air" and source.x_unit is not None and source.x_unit.physical_type == "length":
            x = (air_to_vacuum((numpy.asarray(x) * source.x_unit).to_value(u.AA)) * u.AA).to_value(source.x_unit)
        if source.x_unit is not None and source.x_unit != first.x_unit:
            try:
                x = (x * source.x_unit).to_value(first.x_unit, equivalencies=u.spectral())
            except u.UnitConversionError:
                raise InvalidInput("sources", f"{source.name}'s axis ({source.x_unit}) is not {first.x_unit}'s kind.")
        # A unit astropy cannot do arithmetic with is only its words: alike, or refused.
        if (source.flux_unit_text or first.flux_unit_text) and source.flux_unit_text != first.flux_unit_text:
            raise InvalidInput("sources", f"{source.name}'s flux ({source.flux_said}) is not {first.flux_said}: "
                                          f"stack spectra of one kind of flux.")
        if source.flux_unit is not None and first.flux_unit is not None and source.flux_unit != first.flux_unit:
            if first.x_unit is None and not source.flux_unit.is_equivalent(first.flux_unit):
                raise InvalidInput("sources", f"{source.name}'s flux ({source.flux_unit}) does not convert to "
                                              f"{first.flux_unit} without an axis unit.")
            try:
                where = x * first.x_unit if first.x_unit is not None else None
                factor = (1 * source.flux_unit).to(first.flux_unit, equivalencies=u.spectral_density(where)).value
                flux = flux * factor
                sigma = None if sigma is None else sigma * factor
            except (u.UnitConversionError, TypeError):
                raise InvalidInput("sources", f"{source.name}'s flux ({source.flux_unit}) does not convert to "
                                              f"{first.flux_unit}: stack spectra of one kind of flux.")
        order = numpy.argsort(x, kind="stable")
        xs.append(numpy.asarray(x, dtype=float)[order])
        ys.append(numpy.asarray(flux, dtype=float)[order])
        sigmas.append(None if sigma is None else numpy.asarray(sigma, dtype=float)[order])
    return xs, ys, sigmas


# MARK: - The stack, on arrays

def stack_epochs(xs, ys, sigmas, combine="mean", grid="coarsest", scale=True, frames="correct", seed="", observations=None):
    """``xs``, ``ys`` and ``sigmas`` (lists, one per spectrum, ``sigmas``'
    items None without σ), each put in the barycentric frame unless already
    in one or ``frames`` is ``asTheyAre``, on one grid over the stretch all
    cover, scaled to the first when ``scale``, combined by ``combine``: the
    grid, the stack and its σ, how many epochs each point has, each epoch
    resampled, the scales, each one's correction and frame, the stretch, the
    median S/N, and warnings as ``(code, text, args)``. It draws nothing at
    random: ``seed`` is taken, as every recipe's is."""
    import numpy

    if combine not in COMBINES:
        raise InvalidInput("combine", f"It combines by mean or median, not {combine}.")
    if grid not in GRIDS:
        raise InvalidInput("grid", f"The grid is the coarsest spectrum's or the first's, not {grid}.")
    if frames not in FRAMES:
        raise InvalidInput("frames", f"Frames are corrected or kept as they are, not {frames}.")
    count = len(xs)
    _enough(count)
    observations = list(observations) if observations else [{} for _ in xs]
    warnings = []
    xs, corrections, frames_in = _in_one_frame(xs, observations, frames, warnings)
    lower = max(float(numpy.min(x)) for x in xs)
    upper = min(float(numpy.max(x)) for x in xs)
    if not lower < upper:
        raise InvalidInput("sources", "The spectra share no stretch of the axis: there is nothing to stack.")
    # Said only when a spectrum loses more than a little of itself: ends a few
    # pixels apart are every pair of epochs (seen live: 0.3 nm in 678 nm).
    spans = [(float(numpy.min(x)), float(numpy.max(x))) for x in xs]
    lost = max(1.0 - (upper - lower) / (b - a) if b > a else 0.0 for a, b in spans)
    if lost > LEFT_OUT:
        warnings.append(("partialOverlap", f"The spectra cover different stretches: the stack is where all of them "
                                           f"do, from {lower:g} to {upper:g}; {lost:.0%} of one is left out.",
                         {"lower": lower, "upper": upper, "lost": lost}))

    # Merged first: a wavelength repeated where orders overlap is no step of 0.
    merged = [_merge_duplicates(x, y, sigma) for x, y, sigma in zip(xs, ys, sigmas)]
    xs = [x for x, _, _ in merged]
    steps = [float(numpy.median(numpy.diff(x[(x >= lower) & (x <= upper)]))) if ((x >= lower) & (x <= upper)).sum() > 1
             else float("inf") for x in xs]
    base = 0 if grid == "first" else int(numpy.argmax(steps))
    centres = numpy.unique(xs[base][(xs[base] >= lower) & (xs[base] <= upper)])
    if len(centres) < 3:
        raise InvalidInput("sources", "The stretch all the spectra share holds fewer than 3 points.")
    centres, filled = _gaps_filled(centres)
    edges = _edges(centres)

    epochs, variances = [], []
    for x, y, sigma in merged:
        flux, variance = resample(x, y, sigma, edges)
        epochs.append(flux)
        variances.append(variance)
    # Across the grid's own gaps, only what another measured.
    there = ~filled | numpy.isfinite(numpy.vstack(epochs)).any(axis=0)
    centres = centres[there]
    epochs, variances = [flux[there] for flux in epochs], [None if v is None else v[there] for v in variances]
    scales = [1.0] * count
    if scale:
        for index in range(1, count):
            ratio = _brightness_ratio(epochs[0], variances[0], epochs[index], variances[index])
            if ratio is None:
                warnings.append(("notScaled", f"Spectrum {index + 1} could not be scaled to the first: it is stacked "
                                              f"as it is.", {"spectrum": index + 1}))
                continue
            scales[index] = ratio
            epochs[index] = epochs[index] * scales[index]
            if variances[index] is not None:
                variances[index] = variances[index] * scales[index] ** 2

    data = numpy.vstack(epochs)
    finite = numpy.isfinite(data)
    used = finite.sum(axis=0)
    have_sigma = all(v is not None for v in variances)
    sigma = None
    if combine == "median":
        with numpy.errstate(all="ignore"):
            flux = _where_any(numpy.nanmedian, data, used)
            if have_sigma:
                # The median's σ for normal errors: √(π/2) × the mean's.
                var = numpy.vstack(variances)
                summed = numpy.nansum(numpy.where(finite, var, 0), axis=0)
                sigma = numpy.where(used > 0, numpy.sqrt(numpy.pi / 2 * summed) / numpy.maximum(used, 1), numpy.nan)
    elif have_sigma:
        var = numpy.vstack(variances)
        weights = numpy.where(finite & (var > 0), 1.0 / numpy.where(var > 0, var, numpy.inf), 0.0)
        total = weights.sum(axis=0)
        with numpy.errstate(all="ignore"):
            flux = numpy.where(total > 0, (numpy.where(finite, data, 0) * weights).sum(axis=0) / total, numpy.nan)
            sigma = numpy.where(total > 0, 1.0 / numpy.sqrt(total), numpy.nan)
    else:
        flux = _where_any(numpy.nanmean, data, used)
        warnings.append(("noErrorColumn", "A spectrum has no error column: the stack is the plain mean, with no σ.", {}))
    snr = None
    if sigma is not None:
        ratio = flux / sigma
        ratio = ratio[numpy.isfinite(ratio)]
        snr = float(numpy.median(ratio)) if len(ratio) else None
    return {"x": centres, "flux": flux, "sigma": sigma, "used": used, "epochs": epochs, "scales": scales,
            "corrections": corrections, "frames": frames_in,
            "count": count, "lower": float(edges[0]), "upper": float(edges[-1]), "snr": snr, "warnings": warnings}


def _where_any(combined, data, used):
    """``combined`` of each point's epochs, NaN where none has one."""
    import numpy

    flux = numpy.full(data.shape[1], numpy.nan)
    some = used > 0
    flux[some] = combined(numpy.where(numpy.isfinite(data[:, some]), data[:, some], numpy.nan), axis=0)
    return flux


def _brightness_ratio(first, first_variance, other, variance):
    """How many times brighter ``first`` is than ``other``: the median ratio
    of their points, or of means over runs of them long enough that both
    stand ``RATIO_SNR`` σ from nothing. None when they do not: too faint, or
    on a zero baseline."""
    import numpy

    both = numpy.isfinite(first) & numpy.isfinite(other)
    if both.sum() < 2:
        return None
    a, b = first[both], other[both]
    faintest = min(_typical_snr(a, None if first_variance is None else first_variance[both]),
                   _typical_snr(b, None if variance is None else variance[both]))
    if faintest < FAINTEST:
        return None
    run = int(numpy.ceil((RATIO_SNR / faintest) ** 2)) if faintest < RATIO_SNR else 1
    if run > 1:
        count = len(a) // run
        if count < FEWEST_RATIOS:
            return None
        a, b = (values[:count * run].reshape(count, run).mean(axis=1) for values in (a, b))
    with numpy.errstate(all="ignore"):
        ratio = a / b
    ratio = ratio[numpy.isfinite(ratio) & (ratio > 0)]
    return float(numpy.median(ratio)) if len(ratio) else None


def _typical_snr(values, variance):
    """How far ``values`` typically are from nothing, in σ: their own, else
    the scatter of each about its neighbour."""
    import numpy

    if variance is not None:
        good = variance > 0
        return float(abs(numpy.median(values[good] / numpy.sqrt(variance[good])))) if good.any() else 0.0
    steps = numpy.diff(values)
    noise = MAD_PER_SIGMA * float(numpy.median(numpy.abs(steps - numpy.median(steps)))) / 2 ** 0.5
    level = float(abs(numpy.median(values)))
    return level / noise if noise > 0 else (float("inf") if level > 0 else 0.0)


def _in_one_frame(xs, observations, frames, warnings):
    """Each epoch's axis in the barycentric frame (``frames`` ``correct``),
    unless already in one: the axes, each one's correction (km/s) and the
    frame it is then in. What cannot be put in one, or is in another, is
    said; so is air put in vacuum."""
    found, both = media(observations)
    if both:
        warnings.append(("mixedMedia", "These spectra are in air and in vacuum: they are put in vacuum.", {}))
    axis = (observations[0] or {}).get("axis", "wavelength")
    out, corrections, frames_in = [], [], []
    for index, (x, observation) in enumerate(zip(xs, observations), start=1):
        value, frame = correction(observation, "auto" if frames == "correct" else "none")
        if value is None:
            warnings.append(("notCorrected", f"Spectrum {index} is not in a frame and cannot be corrected: its time, "
                                             f"position or observatory is not known. It is stacked as it is.",
                             {"spectrum": index}))
            value, frame = 0.0, OBSERVED
        out.append(shifted(x, value, axis) if value else x)
        corrections.append(value)
        frames_in.append(frame)
    if len({frame for frame in frames_in if frame != OBSERVED}) > 1:
        warnings.append(("mixedFrames", "These epochs are corrected to different frames: heliocentric and barycentric "
                                        "differ by up to 13 m/s.", {}))
    return out, corrections, frames_in


def _merge_duplicates(x, y, sigma):
    """Merge identical sorted ``x`` values (e.g., overlapping echelle orders)
    so bin edges are strictly increasing and never produce zero-width bins."""
    import numpy

    if len(x) < 2 or not numpy.any(numpy.diff(x) == 0):
        return x, y, sigma
    ux, inv = numpy.unique(x, return_inverse=True)
    if sigma is not None:
        w = numpy.where(numpy.isfinite(y) & numpy.isfinite(sigma) & (sigma > 0), 1.0 / numpy.where(sigma > 0, sigma, 1.0) ** 2, 0.0)
        wsum = numpy.bincount(inv, weights=w)
        ysum = numpy.bincount(inv, weights=w * numpy.where(numpy.isfinite(y), y, 0.0))
        my = numpy.where(wsum > 0, ysum / numpy.where(wsum > 0, wsum, 1.0), numpy.nan)
        ms = numpy.where(wsum > 0, 1.0 / numpy.sqrt(numpy.where(wsum > 0, wsum, 1.0)), numpy.nan)
        return ux, my, ms
    fin = numpy.isfinite(y).astype(float)
    cnt = numpy.bincount(inv, weights=fin)
    ysum = numpy.bincount(inv, weights=numpy.where(numpy.isfinite(y), y, 0.0))
    return ux, numpy.where(cnt > 0, ysum / numpy.where(cnt > 0, cnt, 1.0), numpy.nan), None


def _edges(centres):
    """Bin edges around ``centres``: halfway between neighbours, the ends
    half a step out."""
    import numpy

    middle = 0.5 * (centres[1:] + centres[:-1])
    return numpy.concatenate([[centres[0] - (middle[0] - centres[0])], middle, [centres[-1] + (centres[-1] - middle[-1])]])


def overlaps(x, edges):
    """How much of each bin ``edges`` bound each channel of ``x`` covers, as a
    sparse matrix, a row per bin: its rows sum to 1 where ``x`` reaches."""
    import numpy
    from scipy import sparse

    source = _edges(x)
    low, high = edges[:-1], edges[1:]
    # Each bin's run of source bins, found at once: a loop over the bins was seconds on an echelle spectrum.
    first = numpy.maximum(numpy.searchsorted(source, low, side="right") - 1, 0)
    last = numpy.minimum(numpy.searchsorted(source, high, side="left"), len(x))
    counts = numpy.where((low < source[0]) | (high > source[-1]), 0, numpy.maximum(last - first, 0))
    rows = numpy.repeat(numpy.arange(len(low)), counts)
    columns = first[rows] + numpy.arange(len(rows)) - numpy.repeat(numpy.cumsum(counts) - counts, counts)
    overlap = numpy.minimum(high[rows], source[columns + 1]) - numpy.maximum(low[rows], source[columns])
    rows, columns, overlap = rows[overlap > 0], columns[overlap > 0], overlap[overlap > 0]
    return sparse.csr_matrix((overlap / (high - low)[rows], (rows, columns)), shape=(len(low), len(x)))


def _gaps(x):
    """The steps of ``x`` that are gaps, by the point before each — more than
    ``GAP_STEPS`` times what the steps about it are at their widest — and what
    those are there."""
    import numpy
    from scipy.ndimage import percentile_filter

    steps = numpy.diff(x)
    if len(steps) < 3:
        return numpy.empty(0, dtype=int), numpy.empty(0)
    # Their 90th in a hundred: a gap or two among them is not it, and orders interleaved have it whole.
    usual = percentile_filter(steps, 90, size=min(21, len(steps)), mode="nearest")
    gaps = numpy.flatnonzero(steps > GAP_STEPS * usual)
    return gaps, usual[gaps]


def _gaps_filled(x):
    """``x`` with points across its gaps at the step about each, and which
    of them those are: another spectrum may have measured there."""
    import numpy

    gaps, usual = _gaps(x)
    if len(gaps) == 0:
        return x, numpy.zeros(len(x), dtype=bool)
    runs, last = [], 0
    for gap, step in zip(gaps, usual):
        more = max(int(round((x[gap + 1] - x[gap]) / step)) - 1, 1)
        runs += [(x[last:gap + 1], False), (numpy.linspace(x[gap], x[gap + 1], more + 2)[1:-1], True)]
        last = gap + 1
    runs.append((x[last:], False))
    return numpy.concatenate([run for run, _ in runs]), numpy.concatenate([numpy.full(len(run), new) for run, new in runs])


def _gaps_kept(x, y, sigma):
    """``x``, ``y`` and ``sigma`` with channels of no value in each gap of
    ``x``. Else the channels beside a gap would each reach half across it."""
    import numpy

    gaps, usual = _gaps(x)
    if len(gaps) == 0:
        return x, y, sigma
    # Two channels without a value, each a usual step in from a measured one, whose own width that leaves as it is.
    inside = numpy.column_stack([x[gaps] + usual, x[gaps + 1] - usual]).ravel()
    at = numpy.repeat(gaps + 1, 2)
    none = numpy.full(len(inside), numpy.nan)
    return numpy.insert(x, at, inside), numpy.insert(numpy.asarray(y, dtype=float), at, none), \
        None if sigma is None else numpy.insert(numpy.asarray(sigma, dtype=float), at, none)


def resample(x, y, sigma, edges):
    """``y`` over ``x`` into the bins ``edges`` bound, conserving flux: each
    bin's value is the mean over it of ``y`` taken as constant across each
    of its own bins; its variance from ``sigma`` by the same weights. A bin
    not wholly covered by channels with a value (and a σ, when given) is NaN,
    as is one over a gap in ``x``: nothing was measured there."""
    import numpy

    x, y, sigma = _gaps_kept(x, y, sigma)
    weights = overlaps(x, edges)
    # A channel without a value or a σ covers nothing: counted, it pulled its bin towards 0.
    good = numpy.isfinite(y) if sigma is None else numpy.isfinite(y) & numpy.isfinite(sigma)
    covered = weights @ good.astype(float)
    whole = covered > 0.999
    share = numpy.where(whole, covered, 1.0)
    flux = numpy.where(whole, (weights @ numpy.where(good, y, 0.0)) / share, numpy.nan)
    variance = None
    if sigma is not None:
        variance = numpy.where(whole, (weights.multiply(weights) @ numpy.where(good, sigma, 0.0) ** 2) / share ** 2,
                               numpy.nan)
    return flux, variance


# MARK: - Its known answer

# One Gaussian line, peak 2 above 1 and σ 1.5 Å, sampled on three grids,
# without noise: the stack on the coarsest grid gives back the line's peak
# and its area, 2 × 1.5 × √(2π).
@case("spec_stack_epochs", ["numpy", "scipy", "astropy"],
      {"peak": 3.0, "area": 2.0 * 1.5 * (2 * 3.141592653589793) ** 0.5}, rel=2e-3)
def _known_answer():
    import numpy

    def line(x):
        return 1.0 + 2.0 * numpy.exp(-0.5 * ((x - 6563.0) / 1.5) ** 2)

    grids = [numpy.linspace(6500.0, 6620.0, n) for n in (1201, 961, 601)]
    found = stack_epochs(grids, [line(x) for x in grids], [numpy.full_like(x, 0.01) for x in grids], scale=False)
    step = float(numpy.median(numpy.diff(found["x"])))
    return {"peak": float(numpy.nanmax(found["flux"])), "area": float(numpy.nansum(found["flux"] - 1.0) * step)}
