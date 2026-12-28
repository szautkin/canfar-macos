# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Radial velocity against synthetic truth (plan 55, the CANFAR analyses).
These need numpy, scipy and astropy: they run on the compute image, through
Verbinal, and are skipped elsewhere."""

import math
import os
import unittest

import support

HAVE_SCIENCE = support.have("numpy", "astropy", "scipy")
if HAVE_SCIENCE:
    import numpy

from verbinal_analysis import envelope

if HAVE_SCIENCE:
    from verbinal_analysis import inputs, logspectrum
    from verbinal_analysis.recipes import spec_radial_velocity as recipe

C = 299792.458


def lines(x, centres, depth=0.5, width=0.4, velocity=0.0):
    rest = x / (1 + velocity / C)
    return 1.0 - sum(depth * numpy.exp(-0.5 * ((rest - c) / width) ** 2) for c in centres)


def stellar(x, velocity=0.0):
    # Unevenly spaced, so the correlation has one peak.
    return lines(x, 6505.0 + numpy.cumsum(numpy.tile([3.1, 5.7, 4.3, 7.9], 5)), velocity=velocity)


def table_text(x, flux, sigma, meta=None):
    columns = [("wavelength", "Angstrom"), ("flux", None), ("uncertainty", None)]
    return support.ecsv(columns, [x, flux, sigma], meta)


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class RadialVelocityTests(unittest.TestCase):
    def setUp(self):
        self.x = numpy.linspace(6500.0, 6620.0, 4801)

    def measure(self, velocities, **given):
        given.setdefault("correction", "none")
        given.setdefault("draws", 0)
        spectra = [stellar(self.x, v) for v in velocities]
        return recipe.radial_velocities([self.x] * len(spectra), spectra, [None] * len(spectra), **given)

    def test_a_shift_comes_back_with_its_sign(self):
        for velocity in (12.34, -30.0, 0.5):
            found = self.measure([0.0, velocity])
            self.assertAlmostEqual(found["rv"][1], velocity, delta=0.02, msg=str(velocity))
            self.assertGreater(found["peak"][1], 0.99, str(velocity))

    def test_each_is_against_the_first_and_the_span_is_their_extremes(self):
        found = self.measure([10.0, 25.0, -5.0])
        self.assertEqual(found["rv"][0], 0.0)
        self.assertIsNone(found["sigma"][0])
        self.assertAlmostEqual(found["rv"][1], 15.0, delta=0.02)
        self.assertAlmostEqual(found["rv"][2], -15.0, delta=0.02)
        self.assertAlmostEqual(found["span"], 30.0, delta=0.04)
        self.assertEqual(found["count"], 3)

    def test_the_sigma_is_what_the_errors_allow(self):
        rng = numpy.random.default_rng(7)
        noise = numpy.full_like(self.x, 0.02)
        measured, claimed = [], []
        for trial in range(30):
            a = stellar(self.x) + rng.normal(0, 0.02, self.x.size)
            b = stellar(self.x, 20.0) + rng.normal(0, 0.02, self.x.size)
            found = recipe.radial_velocities([self.x, self.x], [a, b], [noise, noise], correction="none", draws=40, seed=trial)
            measured.append(found["rv"][1])
            claimed.append(found["sigma"][1])
        self.assertAlmostEqual(float(numpy.mean(measured)), 20.0, delta=0.05)
        actual = float(numpy.std(measured, ddof=1))
        self.assertAlmostEqual(float(numpy.median(claimed)), actual, delta=0.4 * actual)

    def test_a_velocity_that_differs_across_the_spectrum_widens_its_sigma_and_says_so(self):
        # Blue lines at +5 km/s, red at +1: no photon noise explains that.
        noise = numpy.full_like(self.x, 0.001)
        blue = self.x < 6560
        shifted = numpy.where(blue, stellar(self.x, 5.0), stellar(self.x, 1.0))
        found = recipe.radial_velocities([self.x, self.x], [stellar(self.x), shifted], [noise, noise], correction="none", draws=20)
        self.assertIn("scatterAcrossSpectrum", [code for code, *_ in found["warnings"]])
        self.assertGreater(found["sigma_stretches"][1], 10 * found["sigma_errors"][1])
        self.assertEqual(found["sigma"][1], found["sigma_stretches"][1], "the conservative one")
        self.assertGreater(found["sigma"][1], 0.3)

    def test_where_the_stretches_agree_the_errors_give_the_sigma(self):
        rng = numpy.random.default_rng(9)
        noise = numpy.full_like(self.x, 0.05)
        a = stellar(self.x) + rng.normal(0, 0.05, self.x.size)
        b = stellar(self.x, 6.0) + rng.normal(0, 0.05, self.x.size)
        found = recipe.radial_velocities([self.x, self.x], [a, b], [noise, noise], correction="none", draws=60, seed="s")
        self.assertNotIn("scatterAcrossSpectrum", [code for code, *_ in found["warnings"]])
        self.assertIsNotNone(found["sigma_stretches"][1])
        self.assertEqual(found["sigma"][1], found["sigma_errors"][1])

    def test_too_short_a_stretch_has_no_scatter_to_speak_of(self):
        x = numpy.linspace(6540.0, 6560.0, 400)
        found = recipe.radial_velocities([x, x], [stellar(x), stellar(x, 2.0)], [None, None], correction="none", draws=0)
        self.assertIsNone(found["sigma_stretches"][1])

    def test_an_inflated_error_counts_for_less(self):
        # A false feature where the errors say not to believe it: the person's rule.
        noise = numpy.full_like(self.x, 0.01)
        bad = (self.x > 6550) & (self.x < 6580)
        noise_b = numpy.where(bad, 1.0, 0.01)
        b = stellar(self.x, 20.0)
        b[bad] = stellar(self.x[bad], -40.0)
        found = recipe.radial_velocities([self.x, self.x], [stellar(self.x), b], [noise, noise_b], correction="none", draws=0)
        self.assertAlmostEqual(found["rv"][1], 20.0, delta=0.3)

    def test_without_errors_the_shape_gives_the_sigma_and_says_so(self):
        rng = numpy.random.default_rng(3)
        a = stellar(self.x) + rng.normal(0, 0.02, self.x.size)
        b = stellar(self.x, 5.0) + rng.normal(0, 0.02, self.x.size)
        found = recipe.radial_velocities([self.x, self.x], [a, b], [None, None], correction="none", draws=50)
        self.assertIn("noErrorColumn", [code for code, *_ in found["warnings"]])
        self.assertGreater(found["sigma"][1], 0.0)
        self.assertLess(found["sigma"][1], 1.0)

    def test_the_same_seed_gives_the_same_sigma(self):
        noise = numpy.full_like(self.x, 0.02)
        given = dict(correction="none", draws=20, seed="r1")
        a, b = stellar(self.x), stellar(self.x, 3.0)
        first = recipe.radial_velocities([self.x, self.x], [a, b], [noise, noise], **given)
        second = recipe.radial_velocities([self.x, self.x], [a, b], [noise, noise], **given)
        self.assertEqual(first["sigma"], second["sigma"])

    def test_a_spectrum_already_in_a_frame_is_not_corrected_again(self):
        place = {"mjd": 55971.44, "ra": 88.79, "dec": 7.41, "latitude": 19.83, "longitude": -155.47}
        found = self.measure([0.0, 12.0], correction="auto",
                             observations=[dict(place, frame="heliocentric"), dict(place, frame="heliocentric", mjd=56196.5)])
        self.assertEqual(found["correction"], [0.0, 0.0])
        self.assertEqual(found["frame"], ["heliocentric", "heliocentric"])
        self.assertAlmostEqual(found["rv"][1], 12.0, delta=0.02)

    def test_a_star_at_rest_measures_0_once_the_earths_motion_is_taken_off(self):
        from astropy import units as u
        from astropy.coordinates import EarthLocation, SkyCoord
        from astropy.time import Time
        place = {"ra": 88.79, "dec": 7.41, "latitude": 19.83, "longitude": -155.47, "elevation": 4200.0}
        epochs = [dict(place, mjd=55971.44), dict(place, mjd=56196.5)]
        sky = SkyCoord(88.79 * u.deg, 7.41 * u.deg)
        where = EarthLocation.from_geodetic(-155.47 * u.deg, 19.83 * u.deg, 4200 * u.m)
        corrections = [sky.radial_velocity_correction(obstime=Time(e["mjd"], format="mjd"), location=where).to_value(u.km / u.s)
                       for e in epochs]
        self.assertGreater(abs(corrections[1] - corrections[0]), 20.0, "the two differ enough to matter")
        # What the telescope sees of a star at +21 km/s.
        found = self.measure([21.0 - c for c in corrections], correction="auto", observations=epochs)
        self.assertAlmostEqual(found["correction"][0], corrections[0], delta=0.01)
        self.assertEqual(found["frame"], ["barycentric", "barycentric"])
        self.assertAlmostEqual(found["rv"][1], 0.0, delta=0.03)

    def test_what_cannot_be_corrected_is_left_and_said(self):
        found = self.measure([0.0, 7.0], correction="auto", observations=[{}, {"mjd": 55971.44}])
        self.assertEqual([(c, a) for c, _, a in found["warnings"] if c == "notCorrected"],
                         [("notCorrected", {"spectrum": 1}), ("notCorrected", {"spectrum": 2})])
        self.assertAlmostEqual(found["rv"][1], 7.0, delta=0.02)

    def test_a_day_alone_is_not_a_time(self):
        self.assertIsNone(recipe._time({"date_obs": "2012-02-14"}))
        self.assertAlmostEqual(recipe._time({"date_obs": "2012-02-14T12:00:00"}), 55971.5, places=6)

    def test_telluric_lines_do_not_pull_the_velocity(self):
        # Two epochs already corrected to the Sun: the star at 8 km/s, the
        # atmosphere's lines 53 km/s apart, and far deeper.
        x = numpy.linspace(7300.0, 7560.0, 9001)
        x = numpy.concatenate([x, numpy.linspace(7560.0, 8000.0, 15001)[1:]])
        star = 7310.0 + numpy.cumsum(numpy.tile([9.1, 13.7, 11.3, 17.9], 3))
        star = numpy.concatenate([star, 7790.0 + numpy.cumsum(numpy.tile([9.1, 13.7, 11.3], 4))])
        air = 7600.0 + numpy.cumsum(numpy.tile([3.3, 5.1, 4.2], 8))

        def epoch(velocity, moved):
            return lines(x, star, velocity=velocity) * lines(x, air, depth=0.9, velocity=moved)

        spectra, blank = [epoch(0.0, -24.0), epoch(8.0, 29.0)], [None, None]
        kept = recipe.radial_velocities([x, x], spectra, blank, correction="none", draws=0, telluric=True)
        self.assertAlmostEqual(kept["rv"][1], 8.0, delta=0.05)
        pulled = recipe.radial_velocities([x, x], spectra, blank, correction="none", draws=0, telluric=False)
        self.assertGreater(pulled["rv"][1], 40.0, "without the mask the atmosphere wins: why it is on")

    def test_air_is_put_in_vacuum_when_both_are_there(self):
        import astropy.units as u
        vacuum = recipe._air_to_vacuum(self.x)
        self.assertAlmostEqual(float(numpy.median(vacuum / self.x - 1) * C), 82.8, delta=0.5, msg="83 km/s")
        make = lambda x, medium: inputs.Spectrum(x, stellar(self.x), None, u.AA, None, medium, medium)
        xs, _, _ = recipe.same_units([make(vacuum, "vacuum"), make(self.x, "air")])
        numpy.testing.assert_allclose(xs[1], xs[0], rtol=1e-9)
        xs, _, _ = recipe.same_units([make(self.x, "air"), make(self.x, "air")])
        numpy.testing.assert_allclose(xs[0], self.x, rtol=1e-12)

    def test_nanometres_become_angstroms_and_the_velocity_stays(self):
        import astropy.units as u
        make = lambda v: inputs.Spectrum(self.x / 10.0, stellar(self.x, v), None, u.nm, None, "vacuum", "s")
        xs, ys, sigmas = recipe.same_units([make(0.0), make(9.0)])
        numpy.testing.assert_allclose(xs[0], self.x, rtol=1e-12)
        found = recipe.radial_velocities(xs, ys, sigmas, correction="none", draws=0)
        self.assertAlmostEqual(found["rv"][1], 9.0, delta=0.02)

    def test_mixed_media_with_one_unknown_is_said(self):
        found = self.measure([0.0, 1.0], observations=[{"medium": "air"}, {"medium": "unknown"}])
        self.assertIn("mediumUnknown", [code for code, *_ in found["warnings"]])

    def test_a_peak_beyond_the_reach_is_said(self):
        found = self.measure([0.0, 300.0], reach=50.0)
        self.assertIn("peakAtEdge", [code for code, *_ in found["warnings"]])

    def test_a_peak_cut_off_by_the_reach_is_said(self):
        # Broad lines: the correlation is still climbing at the edge.
        broad = [lines(self.x, [6540.0, 6585.0], width=1.5, velocity=v) for v in (0.0, 120.0)]
        found = recipe.radial_velocities([self.x, self.x], broad, [None, None], reach=60.0, correction="none", draws=0)
        self.assertIn("peakAtEdge", [code for code, *_ in found["warnings"]])

    def test_spectra_with_nothing_in_common_are_said(self):
        rng = numpy.random.default_rng(5)
        a, b = 1 + rng.normal(0, 0.05, self.x.size), 1 + rng.normal(0, 0.05, self.x.size)
        found = recipe.radial_velocities([self.x, self.x], [a, b], [None, None], correction="none", draws=0)
        codes = [code for code, *_ in found["warnings"]]
        self.assertIn("weakPeak", codes)
        self.assertNotIn("peakAtEdge", codes, "noise beyond the reach is no better match")

    def test_orders_that_overlap_and_a_gap_are_read(self):
        # Echelle orders: sorted, they interleave; between some, nothing.
        left, right = numpy.linspace(6500.0, 6556.0, 2241), numpy.linspace(6550.0, 6620.0, 2801)
        x = numpy.sort(numpy.concatenate([left, right[right > 6560.0], right[right < 6556.0]]))
        found = recipe.radial_velocities([x, x], [stellar(x), stellar(x, 14.0)], [None, None], correction="none", draws=0)
        self.assertAlmostEqual(found["rv"][1], 14.0, delta=0.05)

    def test_what_it_cannot_do_it_refuses_naming_the_input(self):
        a = stellar(self.x)
        for given, named in (({"correction": "maybe"}, "correction"), ({"reach": 0.0}, "reach")):
            with self.assertRaises(envelope.InvalidInput) as raised:
                recipe.radial_velocities([self.x, self.x], [a, a], [None, None], **given)
            self.assertEqual(raised.exception.input, named)
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.radial_velocities([self.x], [a], [None])
        self.assertEqual(raised.exception.input, "sources")
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.radial_velocities([self.x, self.x + 500.0], [a, a], [None, None])
        self.assertEqual(raised.exception.input, "sources")
        inside = numpy.linspace(7620.0, 7700.0, 2000)
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.radial_velocities([inside, inside], [inside * 0 + 1, inside * 0 + 1], [None, None])
        self.assertEqual(raised.exception.input, "telluric")

    def test_a_run_reads_the_apps_tables_and_keeps_its_products(self):
        workdir = support.scratch(self, "verbinal-rv-")
        sigma = numpy.full_like(self.x, 0.01)
        for index, velocity in enumerate((0.0, 18.0)):
            meta = {"frame": "heliocentric", "mjd": 55971.44 + index * 225, "date_obs": f"2012-0{index + 2}-14", "medium": "air"}
            support.write_input(workdir, "r1", table_text(self.x, stellar(self.x, velocity), sigma, meta), index=index)
        request = {"runID": "r1", "inputs": [{"table": f"runs/r1/inputs/{i}.ecsv", "name": f"e{i}.fits", "medium": "air"} for i in range(2)],
                   "parameters": {"reach": 100.0, "correction": "auto", "telluric": True, "draws": 20}}
        result = recipe.run(request, workdir)
        self.assertEqual(set(result.values), {"epochs", "rv_1", "rv_2", "peak_1", "peak_2", "span", "errorSigma_2", "stretchSigma_2"})
        self.assertAlmostEqual(result.values["rv_2"]["value"], 18.0, delta=0.02)
        self.assertEqual(result.values["rv_2"]["unit"], "km / s")
        self.assertIn("sigma", result.values["rv_2"])
        self.assertEqual(set(result.series), {"velocities", "ccf"})
        self.assertEqual(result.series["velocities"]["x"], [55971.44, 56196.44])
        from astropy.table import Table
        table = Table.read(os.path.join(workdir, result.products["table"]), format="ascii.ecsv")
        for column in ("epoch", "name", "date_obs", "time", "velocity", "sigma", "sigma_errors", "sigma_stretches", "correction", "frame", "ccf_peak"):
            self.assertIn(column, table.colnames)
        self.assertEqual(list(table["frame"]), ["heliocentric", "heliocentric"])
        self.assertEqual(table.meta["time_is"], "MJD")
        ccfs = Table.read(os.path.join(workdir, result.products["ccfs"]), format="ascii.ecsv")
        self.assertIn("ccf_2", ccfs.colnames)

        # Its code as Python, from the tables alone: the run's numbers.
        alone = {"inputs": [{"table": f"runs/r1/inputs/{i}.ecsv"} for i in range(2)]}
        sources = [inputs.spectrum(alone, workdir, i) for i in range(2)]
        xs, ys, sigmas = recipe.same_units(sources)
        found = recipe.radial_velocities(xs, ys, sigmas, reach=100.0, correction="auto", telluric=True, draws=20, seed="r1",
                                         observations=[source.observation for source in sources])
        again = recipe.measured(found, sources[0])
        self.assertEqual({name for name, (value, _, _) in again.items() if value is not None}, set(result.values))
        for name, (value, sigma_found, unit) in again.items():
            if value is None:
                continue
            self.assertEqual(value, result.values[name]["value"], name)
            self.assertEqual(sigma_found, result.values[name].get("sigma"), name)
            self.assertEqual(unit, result.values[name].get("unit"), name)

    def test_its_known_answer_is_registered_and_right(self):
        from verbinal_analysis import known_answers
        report = known_answers.run([c for c in known_answers.CASES if c[0] == "spec_radial_velocity"])
        self.assertEqual(report["cases"], [{"name": "spec_radial_velocity", "status": "ok"}])


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class SigmaCalibrationTests(unittest.TestCase):
    """Plan 59 1.4 (S4): replayed in plain Python, the claimed σ ran 0.69–0.75
    of the truth at high S/N or with narrow lines, and 1.25–1.9 at S/N 10.
    Over seeded trials in four regimes, the claimed σ (the errors') is the
    spread of what is measured to within 20 % — at S/N 10, where the
    preparation's own noise matters most, to within 35 %. Drawn on the data
    themselves, on the compute image it then ran 1.4–1.5 at S/N 20 to 50:
    the data's own noise counted twice."""

    def regime(self, snr, pixel, width, trials=80, draws=60):
        x = numpy.arange(6500.0, 6620.0, pixel)
        noise = numpy.full_like(x, 1.0 / snr)
        rng = numpy.random.default_rng(int(snr * 1000 + width * 100))
        centres = 6505.0 + numpy.cumsum(numpy.tile([3.1, 5.7, 4.3, 7.9], 5))
        measured, claimed = [], []
        for trial in range(trials):
            a = lines(x, centres, width=width) + rng.normal(0, 1.0 / snr, x.size)
            b = lines(x, centres, width=width, velocity=20.0) + rng.normal(0, 1.0 / snr, x.size)
            found = recipe.radial_velocities([x, x], [a, b], [noise, noise], correction="none", draws=draws,
                                             sigmaFrom="errors", seed=f"{snr}-{width}-{trial}")
            measured.append(found["rv"][1])
            claimed.append(found["sigma"][1])
        actual = float(numpy.std(measured, ddof=1))
        return float(numpy.median(claimed)) / actual

    def test_at_high_snr_with_broad_lines(self):
        self.assertAlmostEqual(self.regime(500, 0.025, 0.4), 1.0, delta=0.2)

    def test_at_middling_snr_with_broad_lines(self):
        self.assertAlmostEqual(self.regime(50, 0.025, 0.4), 1.0, delta=0.2)

    def test_at_low_snr_with_broad_lines(self):
        self.assertAlmostEqual(self.regime(10, 0.025, 0.4), 1.0, delta=0.35)

    def test_with_lines_about_three_pixels_wide(self):
        self.assertAlmostEqual(self.regime(200, 0.1, 0.13), 1.0, delta=0.2)

    def test_with_narrow_lines_at_low_snr_it_errs_wide(self):
        """Lines too narrow to smooth keep their noise in the model the errors
        are drawn on: at S/N 20 the claimed σ runs up to 1.35 of the truth —
        the conservative side, never under it."""
        ratio = self.regime(20, 0.1, 0.13)
        self.assertGreater(ratio, 0.9)
        self.assertLess(ratio, 1.5)


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class SigmaChoiceTests(unittest.TestCase):
    def setUp(self):
        self.x = numpy.linspace(6500.0, 6620.0, 4801)

    def test_a_sigma_that_could_come_out_zero_is_no_sigma(self):
        """S7: a peak a σ cannot be read from gave σ 0."""
        self.assertIsNone(recipe._shape_spread(0.5, 0.0, 100.0), "no curvature: not bracketed")
        self.assertIsNone(recipe._shape_spread(1.0, -0.1, 100.0), "a perfect peak says nothing of its σ")
        self.assertGreater(recipe._shape_spread(0.9, -0.1, 100.0), 0.0)

    def test_each_sigma_from_gives_what_it_says(self):
        noise = numpy.full_like(self.x, 0.001)
        blue = self.x < 6560
        shifted = numpy.where(blue, stellar(self.x, 5.0), stellar(self.x, 1.0))
        rng = numpy.random.default_rng(3)
        spectra = [stellar(self.x) + rng.normal(0, 0.001, self.x.size), shifted + rng.normal(0, 0.001, self.x.size)]
        kwargs = dict(correction="none", draws=20, seed="s")
        auto = recipe.radial_velocities([self.x, self.x], spectra, [noise, noise], **kwargs)
        errors = recipe.radial_velocities([self.x, self.x], spectra, [noise, noise], sigmaFrom="errors", **kwargs)
        scatter = recipe.radial_velocities([self.x, self.x], spectra, [noise, noise], sigmaFrom="scatter", **kwargs)
        self.assertEqual(auto["sigma"][1], auto["sigma_stretches"][1], "well beyond the errors: the scatter")
        self.assertEqual(errors["sigma"][1], errors["sigma_errors"][1])
        self.assertEqual(scatter["sigma"][1], scatter["sigma_stretches"][1])
        self.assertNotIn("scatterAcrossSpectrum", [code for code, *_ in errors["warnings"]], "asked for the errors")
        with self.assertRaises(envelope.InvalidInput) as caught:
            recipe.radial_velocities([self.x, self.x], spectra, [noise, noise], sigmaFrom="luck", **kwargs)
        self.assertEqual(caught.exception.input, "sigmaFrom")

    def test_a_peak_at_the_edge_offers_twice_the_reach(self):
        widen = recipe.remedies("peakAtEdge", {"reach": 1.0}, {})
        self.assertEqual(widen[0]["set"], {"reach": 2.0})
        self.assertTrue(widen[0]["run"])
        self.assertEqual(recipe.remedies("peakAtEdge", {"reach": 3000.0}, {}), [], "no wider than it takes")
        self.assertEqual(recipe.remedies("weakPeak", {}, {"band": {"lower": 600, "upper": 620, "unit": "nm"}})[0]["band"], "whole")
        self.assertEqual(recipe.remedies("weakPeak", {}, {}), [], "already the whole spectrum")

    def test_widening_from_the_edge_reaches_the_peak(self):
        """Seen live 2026-11-12: Betelgeuse at a reach of 1 km/s gave 3.77
        km/s at the edge, and "Widen to 2 km/s" gave the same — under a few
        bins the search keeps its fewest, so twice the reach searched the same
        window. 3.69 was the velocity. The remedy widens to where the peak is."""
        x = numpy.linspace(6500.0, 6620.0, 4801)
        spectra = [stellar(x), stellar(x, 3.7)]
        found = recipe.radial_velocities([x, x], spectra, [None, None], reach=1.0, correction="none", draws=0)
        self.assertIn("peakAtEdge", [code for code, *_ in found["warnings"]])
        widen = recipe.remedies("peakAtEdge", {"reach": 1.0}, {}, found)
        wider = widen[0]["set"]["reach"]
        self.assertEqual(widen[0]["text"], f"Widen to {wider:g} km/s and run again")
        again = recipe.radial_velocities([x, x], spectra, [None, None], reach=wider, correction="none", draws=0)
        self.assertNotIn("peakAtEdge", [code for code, *_ in again["warnings"]], f"widened to {wider}")
        self.assertAlmostEqual(again["rv"][1], 3.7, delta=0.05)
        self.assertLess(wider, 50.0, "to the peak, not to the far end")

@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class CleanSpectrumTests(unittest.TestCase):
    """A clean spectrum with few lines: most channels depart by next to nothing, so against
    their median every line's core is far out. It is the signal, not a cosmic ray."""

    def setUp(self):
        self.x = numpy.exp(numpy.arange(math.log(5005.0), math.log(5395.0), 1.45 / C))
        rng = numpy.random.default_rng(5)
        self.centres, self.depths = numpy.sort(rng.uniform(5000.0, 5400.0, 60)), rng.uniform(0.1, 0.7, 60)

    def star(self, velocity=0.0):
        rest = self.x / (1 + velocity / C)
        return 1.0 - sum(d * numpy.exp(-0.5 * ((rest - c) / 0.12) ** 2) for c, d in zip(self.centres, self.depths))

    def measure(self, a, b, sigma=None, **given):
        return recipe.radial_velocities([self.x, self.x], [a, b], [sigma, sigma], correction="none", telluric=False,
                                        **{"draws": 0, **given})

    def test_no_line_is_left_out_for_being_deep(self):
        for snr in (30, 100, 1000):
            noise = numpy.random.default_rng(snr).normal(0, 1 / snr, self.x.size)
            pixel = logspectrum.pixel_of(self.x, self.x[0], self.x[-1])
            grid = numpy.arange(math.log(self.x[0]), math.log(self.x[-1]), pixel / 2)
            _, weights, _ = logspectrum.prepared(self.x, self.star() + noise, None, grid, pixel / 2, pixel,
                                                 numpy.ones(len(grid), dtype=bool))
            depth = 1.0 - numpy.interp(grid, numpy.log(self.x), self.star())
            self.assertLess(float(depth[weights == 0].sum() / depth.sum()), 0.01, f"S/N {snr}")

    def test_the_velocity_comes_back_to_metres_a_second(self):
        for velocity in (0.3, 1.0, -7.7, 12.3):
            found = self.measure(self.star(), self.star(velocity))
            self.assertAlmostEqual(found["rv"][1], velocity, delta=0.002, msg=str(velocity))
            self.assertGreater(found["peak"][1], 0.9995, str(velocity))

    def test_the_error_is_what_the_photons_allow_and_what_is_claimed(self):
        # What 390 Å of these lines at S/N 100 can give (Bouchy 2001): c / (Q √N S/N).
        slope = numpy.gradient(self.star(), numpy.log(self.x))
        photons = math.sqrt(2) * C * 0.01 / math.sqrt(float(numpy.sum(slope ** 2)))
        sigma, pulls, errors = numpy.full_like(self.x, 0.01), [], []
        for trial in range(30):
            rng = numpy.random.default_rng(trial)
            velocity = rng.uniform(-15.0, 15.0)
            found = self.measure(self.star() + rng.normal(0, 0.01, self.x.size), self.star(velocity) + rng.normal(0, 0.01, self.x.size),
                                 sigma, draws=40, sigmaFrom="errors", seed=str(trial))
            errors.append(found["rv"][1] - velocity)
            pulls.append(errors[-1] / found["sigma"][1])
        self.assertLess(float(numpy.std(errors)), 1.4 * photons)
        self.assertTrue(0.7 < math.sqrt(float(numpy.mean(numpy.square(pulls)))) < 1.35, pulls)

    def test_a_cosmic_ray_is_still_left_out(self):
        rng = numpy.random.default_rng(3)
        clean = [self.star() + rng.normal(0, 0.01, self.x.size), self.star(5.0) + rng.normal(0, 0.01, self.x.size)]
        quiet = self.measure(*clean)["rv"][1]
        for wide in (1, 2):
            struck = [y.copy() for y in clean]
            for y in struck:
                for at in rng.integers(10, self.x.size - 10, 25):
                    y[at:at + wide] += rng.uniform(5.0, 60.0)
            found = self.measure(*struck)
            self.assertAlmostEqual(found["rv"][1], quiet, delta=0.03, msg=f"{wide} channels wide")
            self.assertGreater(found["peak"][1], 0.95)


if __name__ == "__main__":
    unittest.main()
