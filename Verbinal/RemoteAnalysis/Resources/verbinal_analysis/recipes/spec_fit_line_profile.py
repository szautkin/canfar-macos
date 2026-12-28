# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Fit line profile: one to three Gaussian or Voigt components and their
continuum, fitted to a line in a band, each value with its σ (plan 55 2.5).

The person's measurement guide (``spectral_line_measurement_pitfalls``):

- σ comes from the per-channel error array whenever the file has one; only
  without one is it estimated from the scatter around the fit, and the
  answer says so (χ²ᵣ is then 1 by construction).
- The fit runs on scaled parameters: the axis as an offset from the band's
  centre in half-widths, the flux divided by its largest value. Unscaled,
  amplitudes near 1e-21 beside wavelengths near 5 make a fit diverge.

astropy.modeling's ``Gaussian1D`` or ``Voigt1D`` components on a ``Const1D``
or ``Linear1D`` continuum, fitted by ``TRFLSQFitter`` (trust-region least
squares); each σ the spread of refits to Monte Carlo draws of the errors,
or, with no draws, the fit's covariance.
"""

import itertools
import math
import warnings

from .. import inputs
from ..envelope import Failure, InvalidInput, Result, remedy
from ..known_answers import case
from ..stats import FWHM_PER_SIGMA, seeded_rng

ANALYSIS = "spec_fit_line_profile"
VERSION = "1.4.0"
NEEDS = ["numpy", "scipy", "astropy"]

#: Where σ comes from (plan 59 A1).
SIGMA_FROM = ("auto", "errors", "scaled")
#: How many parameters each component and continuum has.
COMPONENT_PARAMETERS = {"gaussian": 3, "voigt": 4}
CONTINUUM_PARAMETERS = {"none": 0, "constant": 1, "linear": 2}

#: A Monte Carlo refit's most looks at its χ². Most take under 10; a Gaussian line fitted as a Voigt took some 180,
#: along widths that change neither its centre, its width nor its flux.
REFIT_LOOKS = 50


def run(request, workdir):
    """Reads the source, fits it, and keeps the profile as a product."""
    parameters = request.get("parameters") or {}
    source = inputs.spectrum(request, workdir)
    found = fit_profile(source.x, source.flux, source.sigma,
                        components=int(parameters.get("components", 1)),
                        profile=parameters.get("profile", "gaussian"),
                        continuum=parameters.get("continuum", "linear"),
                        centres=list(parameters.get("centres") or []),
                        draws=int(parameters.get("draws", 200)),
                        sigmaFrom=parameters.get("sigmaFrom", "auto"),
                        seed=request.get("runID", ANALYSIS))
    result = Result()
    for name, (value, sigma, unit) in measured(found, source).items():
        result.value(name, value, sigma, unit)
    result.add_series("model", source.x, found["model"])
    result.add_series("residuals", source.x, source.flux - found["model"])
    result.warn_all(found["warnings"], lambda code: remedies(code, found, parameters, source))

    def write(path):
        from astropy.table import Table
        table = Table()
        table[source.axis] = source.x
        table["flux"] = source.flux
        if source.sigma is not None:
            table["uncertainty"] = source.sigma
        table["model"] = found["model"]
        table["continuum"] = found["continuum"]
        for index, curve in enumerate(found["curves"], start=1):
            table[f"component_{index}"] = curve
        table["residual"] = source.flux - found["model"]
        if source.x_unit is not None:
            table[source.axis].unit = source.x_unit
        for name in ["flux", "uncertainty", "model", "continuum", "residual"] + \
                [f"component_{i}" for i in range(1, len(found["curves"]) + 1)]:
            if name in table.colnames and source.flux_unit is not None:
                table[name].unit = source.flux_unit
        # What its source is goes with it: it opens in Spec Viewer as its source did (plan 66 piece 0).
        table.meta.update(inputs.carried([source]))
        table.meta.update({"analysis": ANALYSIS, "version": VERSION, "run": request.get("runID", ""),
                           "source": source.name, "medium": source.medium, "chi2r": found["chi2r"],
                           "parameters": dict(parameters)})
        if source.flux_unit_text:
            table.meta["flux_unit_text"] = source.flux_unit_text
        table.write(path, format="ascii.ecsv", overwrite=True)

    result.product("profile", inputs.write_product(workdir, request.get("runID", "run"), "profile", "ecsv", write))
    return result


def measured(found, source):
    """What ``fit_profile`` found, by name, as ``(value, σ, unit)``: each
    component's centre, FWHM, peak and line flux, numbered, and χ²ᵣ — the
    values a run answers, and its code as Python prints."""
    x_unit = source.x_said
    flux_unit = source.flux_said
    line_unit = source.line_flux_said
    values = {}
    for index, component in enumerate(found["components"], start=1):
        values[f"centre_{index}"] = (component["centre"], component["centre_sigma"], x_unit)
        values[f"fwhm_{index}"] = (component["fwhm"], component["fwhm_sigma"], x_unit)
        values[f"amplitude_{index}"] = (component["amplitude"], component["amplitude_sigma"], flux_unit)
        values[f"flux_{index}"] = (component["flux"], component["flux_sigma"], line_unit)
        if found["sigma_scale"] != 1.0:
            # The errors' own σ, beside the σ widened by the misfit (plan 59 A1).
            for key, unit in (("centre", x_unit), ("fwhm", x_unit), ("amplitude", flux_unit), ("flux", line_unit)):
                if component.get(f"{key}_errors_sigma") is not None:
                    values[f"{key}ErrorSigma_{index}"] = (component[f"{key}_errors_sigma"], None, unit)
    values["chi2r"] = (found["chi2r"], None, None)
    values["sigmaScale"] = (found["sigma_scale"], None, None)
    return values


# MARK: - What the person can do about a warning (plan 59 M3)

def remedies(code, found, parameters, source):
    """The changes that answer the warning ``code`` of this run, as the
    app's buttons and an assistant's calls apply them."""
    components = int(parameters.get("components", 1))
    profile = parameters.get("profile", "gaussian")
    out = []
    if code in ("poorFit", "poorFitErrorsKept"):
        if components < 3:
            out.append(remedy("moreComponents", f"Fit {components + 1} components and run again",
                              args={"components": components + 1}, set={"components": components + 1}, run=True))
        if profile == "gaussian":
            out.append(remedy("voigt", "Fit a Voigt profile and run again", set={"profile": "voigt"}, run=True))
        narrower = found.get("narrower")
        if narrower is not None and source.x_said:
            out.append(remedy("narrowBand", "Narrow the band to the line", band=(narrower[0], narrower[1], source.x_said)))
        if code == "poorFit":
            out.append(remedy("errorsAlone", "Use the errors' σ as it is", set={"sigmaFrom": "errors"}, run=True))
        else:
            out.append(remedy("widenSigma", "Widen σ by the misfit and run again", set={"sigmaFrom": "scaled"}, run=True))
    elif code == "errorsTooLarge":
        out.append(remedy("scatterSigma", "Use σ from the scatter", set={"sigmaFrom": "scaled"}, run=True))
    return out


# MARK: - The fit, on arrays

def fit_profile(x, y, sigma, components=1, profile="gaussian", continuum="linear", centres=(), draws=200, sigmaFrom="auto", seed=""):
    """The fit of ``components`` ``profile`` components and a ``continuum``
    to ``y`` over ``x``: each component's centre, FWHM, peak and flux with
    their σ, the reduced χ², the model, the continuum and each component's
    curve, and warnings as ``(code, text, args)``.

    χ²ᵣ is judged against its degrees of freedom (plan 59 1.2, A1): well
    above 1 — beyond three times its spread, √(2/dof) — the model does not
    describe the line within its errors. ``sigmaFrom`` says what σ is then:
    ``auto``, the errors' σ widened by √χ²ᵣ when the fit is poor; ``errors``,
    the errors' σ always; ``scaled``, widened (or narrowed) by √χ²ᵣ always.
    A widened σ keeps the errors' own beside it."""
    import numpy

    if sigmaFrom not in SIGMA_FROM:
        raise InvalidInput("sigmaFrom", f"σ comes from auto, errors or scaled, not {sigmaFrom}.")
    if profile not in COMPONENT_PARAMETERS:
        raise InvalidInput("profile", f"The profile is gaussian or voigt, not {profile}.")
    if continuum not in CONTINUUM_PARAMETERS:
        raise InvalidInput("continuum", f"The continuum is linear, constant or none, not {continuum}.")
    if not 1 <= components <= 3:
        raise InvalidInput("components", "It fits from 1 to 3 components.")
    if len(centres) > components:
        raise InvalidInput("centres", f"{len(centres)} starting centres for {components} components.")
    if draws < 0:
        raise InvalidInput("draws", "The Monte Carlo draws are 0 or more.")
    x = numpy.asarray(x, dtype=float)
    y = numpy.asarray(y, dtype=float)
    if not (numpy.isfinite(x).all() and numpy.isfinite(y).all()):
        raise InvalidInput("sources", "The spectrum has points that are not numbers.")
    if sigma is not None:
        sigma = numpy.asarray(sigma, dtype=float)
        if not (numpy.isfinite(sigma) & (sigma > 0)).all():
            raise InvalidInput("sources", "Each error is a number above 0.")
    if numpy.any(numpy.diff(x) < 0):
        raise InvalidInput("sources", "The spectrum's axis is not in order.")
    free = components * COMPONENT_PARAMETERS[profile] + CONTINUUM_PARAMETERS[continuum]
    if len(x) < free + 3:
        raise InvalidInput("band", f"The band holds {len(x)} points; {components} {profile} component(s) and "
                                   f"a {continuum} continuum need at least {free + 3}.")
    warnings = []

    # Scaled: the axis in half-widths from the band's centre, the flux by its largest value.
    x0 = 0.5 * (x.min() + x.max())
    xs = 0.5 * (x.max() - x.min()) or 1.0
    ys = float(numpy.max(numpy.abs(y))) or 1.0
    t = (x - x0) / xs
    f = y / ys
    if sigma is None:
        scaled_sigma = None
    else:
        scaled_sigma = sigma / ys

    starts = []
    for centre in centres:
        position = (float(centre) - x0) / xs
        if not -1.0 <= position <= 1.0:
            raise InvalidInput("centres", f"The starting centre {centre} is outside the band.")
        starts.append(position)
    best = _best_fit(t, f, scaled_sigma, components, profile, continuum, starts)
    if scaled_sigma is None:
        # No error array: σ from the scatter around a first fit, said.
        scatter = _scatter(f - best(t), free)
        scaled_sigma = numpy.full_like(f, scatter if scatter > 0 else 1e-12)
        best = _fit(best, t, f, scaled_sigma)
        warnings.append(("noErrorColumn", "The spectrum has no error column: each σ comes from the scatter around "
                                          "the fit, and χ²ᵣ is 1 by construction.", {}))
    chi2r = float(numpy.sum(((f - best(t)) / scaled_sigma) ** 2) / max(len(t) - free, 1))

    values = _derived(best, components, profile, continuum, xs, ys, x0)
    spreads, failed = _uncertainties(best, t, f, scaled_sigma, components, profile, continuum,
                                     xs, ys, x0, draws, seed)
    if failed:
        warnings.append(("monteCarloFailures", f"{failed} of {draws} Monte Carlo refits did not converge; "
                                               f"each σ comes from the rest.", {"failed": failed, "draws": draws}))
    scale = 1.0
    narrower = None
    if sigma is not None:
        dof = max(len(t) - free, 1)
        spread = math.sqrt(2.0 / dof)
        poor, loose = chi2r > 1.0 + 3.0 * spread, chi2r < 1.0 - 3.0 * spread
        if sigmaFrom == "scaled" or (sigmaFrom == "auto" and poor):
            scale = math.sqrt(chi2r)
        args = {"chi2r": chi2r, "factor": scale}
        if poor and scale != 1.0:
            warnings.append(("poorFit", f"The model does not describe this line within its errors (χ²ᵣ {chi2r:.3g}): "
                                        f"σ is widened by {scale:.3g}.", args))
        elif poor:
            warnings.append(("poorFitErrorsKept", f"The model does not describe this line within its errors "
                                                  f"(χ²ᵣ {chi2r:.3g}): σ is the errors' alone, as asked.", args))
        elif loose and sigmaFrom != "scaled":
            warnings.append(("errorsTooLarge", f"The errors look too large for this line (χ²ᵣ {chi2r:.3g}).", args))
        if poor:
            narrower = _narrower(values, float(x.min()), float(x.max()))
    step = _channel_step(x)
    for index, component in enumerate(values):
        for key in ("centre", "fwhm", "amplitude", "flux"):
            own = spreads[index][key]
            component[f"{key}_errors_sigma"] = own
            component[f"{key}_sigma"] = None if own is None else own * scale
        if component["fwhm"] < 2.5 * step:
            warnings.append(("narrowerThanSampling",
                             f"Component {index + 1}'s FWHM is under 2.5 channels: it may be unresolved.",
                             {"component": index + 1}))
    curves = [_component(best, i, continuum)(t) * ys for i in range(components)]
    continuum_curve = (_continuum(best, continuum)(t) * ys) if continuum != "none" else numpy.zeros_like(y)
    return {"components": values, "chi2r": chi2r, "sigma_scale": scale, "narrower": narrower,
            "model": best(t) * ys, "continuum": continuum_curve, "curves": curves, "warnings": warnings}


