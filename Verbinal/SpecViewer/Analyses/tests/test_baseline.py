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
