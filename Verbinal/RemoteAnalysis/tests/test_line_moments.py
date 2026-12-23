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

import support

HAVE_SCIENCE = support.have("numpy", "astropy")
if HAVE_SCIENCE:
    import numpy

from verbinal_analysis import envelope

if HAVE_SCIENCE:
    from verbinal_analysis import inputs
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
        # Cut near ±2.3σ, about 0.93 of its σ is left.
        self.assertGreater(clipped["m2"], 0.0008)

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
                                    clip=0.0, rms=None, baselineChannels=None, seed="20261113-143356-49a9")
        self.assertAlmostEqual(found["m1"], 230.54, delta=1e-9)

    # MARK: - A line on a zero baseline, or not (plan 68 T2)

    def test_a_line_over_a_continuum_is_said_to_be_off_zero_and_not_cut(self):
        # Emission on a continuum of 1, and absorption in a normalized spectrum: moment 0 would be the
        # continuum's, and the ends of the window, both at 1, would say the line is cut.
        for y in (1.0 + self.truth, 1.0 - 0.4 * self.truth):
            found = recipe.line_moments(self.x, y, numpy.full_like(self.x, 0.05))
            codes = [w[0] for w in found["warnings"]]
            self.assertIn("notOnZero", codes)
            self.assertNotIn("lineCut", codes, "the same fact: said once, as the one that helps")
            said = [w for w in found["warnings"] if w[0] == "notOnZero"][0]
            self.assertAlmostEqual(said[2]["level"], 1.0, delta=0.01)

    def test_a_line_on_zero_is_said_to_be_neither_off_zero_nor_cut(self):
        y = self.truth + numpy.random.default_rng(68).normal(0.0, 0.05, self.x.size)
        codes = [w[0] for w in recipe.line_moments(self.x, y, numpy.full_like(self.x, 0.05))["warnings"]]
        self.assertNotIn("notOnZero", codes)
        self.assertNotIn("lineCut", codes)

    def test_a_window_that_cuts_a_line_on_zero_is_cut_not_off_zero(self):
        # One end in the line, the other on zero: the ends are not both off zero.
        inside = self.x < 230.5405
        codes = [w[0] for w in recipe.line_moments(self.x[inside], self.truth[inside],
                                                   numpy.full(int(inside.sum()), 0.05))["warnings"]]
        self.assertEqual(codes, ["lineCut"])

    def test_without_sigma_nothing_is_said_of_zero(self):
        # Off zero by how much? Without σ there is nothing to measure it against: the rms is asked for.
        codes = [w[0] for w in recipe.line_moments(self.x, 1.0 + self.truth, None)["warnings"]]
        self.assertEqual(codes, ["noErrorColumn"])

    # MARK: - What σ(moment 0) covers (plan 68 T3)

    def test_the_baselines_own_error_widens_sigma_of_moment_0_when_its_channels_are_given(self):
        # Each draw, the mean of N_base line-free channels of noise is taken off the window, as a
        # baseline of order 0 fitted on them is: its error moves every channel alike, and moment 0 by
        # it times the window's width. With N_base = N, σ(m0) is √2 the channels' noise alone.
        window = numpy.abs(self.x - 230.54) <= 0.005 + 1e-9
        x, truth, noise = self.x[window], self.truth[window], 0.02
        n = x.size
        rng = numpy.random.default_rng(68)
        draws = []
        for _ in range(3000):
            base = float(numpy.mean(rng.normal(0.0, noise, n)))
            y = truth + rng.normal(0.0, noise, n) - base
            draws.append(recipe.line_moments(x, y, numpy.full_like(x, noise), baselineChannels=n)["m0"])
        spread = float(numpy.std(draws))
        widened = recipe.line_moments(x, truth, numpy.full_like(x, noise), baselineChannels=n)
        plain = recipe.line_moments(x, truth, numpy.full_like(x, noise))
        self.assertAlmostEqual(widened["m0_sigma"] / spread, 1.0, delta=0.10)
        self.assertGreater(abs(plain["m0_sigma"] / spread - 1.0), 0.10, "the channels' noise alone claims too much")
        self.assertAlmostEqual(widened["m0_sigma"] / plain["m0_sigma"], math.sqrt(2.0), delta=1e-12)
        # Moments 1 and 2 are not widened: a constant offset moves them at second order only here.
        self.assertEqual(widened["m1_sigma"], plain["m1_sigma"])
        self.assertEqual(widened["m2_sigma"], plain["m2_sigma"])

    def test_what_sigma_covers_is_said(self):
        sigma = numpy.full_like(self.x, 0.05)
        self.assertEqual(recipe.line_moments(self.x, self.truth, sigma, baselineChannels=6137)["sigma_covers"],
                         "the channels' noise and the baseline's")
        self.assertEqual(recipe.line_moments(self.x, self.truth, sigma)["sigma_covers"], "the channels' noise alone")
        self.assertIsNone(recipe.line_moments(self.x, self.truth, None)["sigma_covers"], "no σ: nothing to say of it")
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.line_moments(self.x, self.truth, sigma, baselineChannels=1)
        self.assertEqual(raised.exception.input, "baselineChannels")

    def test_a_window_of_too_few_channels_is_refused(self):
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.line_moments(self.x[:2], self.truth[:2], None)
        self.assertEqual(raised.exception.input, "band")

    def test_a_run_reads_the_apps_table_and_answers_in_its_units(self):
        workdir = support.scratch(self, "verbinal-moments-")
        support.write_input(workdir, "r1", support.ecsv(
            [("frequency", "GHz"), ("flux", "K"), ("uncertainty", "K")],
            [self.x, self.truth, numpy.full_like(self.x, 0.05)]))
        request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "co.fits"}], "parameters": {}}
        result = recipe.run(request, workdir)
        self.assertAlmostEqual(result.values["m0"]["value"], 2.0 * 0.001 * math.sqrt(2 * math.pi), delta=1e-9)
        self.assertAlmostEqual(result.values["m1"]["value"], 230.54, delta=1e-9)
        self.assertAlmostEqual(result.values["m2"]["value"], 0.001, delta=1e-8)
        self.assertEqual((result.values["m1"]["unit"], result.values["peak"]["unit"]), ("GHz", "K"))
        import astropy.units as u
        self.assertEqual(u.Unit(result.values["m0"]["unit"]), u.K * u.GHz)
        self.assertEqual(result.texts["sigmaCovers"], "the channels' noise alone")
        self.assertEqual(set(result.series), {"flux", "used"})
        self.assertEqual(result.warnings, [])
        # Its code as Python: the same table, the function — the run's numbers.
        source = inputs.spectrum(request, workdir)
        again = recipe.measured(recipe.line_moments(source.x, source.flux, source.sigma, seed="r1"), source)
        self.assertEqual({name for name, (value, _, _) in again.items() if value is not None}, set(result.values))
        for name, (value, sigma, unit) in again.items():
            if value is None:
                continue
            self.assertEqual(value, result.values[name]["value"], name)
            self.assertEqual(sigma, result.values[name].get("sigma"), name)
            self.assertEqual(unit, result.values[name].get("unit"), name)


if __name__ == "__main__":
    unittest.main()
