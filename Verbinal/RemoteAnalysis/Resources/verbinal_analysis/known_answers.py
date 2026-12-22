# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""The known-answer test (plan 55, layer 3): small computations whose
answers are known exactly, run where the analyses run.

An import that works can still compute wrongly — a numpy-2 ABI break in an
old scipy fails only when called. Each package the analyses need computes
one known answer here, and each recipe adds its own on a synthetic input
with known truth (``CASES``, which a recipe module extends).
"""

import math

#: Every case: (name, needs, compute, expected, relative tolerance, what it blames).
CASES = []


def case(name, needs, expected, rel=1e-9, blames=None):
    """Registers ``compute`` as a case: it returns a dict of the same keys
    as ``expected``. ``blames`` is what a wrong answer is the fault of
    (plan 59 Q1): the package a case tests, or, by default, the case's own
    name — a recipe's case is named for its analysis and blames the recipe,
    never the packages it needs, which their own cases answer for."""
    def register(compute):
        CASES.append((name, tuple(needs), compute, expected, rel, blames or name))
        return compute
    return register


def blames_of(name):
    """What the case ``name`` blames, as a list: the one rule the runner
    and the app read (a wrong or failed answer carries it too; one that
    is right or skipped blames nothing)."""
    for case_name, *rest in CASES:
        if case_name == name:
            return [rest[4] if len(rest) > 4 else case_name]
    return [name]


def _close(got, expected, rel):
    try:
        if isinstance(expected, (list, tuple)):
            return len(got) == len(expected) and all(_close(g, e, rel) for g, e in zip(got, expected))
        return math.isclose(float(got), float(expected), rel_tol=rel, abs_tol=rel * 1e-12)
    except (TypeError, ValueError):
        return False


def _sayable(value):
    """``value`` as the answer's JSON can hold it: NaN and infinity as words."""
    if isinstance(value, (list, tuple)):
        return [_sayable(item) for item in value]
    if isinstance(value, float) and not math.isfinite(value):
        return str(value)
    return value


def run(cases=None, missing=()):
    """Runs ``cases`` (all of them by default). A case whose package is in
    ``missing`` is skipped, saying which: the environment check already
    names it, and its absence is not a wrong answer."""
    results = []
    for name, needs, compute, expected, rel, *rest in (CASES if cases is None else cases):
        blames = [rest[0] if rest else name]
        absent = [package for package in needs if package in missing]
        if absent:
            results.append({"name": name, "status": "skipped", "needs": absent})
            continue
        try:
            got = compute()
            wrong = {key: {"expected": value, "got": _sayable(got.get(key))} for key, value in expected.items()
                     if key not in got or not _close(got[key], value, rel)}
        except Exception as error:
            results.append({"name": name, "status": "error", "error": f"{type(error).__name__}: {error}", "blames": blames})
            continue
        if wrong:
            results.append({"name": name, "status": "wrong", "wrong": wrong, "blames": blames})
        else:
            results.append({"name": name, "status": "ok"})
    return {
        "cases": results,
        "passed": sum(1 for r in results if r["status"] == "ok"),
        "failed": sum(1 for r in results if r["status"] in ("wrong", "error")),
        "skipped": sum(1 for r in results if r["status"] == "skipped"),
    }


# MARK: - One known answer per package the analyses need

@case("numpy.linalg.solve", ["numpy"], {"x": [2.0, 3.0]}, blames="numpy")
def _numpy():
    import numpy
    solved = numpy.linalg.solve(numpy.array([[3.0, 1.0], [1.0, 2.0]]), numpy.array([9.0, 8.0]))
    return {"x": [float(v) for v in solved]}


@case("scipy.optimize.least_squares", ["numpy", "scipy"], {"slope": 2.0, "intercept": 1.0}, rel=1e-7, blames="scipy")
def _scipy():
    import numpy
    from scipy.optimize import least_squares
    x = numpy.linspace(0.0, 10.0, 21)
    y = 2.0 * x + 1.0
    fit = least_squares(lambda p: p[0] * x + p[1] - y, [0.0, 0.0])
    return {"slope": float(fit.x[0]), "intercept": float(fit.x[1])}


# 1 Jy at 5500 Å is c / λ² × 10⁻²³ erg s⁻¹ cm⁻² Å⁻¹ — the value Verbinal's
# own FluxUnit test asserts, so the two engines' units agree.
@case("astropy.units.spectral_density", ["numpy", "astropy"], {"flam": 2.99792458e-5 / 5500.0 ** 2}, blames="astropy")
def _astropy():
    from astropy import units
    flam = (1 * units.Jy).to(units.erg / units.s / units.cm ** 2 / units.AA,
                             equivalencies=units.spectral_density(5500 * units.AA))
    return {"flam": float(flam.value)}


# A Gaussian of depth 0.5 and σ 2 Å below a continuum of 1: its equivalent
# width is 0.5 × 2 × √(2π) Å; an emission Gaussian at 6563 Å centres there.
@case("specutils.analysis", ["numpy", "astropy", "specutils"],
      {"equivalentWidth": 0.5 * 2.0 * math.sqrt(2.0 * math.pi), "centroid": 6563.0}, rel=1e-6, blames="specutils")
def _specutils():
    import numpy
    from astropy import units
    from specutils import Spectrum, SpectralRegion
    from specutils.analysis import centroid, equivalent_width
    wave = numpy.arange(6503.0, 6623.0, 0.01)
    profile = numpy.exp(-0.5 * ((wave - 6563.0) / 2.0) ** 2)
    absorption = Spectrum(flux=(1.0 - 0.5 * profile) * units.Jy, spectral_axis=wave * units.AA)
    emission = Spectrum(flux=profile * units.Jy, spectral_axis=wave * units.AA)
    region = SpectralRegion(6533.0 * units.AA, 6593.0 * units.AA)
    width = equivalent_width(absorption, continuum=1 * units.Jy, regions=region)
    return {"equivalentWidth": float(width.to(units.AA).value),
            "centroid": float(centroid(emission, region).to(units.AA).value)}


# A flat image of 1 inside a circle of radius 10 wholly on it: the exact
# overlap gives π r².
@case("photutils.aperture", ["numpy", "photutils"], {"sum": math.pi * 100.0}, rel=1e-9, blames="photutils")
def _photutils():
    import numpy
    from photutils.aperture import CircularAperture, aperture_photometry
    table = aperture_photometry(numpy.ones((100, 100)), CircularAperture((50.0, 50.0), r=10.0), method="exact")
    return {"sum": float(table["aperture_sum"][0])}