def _scatter(residual, free):
    """The errors' stand-in without an error column: the residuals' rms about
    the fit — about zero, not about their mean, which a fit without a
    continuum leaves off zero — over the degrees of freedom."""
    import numpy

    return float(math.sqrt(numpy.sum(residual ** 2) / max(len(residual) - free, 1)))


def _channel_step(x):
    """A channel's typical width: the median step along the axis, the zero
    ones of overlapping orders that repeat a wavelength left out."""
    import numpy

    steps = numpy.diff(numpy.sort(x))
    steps = steps[steps > 0]
    return float(numpy.median(steps)) if len(steps) else 0.0


def _narrower(values, lower, upper):
    """The band around the components, three FWHM either side, when that
    is narrower than ``lower``–``upper``; else None."""
    low = max(lower, min(c["centre"] - 3.0 * c["fwhm"] for c in values))
    high = min(upper, max(c["centre"] + 3.0 * c["fwhm"] for c in values))
    if not low < high or (high - low) > 0.9 * (upper - lower):
        return None
    return low, high


def _best_fit(t, f, scaled_sigma, components, profile, continuum, starts):
    """The best of the fits from two first guesses, by their χ²: components
    a tenth of the band wide at its largest departures, and each where a
    line of some width stands out most. The first alone went astray on a
    line that fills little of the band, and said nothing."""
    import numpy

    fits, failure = [], None
    for matched in (False, True):
        try:
            fits.append(_fit(_initial_model(t, f, scaled_sigma, components, profile, continuum, starts, matched),
                             t, f, scaled_sigma))
        except Failure as failed:
            failure = failure or failed
    if not fits:
        raise failure
    weight = 1.0 if scaled_sigma is None else 1.0 / scaled_sigma
    return min(fits, key=lambda model: float(numpy.sum(((f - model(t)) * weight) ** 2)))


