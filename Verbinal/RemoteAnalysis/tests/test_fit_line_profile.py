# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Fit line profile against synthetic truth (plan 55 2.5). These need
numpy, scipy and astropy: they run where the analyses run, on the compute
image, through Verbinal (D9), and are skipped elsewhere."""

import json
import math
import os
import unittest
import warnings

import support

HAVE_SCIENCE = support.have("numpy", "astropy", "scipy")
if HAVE_SCIENCE:
    import numpy

from verbinal_analysis import envelope

if HAVE_SCIENCE:
    from verbinal_analysis.recipes import spec_fit_line_profile as recipe

FWHM = 2.0 * math.sqrt(2.0 * math.log(2.0))


def gaussian(x, peak, centre, sigma):
    return peak * numpy.exp(-0.5 * ((x - centre) / sigma) ** 2)


class _source:
    """What a remedy needs of a source: the unit its axis is said in."""

    def __init__(self, unit):
        self.x_said = unit


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class FitLineProfileTests(unittest.TestCase):
    def setUp(self):
        self.x = numpy.linspace(6543.0, 6583.0, 401)

    def test_a_noiseless_gaussian_on_a_slope_is_given_back(self):
        y = 1.0 + 0.01 * (self.x - 6563.0) + gaussian(self.x, 2.0, 6563.0, 1.5)
        found = recipe.fit_profile(self.x, y, numpy.full_like(self.x, 0.01), draws=0)
        component = found["components"][0]
        self.assertAlmostEqual(component["centre"], 6563.0, places=6)
        self.assertAlmostEqual(component["fwhm"], 1.5 * FWHM, places=6)
        self.assertAlmostEqual(component["amplitude"], 2.0, places=6)
        self.assertAlmostEqual(component["flux"], 2.0 * 1.5 * math.sqrt(2 * math.pi), places=5)
        self.assertLess(found["chi2r"], 1e-6)

    def test_an_absorption_line_has_a_negative_peak_and_flux(self):
        y = 1.0 - gaussian(self.x, 0.6, 6560.0, 1.0)
        found = recipe.fit_profile(self.x, y, numpy.full_like(self.x, 0.01), continuum="constant", draws=0)
        component = found["components"][0]
        self.assertAlmostEqual(component["centre"], 6560.0, places=5)
        self.assertAlmostEqual(component["amplitude"], -0.6, places=5)
        self.assertAlmostEqual(component["flux"], -0.6 * 1.0 * math.sqrt(2 * math.pi), places=5)

    def test_two_blended_components_are_told_apart(self):
        y = 1.0 + gaussian(self.x, 1.0, 6558.0, 1.2) + gaussian(self.x, 0.7, 6566.0, 1.6)
        found = recipe.fit_profile(self.x, y, numpy.full_like(self.x, 0.005), components=2, draws=0,
                                   centres=[6557.5, 6566.5])
        centres = sorted(c["centre"] for c in found["components"])
        self.assertAlmostEqual(centres[0], 6558.0, places=4)
        self.assertAlmostEqual(centres[1], 6566.0, places=4)

    def test_a_noiseless_voigt_is_given_back_with_its_area(self):
        from astropy.modeling import models
        truth = models.Voigt1D(x_0=6563.0, amplitude_L=1.5, fwhm_L=1.2, fwhm_G=2.0)
        y = 0.5 + truth(self.x)
        found = recipe.fit_profile(self.x, y, numpy.full_like(self.x, 0.001), profile="voigt",
                                   continuum="constant", draws=0)
        component = found["components"][0]
        self.assertAlmostEqual(component["centre"], 6563.0, places=5)
        expected_fwhm = 0.5346 * 1.2 + math.sqrt(0.2166 * 1.2 ** 2 + 2.0 ** 2)
        self.assertAlmostEqual(component["fwhm"], expected_fwhm, places=4)
        self.assertAlmostEqual(component["flux"], 1.5 * math.pi * 1.2 / 2.0, places=4)

    def test_a_flux_near_1e_21_fits_because_the_fit_is_scaled(self):
        # The guide's case: amplitudes near 1e-21 beside wavelengths near 5 μm diverged unscaled.
        x = numpy.linspace(4.98, 5.02, 201)
        y = 2e-21 + gaussian(x, 5e-21, 5.0, 0.002)
        found = recipe.fit_profile(x, y, numpy.full_like(x, 1e-23), draws=0)
        component = found["components"][0]
        self.assertAlmostEqual(component["centre"], 5.0, places=7)
        self.assertAlmostEqual(component["amplitude"] / 5e-21, 1.0, places=5)

    def test_without_an_error_column_sigma_comes_from_the_scatter_and_says_so(self):
        rng = numpy.random.default_rng(3)
        y = 1.0 + gaussian(self.x, 1.0, 6563.0, 1.5) + rng.normal(0, 0.02, self.x.size)
        found = recipe.fit_profile(self.x, y, None, draws=50, seed="s")
        self.assertIn("noErrorColumn", [code for code, *_ in found["warnings"]])
        self.assertAlmostEqual(found["chi2r"], 1.0, places=1)
        centre_sigma = found["components"][0]["centre_sigma"]
        self.assertIsNotNone(centre_sigma)
        self.assertTrue(0 < centre_sigma < 0.5, centre_sigma)

    def test_sigma_holds_the_truth_within_it_most_of_the_time(self):
        # Calibration in small: over 30 noisy draws, the centre is within 1σ about 68 % of the time.
        inside = 0
        trials = 30
        for trial in range(trials):
            rng = numpy.random.default_rng(100 + trial)
            y = 1.0 + gaussian(self.x, 0.5, 6563.0, 1.5) + rng.normal(0, 0.05, self.x.size)
            found = recipe.fit_profile(self.x, y, numpy.full_like(self.x, 0.05), draws=60, seed=str(trial))
            component = found["components"][0]
            if abs(component["centre"] - 6563.0) <= component["centre_sigma"]:
                inside += 1
        self.assertGreaterEqual(inside, 13, f"{inside} of {trials} within 1σ")
        self.assertLessEqual(inside, 27, f"{inside} of {trials} within 1σ")

    # MARK: - A σ that says how far to trust it (plan 59 1.2, S1)

    def _blend(self, seed, noise=0.02):
        """Two lines 3 Å apart, fitted with one Gaussian: the model cannot
        describe them, as live with Betelgeuse's Hα (χ²ᵣ 666.7)."""
        rng = numpy.random.default_rng(seed)
        truth = 1.0 + gaussian(self.x, 1.0, 6561.5, 1.2) + gaussian(self.x, 1.0, 6564.5, 1.2)
        return truth + rng.normal(0, noise, self.x.size)

    def test_a_blend_fitted_with_one_line_widens_sigma_and_says_what_to_do(self):
        found = recipe.fit_profile(self.x, self._blend(1), numpy.full_like(self.x, 0.02), draws=40, seed="b")
        codes = [code for code, *_ in found["warnings"]]
        self.assertIn("poorFit", codes)
        self.assertGreater(found["sigma_scale"], 3.0, "σ widened by √χ²ᵣ")
        component = found["components"][0]
        self.assertAlmostEqual(component["centre_sigma"], component["centre_errors_sigma"] * found["sigma_scale"])
        remedies = [r["code"] for r in recipe.remedies("poorFit", found, {"components": 1, "profile": "gaussian"},
                                                      _source("Angstrom"))]
        self.assertEqual(remedies, ["moreComponents", "voigt", "narrowBand", "errorsAlone"])
        two = recipe.remedies("poorFit", found, {"components": 1}, _source("Angstrom"))[0]
        self.assertEqual(two["set"], {"components": 2})
        self.assertTrue(two["run"])
        self.assertEqual(recipe.remedies("poorFit", found, {"components": 3, "profile": "voigt"}, _source("Angstrom"))[-1]["code"],
                         "errorsAlone", "no more components than 3, no Voigt for a Voigt")

    def test_a_widened_sigma_holds_the_truth_about_as_often_as_it_should(self):
        # Over noisy blends fitted with one line, the centre of light is within the widened σ near 68 % of the time;
        # the errors' own σ, far less often.
        widened, own, trials = 0, 0, 30
        for trial in range(trials):
            found = recipe.fit_profile(self.x, self._blend(200 + trial), numpy.full_like(self.x, 0.02), draws=30,
                                       seed=str(trial))
            component = found["components"][0]
            # Widened by √χ²ᵣ and no more.
            self.assertAlmostEqual(found["sigma_scale"], math.sqrt(found["chi2r"]))
            self.assertAlmostEqual(component["centre_sigma"], component["centre_errors_sigma"] * found["sigma_scale"])
            miss = abs(component["centre"] - 6563.0)
            widened += miss <= component["centre_sigma"]
            own += miss <= component["centre_errors_sigma"]
        self.assertGreaterEqual(widened, 13, f"{widened} of {trials} within the widened σ")
        self.assertLess(own, widened)

    def test_a_good_fit_says_nothing_and_keeps_its_sigma(self):
        rng = numpy.random.default_rng(5)
        y = 1.0 + gaussian(self.x, 1.0, 6563.0, 1.5) + rng.normal(0, 0.02, self.x.size)
        found = recipe.fit_profile(self.x, y, numpy.full_like(self.x, 0.02), draws=30, seed="g")
        self.assertEqual([code for code, *_ in found["warnings"]], [])
        self.assertEqual(found["sigma_scale"], 1.0)
        component = found["components"][0]
        self.assertEqual(component["centre_sigma"], component["centre_errors_sigma"])

    def test_errors_ten_times_too_large_are_said(self):
        rng = numpy.random.default_rng(6)
        y = 1.0 + gaussian(self.x, 1.0, 6563.0, 1.5) + rng.normal(0, 0.02, self.x.size)
        found = recipe.fit_profile(self.x, y, numpy.full_like(self.x, 0.2), draws=20, seed="t")
        self.assertIn("errorsTooLarge", [code for code, *_ in found["warnings"]])
        self.assertEqual(found["sigma_scale"], 1.0, "automatic widens, never narrows")
        self.assertEqual([r["set"] for r in recipe.remedies("errorsTooLarge", found, {}, _source("Angstrom"))],
                         [{"sigmaFrom": "scaled"}])

    def test_each_sigma_from_gives_what_it_says(self):
        y = self._blend(7)
        errors = numpy.full_like(self.x, 0.02)
        kept = recipe.fit_profile(self.x, y, errors, draws=20, seed="e", sigmaFrom="errors")
        self.assertEqual(kept["sigma_scale"], 1.0)
        self.assertIn("poorFitErrorsKept", [code for code, *_ in kept["warnings"]])
        self.assertEqual([r["code"] for r in recipe.remedies("poorFitErrorsKept", kept, {"components": 3, "profile": "voigt"},
                                                            _source("Angstrom"))][-1], "widenSigma")
        scaled = recipe.fit_profile(self.x, y, errors, draws=20, seed="e", sigmaFrom="scaled")
        self.assertAlmostEqual(scaled["sigma_scale"], math.sqrt(scaled["chi2r"]))
        rng = numpy.random.default_rng(8)
        good = 1.0 + gaussian(self.x, 1.0, 6563.0, 1.5) + rng.normal(0, 0.02, self.x.size)
        narrowed = recipe.fit_profile(self.x, good, numpy.full_like(self.x, 0.2), draws=20, seed="n", sigmaFrom="scaled")
        self.assertLess(narrowed["sigma_scale"], 1.0, "scaled follows the misfit either way")
        with self.assertRaises(envelope.InvalidInput) as caught:
            recipe.fit_profile(self.x, y, errors, sigmaFrom="hope")
        self.assertEqual(caught.exception.input, "sigmaFrom")

    def test_a_run_answers_the_errors_own_sigma_and_the_remedies_beside_its_warning(self):
        result = self._run_with_flux_unit("Jy", values=self._blend(9), draws=20)
        self.assertGreater(result.values["sigmaScale"]["value"], 1.0)
        self.assertIn("centreErrorSigma_1", result.values)
        warning = next(w for w in result.warnings if w["code"] == "poorFit")
        self.assertEqual(warning["remedies"][0]["code"], "moreComponents")
        self.assertEqual(warning["remedies"][2]["band"]["unit"], "Angstrom")

    def test_what_it_cannot_fit_it_refuses_naming_the_input(self):
        with self.assertRaises(envelope.InvalidInput) as caught:
            recipe.fit_profile(self.x[:6], self.x[:6], None, components=2)
        self.assertEqual(caught.exception.input, "band")
        with self.assertRaises(envelope.InvalidInput) as caught:
            recipe.fit_profile(self.x, self.x, None, centres=[7000.0])
        self.assertEqual(caught.exception.input, "centres")

    def test_a_run_reads_the_apps_table_and_keeps_its_profile_as_a_product(self):
        workdir = support.scratch(self, "verbinal-fit-")
        y = 1e-15 * (1.0 + gaussian(self.x, 2.0, 6563.0, 1.5))
        unit = "erg s-1 cm-2 Angstrom-1"
        text = support.ecsv([("wavelength", "Angstrom"), ("flux", unit), ("uncertainty", unit)],
                            [self.x, y, numpy.full_like(self.x, 1e-17)], meta={"object": "HD 1"})
        support.write_input(workdir, "r1", text)
        request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "x1d.fits"}],
                   "parameters": {"components": 1, "profile": "gaussian", "continuum": "linear",
                                  "centres": [], "draws": 40}}
        result = recipe.run(request, workdir)
        self.assertAlmostEqual(result.values["centre_1"]["value"], 6563.0, places=3)
        self.assertEqual(result.values["centre_1"]["unit"], "Angstrom")
        self.assertIn("erg", result.values["amplitude_1"]["unit"])
        self.assertNotIn("Angstrom", result.values["flux_1"]["unit"], "Å × Å⁻¹ cancels in a line flux")
        self.assertIn("sigma", result.values["flux_1"])
        self.assertEqual(set(result.series), {"model", "residuals"})
        product = result.products["profile"]
        self.assertEqual(product, "products/r1_profile.ecsv")
        from astropy.table import Table
        table = Table.read(os.path.join(workdir, product), format="ascii.ecsv")
        self.assertEqual(table.colnames[0], "wavelength")
        self.assertIn("component_1", table.colnames)
        self.assertEqual(table.meta["object"], "HD 1", "what the source is goes with its product")
        self.assertEqual(json.loads(json.dumps(table.meta["parameters"]))["draws"], 40)

    def _run_with_flux_unit(self, unit, meta=None, values=None, draws=0):
        """A run on the app's table whose flux column says ``unit``."""
        workdir = support.scratch(self, "verbinal-fit-")
        y = 1.0 + gaussian(self.x, 2.0, 6563.0, 1.5) if values is None else values
        text = support.ecsv([("wavelength", "Angstrom"), ("flux", unit), ("uncertainty", unit)],
                            [self.x, y, numpy.full_like(self.x, 0.01 if values is None else 0.02)], meta=meta)
        support.write_input(workdir, "r1", text)
        request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "spec-0520.fits"}],
                   "parameters": {"draws": draws}}
        return recipe.run(request, workdir)

    def test_a_flux_unit_astropy_cannot_read_is_a_label_never_a_traceback(self):
        """Plan 59 1.1 (S3): SDSS's `1E-17 erg/cm^2/s/Ang`, as it came before
        the app wrote units from what they are, failed with astropy's
        ValueError; now the values come, in the file's own unit."""
        import astropy.units as u
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", category=u.UnitsWarning)  # astropy's own words on a unit it cannot read
            result = self._run_with_flux_unit("1E-17 erg/cm^2/s/Ang")
        self.assertAlmostEqual(result.values["centre_1"]["value"], 6563.0, places=3)
        self.assertEqual(result.values["amplitude_1"]["unit"], "1E-17 erg/cm^2/s/Ang")
        self.assertEqual(result.values["flux_1"]["unit"], "1E-17 erg/cm^2/s/Ang Angstrom")

    def test_a_unit_verbinal_does_not_know_comes_as_none_and_is_said_as_the_file_says(self):
        result = self._run_with_flux_unit(None, meta={"flux_unit_text": "Counts/s"})
        self.assertEqual(result.values["amplitude_1"]["unit"], "Counts/s")
        self.assertEqual(result.values["flux_1"]["unit"], "Counts/s Angstrom")

    def test_sdss_s_unit_as_the_app_writes_it_is_a_physical_line_flux(self):
        result = self._run_with_flux_unit("1e-17 erg / (s cm2 Angstrom)")
        import astropy.units as u
        self.assertTrue(u.Unit(result.values["flux_1"]["unit"]).is_equivalent(u.erg / u.s / u.cm ** 2),
                        result.values["flux_1"]["unit"])

    def test_its_code_as_python_gives_the_runs_own_values(self):
        """Show Code's As Python (plan 55 2.9.2): the input read as the script
        reads it, the function called with the values written out, a centre in
        nm converted by astropy, the run's seed — the run's numbers exactly."""
        import astropy.units as u
        from verbinal_analysis import inputs
        workdir = support.scratch(self, "verbinal-python-")
        y = 1.0 + gaussian(self.x, 2.0, 6563.0, 1.5) + numpy.random.default_rng(3).normal(0, 0.02, self.x.size)
        text = support.ecsv([("wavelength", "Angstrom"), ("flux", None), ("uncertainty", None)],
                            [self.x, y, numpy.full_like(self.x, 0.02)])
        support.write_input(workdir, "r2", text)
        request = {"runID": "r2", "inputs": [{"table": "runs/r2/inputs/0.ecsv", "name": "x1d.fits"}],
                   "parameters": {"components": 1, "profile": "gaussian", "continuum": "linear",
                                  "centres": [6562.5], "draws": 30}}
        ran = recipe.run(request, workdir).values

        spectrum = inputs.spectrum({"inputs": [{"table": "runs/r2/inputs/0.ecsv"}]}, workdir)
        found = recipe.fit_profile(
            spectrum.x, spectrum.flux, spectrum.sigma,
            components=1,
            profile="gaussian",
            continuum="linear",
            centres=u.Quantity([656.25], "nm").to_value(spectrum.x_unit, equivalencies=u.spectral()),
            draws=30,
            seed="r2",
        )
        again = recipe.measured(found, spectrum)
        self.assertEqual(set(again), set(ran))
        for name, (value, sigma, unit) in again.items():
            self.assertAlmostEqual(value, ran[name]["value"], places=9, msg=name)
            if sigma is not None:
                self.assertAlmostEqual(sigma, ran[name]["sigma"], places=9, msg=f"{name}: the same draws")

    def test_its_known_answer_is_registered_and_right(self):
        from verbinal_analysis import known_answers
        report = known_answers.run([c for c in known_answers.CASES if c[0] == "spec_fit_line_profile"])
        self.assertEqual(report["cases"], [{"name": "spec_fit_line_profile", "status": "ok"}])


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class FindingTheLineTests(unittest.TestCase):
    """Without starting centres the fit finds the line itself, however little of the band it fills."""

    def found(self, profile, width, channels, trials=25):
        right = 0
        for trial in range(trials):
            rng = numpy.random.default_rng(trial)
            x = numpy.arange(channels, dtype=float)
            centre, sign = rng.uniform(0.25, 0.75) * channels, rng.choice([-1, 1])
            y = 10 + sign * gaussian(x, 1.0, centre, width / FWHM) + rng.normal(0, 0.1, channels)
            component = recipe.fit_profile(x, y, numpy.full(channels, 0.1), profile=profile, draws=0)["components"][0]
            right += abs(component["centre"] - centre) < width / 2 and 0.5 < component["fwhm"] / width < 2.0
        return right

    def test_a_line_of_any_width_is_found(self):
        for profile in ("gaussian", "voigt"):
            for width in (3, 6, 20, 200, 600):
                self.assertEqual(self.found(profile, width, 2000), 25, f"{profile}, {width} channels")

    def test_two_narrow_lines_far_apart_are_both_found(self):
        for trial in range(15):
            rng = numpy.random.default_rng(trial)
            x = numpy.arange(2000, dtype=float)
            y = 5 + gaussian(x, 1.0, 420.0, 2.0) - gaussian(x, 0.8, 1510.0, 3.0) + rng.normal(0, 0.08, 2000)
            found = recipe.fit_profile(x, y, numpy.full(2000, 0.08), components=2, draws=0)
            first, second = sorted(component["centre"] for component in found["components"])
            self.assertAlmostEqual(first, 420.0, delta=2.0, msg=str(trial))
            self.assertAlmostEqual(second, 1510.0, delta=2.0, msg=str(trial))


if __name__ == "__main__":
    unittest.main()
