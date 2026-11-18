# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Baseline (plan 66 P2), against answers known without the code: a known
polynomial under a line, recovered within the noise; numpy's ``polyfit`` on
the same channels, an independent fit; the line found by clipping when no
window is given; and the product, carrying what its source is."""

import os
import shutil
import tempfile
import unittest

import support  # noqa: F401

try:
    import numpy
    import astropy  # noqa: F401
    HAVE_SCIENCE = True
except ImportError:
    HAVE_SCIENCE = False

from verbinal_analysis import envelope

if HAVE_SCIENCE:
    from verbinal_analysis import inputs
    from verbinal_analysis.recipes import spec_baseline as recipe


def truth(x):
    return 0.3 + 0.8 * (x - 230.53) - 2.0 * (x - 230.53) ** 2


def line(x):
    return 5.0 * numpy.exp(-0.5 * ((x - 230.538) / 0.002) ** 2)


def table_text(x, flux, sigma=None, meta=None):
    lines = ["# %ECSV 1.0", "# ---", "# datatype:",
             "# - {name: frequency, unit: GHz, datatype: float64}",
             "# - {name: flux, datatype: float64}"]
    if sigma is not None:
        lines.append("# - {name: uncertainty, datatype: float64}")
    if meta:
        lines += ["# meta:"] + [f"#   {key}: {value}" for key, value in meta.items()]
    lines += ["# schema: astropy-2.0", "frequency flux" + (" uncertainty" if sigma is not None else "")]
    for index, (a, b) in enumerate(zip(x, flux)):
        lines.append(f"{float(a)!r} {float(b)!r}" + (f" {float(sigma[index])!r}" if sigma is not None else ""))
    return "\n".join(lines) + "\n"


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy and astropy: runs on the compute image")
class BaselineTests(unittest.TestCase):
    def setUp(self):
        self.x = numpy.linspace(230.50, 230.56, 1201)
        self.noise = numpy.random.default_rng(66).normal(0.0, 0.05, self.x.size)
        self.y = truth(self.x) + line(self.x) + self.noise
        self.window = [[230.528, 230.548]]

    def test_a_known_polynomial_is_recovered_with_the_line_left_out(self):
        found = recipe.fit_baseline(self.x, self.y, None, order=2, exclude=self.window)
        outside = (self.x < 230.528) | (self.x > 230.548)
        self.assertEqual(found["channels"], int(outside.sum()))
        # Within the noise: σ/√n of the channels fitted, a few times over.
        self.assertLess(float(numpy.max(numpy.abs(found["baseline"] - truth(self.x)))), 5 * 0.05 / numpy.sqrt(outside.sum()) * 4)
        self.assertAlmostEqual(found["rms"], 0.05, delta=0.005)
        # numpy's polyfit, on the same channels: the same polynomial.
        independent = numpy.polyval(numpy.polyfit(self.x[outside] - 230.53, self.y[outside], 2), self.x - 230.53)
        numpy.testing.assert_allclose(found["baseline"], independent, rtol=0, atol=1e-9)
        numpy.testing.assert_allclose(found["subtracted"], self.y - found["baseline"], rtol=0, atol=1e-12)

    def test_without_windows_the_line_is_found_by_clipping(self):
        found = recipe.fit_baseline(self.x, self.y, None, order=2)
        peak = int(numpy.argmin(numpy.abs(self.x - 230.538)))
        self.assertFalse(found["fitted"][peak], "the line left out")
        self.assertTrue(found["fitted"][0] and found["fitted"][-1], "the ends fitted")
        self.assertLess(float(numpy.max(numpy.abs(found["baseline"] - truth(self.x)))), 0.02)

    def test_errors_weight_the_fit(self):
        sigma = numpy.where(self.x < 230.53, 0.02, 0.2)
        found = recipe.fit_baseline(self.x, self.y, sigma, order=1, exclude=self.window)
        outside = (self.x < 230.528) | (self.x > 230.548)
        weighted = numpy.polyval(numpy.polyfit(self.x[outside] - 230.53, self.y[outside], 1, w=1 / sigma[outside]),
                                 self.x - 230.53)
        numpy.testing.assert_allclose(found["baseline"], weighted, rtol=0, atol=1e-9)
        numpy.testing.assert_array_equal(found["subtracted_sigma"], sigma, "each channel's own σ kept")

    # MARK: - Windows that hold nothing (plan 68 T1)

    def test_a_window_off_the_spectrum_is_said_and_the_others_still_left_out(self):
        # 654.5–656 is Hα in nm, typed on a spectrum in GHz: it holds none of its channels.
        found = recipe.fit_baseline(self.x, self.y, None, order=2, exclude=self.window + [[654.5, 656.0]])
        outside = (self.x < 230.528) | (self.x > 230.548)
        self.assertEqual(found["channels"], int(outside.sum()), "the window on the spectrum is still left out")
        empty = [w for w in found["warnings"] if w[0] == "emptyWindow"]
        self.assertEqual(len(empty), 1, found["warnings"])
        self.assertEqual(empty[0][2], {"lower": 654.5, "upper": 656.0})
        self.assertIn("654.5–656", empty[0][1])

    def test_windows_that_all_hold_none_of_the_spectrum_are_refused(self):
        # Fitted through the line, as the windows were typed in another unit: no answer at all.
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.fit_baseline(self.x, self.y, None, order=2, exclude=[[654.5, 656.0], [486.0, 486.3]])
        self.assertEqual(raised.exception.input, "exclude")

    # MARK: - Clipping, as it can and cannot find a line (plan 68 T4)

    def test_a_lines_wings_below_the_clip_are_left_out_with_it(self):
        # A line of peak 1 and σ 1.67 channels on the known polynomial, noise 0.01, no windows, over
        # 101 channels. At 4 channels from the centre (0.057) the line is clipped; at 5 (0.011) it is
        # under 3σ and kept, and the baseline at the line rises by about 2.25 × the wing's flux / N
        # (order 2, the line in the middle: 6e-4). Grown by a channel, the wing left in is a seventh
        # of it (1e-4). The bias is the mean over draws of the noise, whose own scatter (1.6e-3 a
        # draw) averages to 5e-5 over 1000.
        x = 230.50 + 0.0001 * numpy.arange(101)
        centre = 50
        line = numpy.exp(-0.5 * ((x - x[centre]) / 0.000167) ** 2)
        rng = numpy.random.default_rng(68)
        errors = []
        for _ in range(1000):
            y = truth(x) + line + rng.normal(0.0, 0.01, x.size)
            found = recipe.fit_baseline(x, y, None, order=2)
            errors.append(found["baseline"][centre] - truth(x)[centre])
        bias = float(numpy.mean(errors))
        print(f"\nwings: the baseline's bias at the line {bias:.3g} ± {float(numpy.std(errors)) / numpy.sqrt(len(errors)):.2g}")
        self.assertLess(bias, 3e-4)

    def test_each_channel_is_clipped_against_its_own_sigma(self):
        # No line: σ 0.02 on one half and 0.2 on the other, each channel drawn with its own. At 3σ of
        # its own, about 0.27 % of each half is clipped, three channels each once grown: 99.2 % fitted.
        # Clipped against one spread for all, the noisy half would be clipped as if it were lines.
        x = numpy.linspace(230.50, 230.56, 6001)
        sigma = numpy.where(x < 230.53, 0.02, 0.2)
        y = truth(x) + numpy.random.default_rng(68).normal(0.0, sigma)
        found = recipe.fit_baseline(x, y, sigma, order=1)
        for half in (x < 230.53, x >= 230.53):
            share = float(found["fitted"][half].mean())
            self.assertGreater(share, 0.98, f"σ {sigma[half][0]}: {share:.1%} fitted")

    def test_a_curved_baseline_without_windows_is_said(self):
        found = recipe.fit_baseline(self.x, self.y, None, order=3)
        self.assertIn("curvedWithoutWindows", [w[0] for w in found["warnings"]])
        self.assertEqual([w[2] for w in found["warnings"] if w[0] == "curvedWithoutWindows"], [{"order": 3}])
        windowed = recipe.fit_baseline(self.x, self.y, None, order=3, exclude=self.window)
        self.assertNotIn("curvedWithoutWindows", [w[0] for w in windowed["warnings"]], "the line's windows given")
        self.assertNotIn("curvedWithoutWindows", [w[0] for w in recipe.fit_baseline(self.x, self.y, None, order=2)["warnings"]])

    def test_clipping_that_does_not_settle_is_said(self):
        # One round cannot settle on a line: the first clip changes what is fitted.
        found = recipe.fit_baseline(self.x, self.y, None, order=2, iterations=1)
        unsettled = [w for w in found["warnings"] if w[0] == "notSettled"]
        self.assertEqual([w[2] for w in unsettled], [{"rounds": 1}], found["warnings"])
        self.assertNotIn("notSettled", [w[0] for w in recipe.fit_baseline(self.x, self.y, None, order=2)["warnings"]])

    def test_the_polynomial_is_said_with_its_signs(self):
        said = recipe.said({"coefficients": [0.3, 0.8, -2.0], "centre": 230.53}, "GHz")
        self.assertEqual(said, "0.3 + 0.8 (x − 230.53) − 2 (x − 230.53)², x in GHz")
        self.assertEqual(recipe.said({"coefficients": [-0.3, -0.05], "centre": -5.0}, "km / s"),
                         "−0.3 − 0.05 (x + 5), x in km / s")

    def test_few_channels_fitted_say_how_many(self):
        found = recipe.fit_baseline(self.x, self.y, None, order=1, exclude=[[230.50, 230.555]])
        few = [w for w in found["warnings"] if w[0] == "fewFitted"]
        self.assertEqual(len(few), 1, found["warnings"])
        self.assertEqual(few[0][2], {"count": found["channels"], "of": self.x.size})

    # MARK: - What the product carries (plan 68 T6)

    def test_the_product_carries_when_and_where_it_was_observed(self):
        # A source not yet in a frame: its product can be put in one only with its time and site.
        workdir = tempfile.mkdtemp(prefix="verbinal-baseline-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            said = {"object": "16293-2422", "ra": 248.0942, "dec": -24.4775, "telescope": "JCMT",
                    "mjd": 54293.26056, "exposure": 1800.0,
                    "latitude": 19.8228, "longitude": -155.4770, "elevation": 4092.0}
            with open(os.path.join(workdir, "runs", "r1", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(self.x, self.y, meta=said))
            request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "co.fits"}],
                       "parameters": {"order": 2, "exclude": self.window}}
            from astropy.table import Table
            table = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            for key, value in said.items():
                self.assertEqual(table.meta[key], value, key)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_too_few_channels_are_refused(self):
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.fit_baseline(self.x, self.y, None, order=3, exclude=[[230.50, 230.5599]])
        self.assertEqual(raised.exception.input, "exclude")

    def test_a_run_keeps_the_subtracted_spectrum_carrying_its_source(self):
        workdir = tempfile.mkdtemp(prefix="verbinal-baseline-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            said = {"object": "16293-2422", "ra": 248.0942, "dec": -24.4775, "telescope": "JCMT", "rest_frequency": 230538000000.0,
                    "velocity_convention": "radio", "frame": "barycentric", "medium": "vacuum", "flux_unit_text": "K"}
            with open(os.path.join(workdir, "runs", "r1", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(self.x, self.y, meta=said))
            request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "co.fits"}],
                       "parameters": {"order": 2, "exclude": self.window}}
            result = recipe.run(request, workdir)
            self.assertEqual(set(result.values), {"rms", "channels"})
            self.assertEqual(set(result.series), {"baseline", "subtracted"})
            self.assertIn("x in GHz", result.texts["polynomial"])
            product = result.products["table"]
            self.assertEqual(product, "products/r1_baseline.ecsv")
            from astropy.table import Table
            table = Table.read(os.path.join(workdir, product), format="ascii.ecsv")
            for column in ("frequency", "flux", "baseline", "subtracted", "subtracted_uncertainty", "fitted"):
                self.assertIn(column, table.colnames)
            numpy.testing.assert_allclose(table["subtracted_uncertainty"], result.values["rms"]["value"],
                                          err_msg="no error column: the rms")
            for key, value in said.items():
                self.assertEqual(table.meta[key], value, key)
            self.assertEqual(table.meta["analysis"], "spec_baseline")

            # Its code as Python: the same table, the function — the run's numbers.
            source = inputs.spectrum(request, workdir)
            found = recipe.fit_baseline(source.x, source.flux, source.sigma, order=2, exclude=self.window)
            self.assertEqual(found["rms"], result.values["rms"]["value"])
        finally:
            shutil.rmtree(workdir, ignore_errors=True)


if __name__ == "__main__":
    unittest.main()
