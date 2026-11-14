# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Line moments against known truth (plan 66, P1): a Gaussian's moments
are known exactly, and each propagated σ is held to the scatter of the
moments over many draws of the noise. These need numpy and astropy: they run
where the analyses run, on the compute image, through Verbinal, and are
skipped elsewhere."""

import math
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
    from verbinal_analysis.recipes import spec_line_moments as recipe


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy and astropy: runs on the compute image")
class LineMomentsTests(unittest.TestCase):
    def setUp(self):
        # A CO-like line: 2 K at 230.54 GHz, σ 1 MHz, on 0.1 MHz channels, the window ±8σ.
        self.x = numpy.arange(230.532, 230.548 + 1e-9, 0.0001)
        self.truth = 2.0 * numpy.exp(-0.5 * ((self.x - 230.54) / 0.001) ** 2)

    def test_a_gaussians_moments_are_its_area_centre_and_sigma(self):
        found = recipe.line_moments(self.x, self.truth, numpy.full_like(self.x, 0.05))
        self.assertAlmostEqual(found["m0"], 2.0 * 0.001 * math.sqrt(2 * math.pi), delta=1e-9)
        self.assertAlmostEqual(found["m1"], 230.54, delta=1e-9)
        self.assertAlmostEqual(found["m2"], 0.001, delta=1e-8)
        self.assertAlmostEqual(found["fwhm"], 0.001 * 2 * math.sqrt(2 * math.log(2)), delta=1e-8)
        self.assertAlmostEqual(found["peak"], 2.0, delta=1e-9)
        self.assertAlmostEqual(found["peak_at"], 230.54, delta=1e-9)
        self.assertEqual(found["channels"], len(self.x))
        self.assertEqual(found["warnings"], [])

    def test_each_sigma_is_the_scatter_of_the_moments_over_draws_of_the_noise(self):
        # A window of ±5σ of the line and noise of 1 % of its peak, where first-order propagation
        # holds: the second moment's noise is a few % of it (see the next test for where it is not).
        window = numpy.abs(self.x - 230.54) <= 0.005 + 1e-9
        x, truth, noise = self.x[window], self.truth[window], 0.02
        rng = numpy.random.default_rng(66)
        draws = [recipe.line_moments(x, truth + rng.normal(0, noise, x.size), numpy.full_like(x, noise))
                 for _ in range(3000)]
        self.assertEqual([d["warnings"] for d in draws if d["m2"] is None], [], "every draw has its moments")
        said = recipe.line_moments(x, truth, numpy.full_like(x, noise))
        for key in ("m0", "m1", "m2"):
            spread = float(numpy.std([d[key] for d in draws]))
            self.assertAlmostEqual(said[f"{key}_sigma"] / spread, 1.0, delta=0.10, msg=key)

    def test_noise_in_wide_wings_that_outweighs_the_line_gives_no_dispersion(self):
        # Moment 2 weighs each channel by (x − m1)²: far wings below zero, as noise can put them
        # (seen in 0.3 % of draws at ±8σ, noise 2.5 % of the peak), make the spread negative.
        y = self.truth.copy()
        y[numpy.abs(self.x - 230.54) > 0.006] = -0.2
        found = recipe.line_moments(self.x, y, numpy.full_like(self.x, 0.05))
        self.assertIn("noDispersion", [w[0] for w in found["warnings"]])
        self.assertIsNone(found["m2"])
        self.assertIsNotNone(found["m1"], "the centroid stands")

    def test_a_clip_keeps_moments_1_and_2_to_the_line_and_moment_0_whole(self):
        rng = numpy.random.default_rng(7)
        noise = 0.05
        y = self.truth + rng.normal(0, noise, self.x.size)
        whole = recipe.line_moments(self.x, y, numpy.full_like(self.x, noise))
        clipped = recipe.line_moments(self.x, y, numpy.full_like(self.x, noise), clip=3.0)
        self.assertEqual(clipped["m0"], whole["m0"], "moment 0 takes every channel")
        self.assertLess(clipped["channels_used"], whole["channels_used"])
        self.assertAlmostEqual(clipped["m1"], 230.54, delta=5e-5)
        # Clipping the wings narrows a Gaussian's dispersion: below its σ, as is known of clipped moments.
        self.assertLess(clipped["m2"], 0.001)

    def test_the_rms_given_is_each_channels_sigma(self):
        without = recipe.line_moments(self.x, self.truth, None)
        self.assertIsNone(without["m0_sigma"])
        self.assertEqual([w[0] for w in without["warnings"]], ["noErrorColumn"])
        given = recipe.line_moments(self.x, self.truth, None, rms=0.05)
        # Every channel, the two ends too, is 0.1 MHz wide: σ(m0) = rms · Δx · √N.
        self.assertAlmostEqual(given["m0_sigma"], 0.05 * 0.0001 * math.sqrt(len(self.x)), delta=1e-12)
        self.assertEqual(given["warnings"], [])

    def test_a_window_that_cuts_the_line_is_said(self):
        inside = self.x < 230.5405
        found = recipe.line_moments(self.x[inside], self.truth[inside], numpy.full(int(inside.sum()), 0.05))
        self.assertIn("lineCut", [w[0] for w in found["warnings"]])

    def test_noise_alone_gives_no_centroid(self):
        rng = numpy.random.default_rng(3)
        y = rng.normal(0, 0.05, self.x.size)
        found = recipe.line_moments(self.x, y, numpy.full_like(self.x, 0.05))
        self.assertIn("notDetected", [w[0] for w in found["warnings"]])
        self.assertIsNone(found["m1"])
        self.assertIsNone(found["m2"])

    def test_it_takes_the_call_show_code_writes(self):
        # Show Code writes every recipe's call with the run's parameters and its seed (as Verbinal's
        # AnalysisPython does); a recipe that draws nothing takes the seed all the same.
        found = recipe.line_moments(self.x, self.truth, numpy.full_like(self.x, 0.05),
                                    clip=0.0, rms=None, seed="20261113-143356-49a9")
        self.assertAlmostEqual(found["m1"], 230.54, delta=1e-9)

    def test_a_window_of_too_few_channels_is_refused(self):
        with self.assertRaises(envelope.InvalidInput):
            recipe.line_moments(self.x[:2], self.truth[:2], None)


if __name__ == "__main__":
    unittest.main()