def _standing_out(t, departure, weight, position=None):
    """The line that stands out most of ``departure``, or most at
    ``position``: its centre, σ and height, by a matched filter of Gaussians
    from a channel to a third of the band wide."""
    import numpy
    from scipy.signal import fftconvolve

    count = len(t)
    at = None if position is None else int(numpy.argmin(numpy.abs(t - position)))
    best = (0.0, count // 2, 1.0, 0.0)
    width = 0.6
    while width <= max(count / 6.0, 1.0):
        reach = min(int(math.ceil(4 * width)), (count - 1) // 2)
        shape = numpy.exp(-0.5 * (numpy.arange(-reach, reach + 1) / width) ** 2)
        over = numpy.maximum(fftconvolve(weight, shape ** 2, mode="same"), 1e-12 * float(weight.sum()))
        along = fftconvolve(weight * departure, shape, mode="same")
        score = along ** 2 / over
        index = int(numpy.argmax(score)) if at is None else at
        if score[index] > best[0]:
            best = (float(score[index]), index, width, float(along[index] / over[index]))
        width *= 1.5
    _, index, width, height = best
    step = float(numpy.gradient(t)[index]) or 2.0 / max(count - 1, 1)
    return float(t[index]) if position is None else position, max(width * step, 1e-4), height


def _initial_model(t, f, scaled_sigma, components, profile, continuum, starts, matched):
    """A first guess: the continuum through the band's edges; components at
    the starting centres, else at the largest departures from it — or, when
    ``matched``, where and as wide as a line stands out most."""
    import numpy
    from astropy.modeling import models

    edge = max(2, len(t) // 10)
    left, right = float(numpy.median(f[:edge])), float(numpy.median(f[-edge:]))
    slope = (right - left) / max(float(t[-edge:].mean() - t[:edge].mean()), 1e-9)
    level = left - slope * float(t[:edge].mean())
    if continuum == "none":
        baseline = numpy.zeros_like(f)
        result = None
    elif continuum == "constant":
        baseline = numpy.full_like(f, 0.5 * (left + right))
        result = models.Const1D(amplitude=0.5 * (left + right))
    else:
        baseline = level + slope * t
        result = models.Linear1D(slope=slope, intercept=level)
    departure = f - baseline
    guesses = []
    if matched:
        weight = numpy.ones_like(f) if scaled_sigma is None else (scaled_sigma.min() / scaled_sigma) ** 2
        remaining = departure.copy()
        for index in range(components):
            centre, width, height = _standing_out(t, remaining, weight, starts[index] if index < len(starts) else None)
            guesses.append((centre, min(width, 2.0), height or 1e-3))
            remaining -= height * numpy.exp(-0.5 * ((t - centre) / width) ** 2)
    else:
        remaining = departure.copy()
        width = 0.1 / components
        positions = list(starts)
        while len(positions) < components:
            peak = int(numpy.argmax(numpy.abs(remaining)))
            positions.append(float(t[peak]))
            remaining[numpy.abs(t - t[peak]) < 2 * width] = 0
        for position in positions:
            nearest = int(numpy.argmin(numpy.abs(t - position)))
            guesses.append((position, width, float(departure[nearest]) or 1e-3))
    for position, width, height in guesses:
        if profile == "gaussian":
            component = models.Gaussian1D(amplitude=height, mean=position, stddev=width,
                                          bounds={"mean": (-1.2, 1.2), "stddev": (1e-4, 2.0)})
        else:
            component = models.Voigt1D(x_0=position, amplitude_L=height, fwhm_L=width, fwhm_G=width * FWHM_PER_SIGMA,
                                       bounds={"x_0": (-1.2, 1.2), "fwhm_L": (1e-4, 4.0), "fwhm_G": (1e-4, 4.0)})
        result = component if result is None else result + component
    return result


def _fit(model, t, f, scaled_sigma, most=None):
    """``model`` fitted to ``f``. ``most``, for a refit that starts from the
    best fit: it stops after so many looks, and what it has is taken."""
    from astropy.modeling import fitting
    from astropy.utils.exceptions import AstropyUserWarning

    fitter = fitting.TRFLSQFitter(calc_uncertainties=most is None)
    weights = None if scaled_sigma is None else 1.0 / scaled_sigma
    with warnings.catch_warnings():
        # Whether it converged is asked below, and said; a refit cut short is no news, 200 times over.
        warnings.simplefilter("ignore", AstropyUserWarning)
        best = fitter(model, t, f, weights=weights, maxiter=most or 5000)
    status = (fitter.fit_info or {}).get("status")
    if status is not None and (status < 0 or status == 0 and most is None):
        raise Failure("fitDiverged", f"The fit did not converge: {(fitter.fit_info or {}).get('message', '')}".strip())
    return best


def _component(model, index, continuum):
    """The ``index``-th line component of the compound model."""
    offset = 0 if continuum == "none" else 1
    if not hasattr(model, "n_submodels") or model.n_submodels == 1:
        return model
    return model[index + offset]


def _continuum(model, continuum):
    return model[0] if hasattr(model, "n_submodels") and model.n_submodels > 1 else model


def _derived(model, components, profile, continuum, xs, ys, x0):
    """Each component's centre, FWHM, peak and flux, in the source's units."""
    values = []
    for index in range(components):
        component = _component(model, index, continuum)
        if profile == "gaussian":
            centre = float(component.mean.value)
            fwhm = FWHM_PER_SIGMA * float(component.stddev.value)
            peak = float(component.amplitude.value)
            area = peak * float(component.stddev.value) * math.sqrt(2.0 * math.pi)
        else:
            centre = float(component.x_0.value)
            lorentz, gauss = float(component.fwhm_L.value), float(component.fwhm_G.value)
            # Olivero & Longbothum (1977): good to 0.02 %.
            fwhm = 0.5346 * lorentz + math.sqrt(0.2166 * lorentz ** 2 + gauss ** 2)
            peak = float(component(component.x_0.value))
            # A Voigt profile's area is its Lorentzian's: amplitude_L × π × fwhm_L / 2.
            area = float(component.amplitude_L.value) * math.pi * lorentz / 2.0
        values.append({"centre": x0 + centre * xs, "fwhm": fwhm * xs, "amplitude": peak * ys, "flux": area * xs * ys})
    return values


def _uncertainties(best, t, f, scaled_sigma, components, profile, continuum, xs, ys, x0, draws, seed):
    """Each derived value's σ: the spread of refits to ``draws`` Monte Carlo
    draws of the errors; with none, of values drawn from the fit's
    covariance. Seeded by the run, so a run gives the same σ again."""
    import numpy

    rng = seeded_rng(seed)
    samples = []
    failed = 0
    best_centres = [c["centre"] for c in _derived(best, components, profile, continuum, xs, ys, x0)]

    def matched(derived):
        if components <= 1:
            return derived
        perm = min(itertools.permutations(range(components)),
                   key=lambda order: sum(abs(derived[j]["centre"] - best_centres[i]) for i, j in enumerate(order)))
        return [derived[j] for j in perm]

    if draws > 0:
        for _ in range(draws):
            noisy = f + rng.normal(0.0, scaled_sigma)
            try:
                refit = _fit(best.copy(), t, noisy, scaled_sigma, most=REFIT_LOOKS)
            except Exception:
                failed += 1
                continue
            samples.append(matched(_derived(refit, components, profile, continuum, xs, ys, x0)))
    else:
        covariance = getattr(getattr(best, "cov_matrix", None), "cov_matrix", None)
        if covariance is not None:
            centre = numpy.array(best.parameters)
            free = [name for name in best.param_names if not best.fixed[name] and not best.tied[name]]
            positions = [best.param_names.index(name) for name in free]
            for drawn in rng.multivariate_normal(centre[positions], covariance, size=500):
                trial = best.copy()
                parameters = numpy.array(best.parameters)
                parameters[positions] = drawn
                trial.parameters = parameters
                # A draw past zero width is no line: its σ would count a negative FWHM and flux.
                if any(value <= 0 for name, value in zip(trial.param_names, parameters)
                       if name.startswith(("stddev", "fwhm"))):
                    continue
                samples.append(matched(_derived(trial, components, profile, continuum, xs, ys, x0)))
    spreads = []
    for index in range(components):
        spread = {}
        for key in ("centre", "fwhm", "amplitude", "flux"):
            drawn = [sample[index][key] for sample in samples]
            spread[key] = float(numpy.std(drawn, ddof=1)) if len(drawn) > 1 else None
        spreads.append(spread)
    return spreads, failed


# MARK: - Its known answer

# A Gaussian of peak 2, σ 1.5 Å at 6563 Å on the continuum 1 + 0.01 (x − 6563),
# without noise: the fit gives back exactly what made it.
@case("spec_fit_line_profile", ["numpy", "scipy", "astropy"],
      {"centre": 6563.0, "fwhm": 1.5 * FWHM_PER_SIGMA, "amplitude": 2.0, "flux": 2.0 * 1.5 * math.sqrt(2.0 * math.pi)},
      rel=1e-5)
def _known_answer():
    import numpy

    x = numpy.linspace(6543.0, 6583.0, 401)
    y = 1.0 + 0.01 * (x - 6563.0) + 2.0 * numpy.exp(-0.5 * ((x - 6563.0) / 1.5) ** 2)
    found = fit_profile(x, y, numpy.full_like(x, 0.01), draws=0, seed="known")
    component = found["components"][0]
    return {key: component[key] for key in ("centre", "fwhm", "amplitude", "flux")}
