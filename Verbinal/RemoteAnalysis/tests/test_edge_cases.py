# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""What the recipes and their inputs do at their edges: what they refuse,
what they leave behind, and the numbers where a formula could go wrong.
Most need only the standard library; the rest numpy and astropy, and those
that fit or filter scipy too."""

import http.client
import math
import os
import shutil
import tempfile
import types
import unittest
import unittest.mock

import support
from verbinal_analysis import envelope, frames, inputs, integrity, known_answers

try:
    import numpy
    import astropy  # noqa: F401
    HAVE_NUMBERS = True
except ImportError:
    HAVE_NUMBERS = False

try:
    import scipy  # noqa: F401
    HAVE_SCIPY = HAVE_NUMBERS
except ImportError:
    HAVE_SCIPY = False

if HAVE_NUMBERS:
    from astropy.io import fits
    from verbinal_analysis import logspectrum
    from verbinal_analysis.recipes import (spec_baseline, spec_fit_line_profile, spec_line_moments,
                                           spec_normalize_continuum, spec_radial_velocity)


class Folder(unittest.TestCase):
    def setUp(self):
        self.workdir = tempfile.mkdtemp(prefix="verbinal-edges-")
        self.addCleanup(shutil.rmtree, self.workdir, True)

    def refused(self, name, call, *args, **given):
        with self.assertRaises(envelope.InvalidInput) as raised:
            call(*args, **given)
        self.assertEqual(raised.exception.input, name, raised.exception.text)
        return raised.exception.text


class FileTests(Folder):
    def test_a_product_never_leaves_products_and_a_failed_write_leaves_nothing(self):
        self.refused("runID", inputs.write_product, self.workdir, "../../x", "table", "ecsv", lambda path: None)
        self.assertEqual(os.listdir(self.workdir), [])

        def write(path):
            support.write(path, "half")
            raise OSError("no room")

        with self.assertRaises(OSError):
            inputs.write_product(self.workdir, "r1", "table", "ecsv", write)
        self.assertEqual(os.listdir(os.path.join(self.workdir, "products")), [])

    def test_a_home_path_is_never_climbed_out_of(self):
        for given in ("~/../../etc/hosts", "~root/.profile"):
            self.refused("sources", inputs.image_path, {"file": given}, self.workdir)

    def test_only_a_web_address_is_fetched(self):
        secret = os.path.join(self.workdir, "secret")
        support.write(secret, "a key")
        self.refused("sources", inputs.image_path, {"url": "file://" + secret}, self.workdir)
        self.assertEqual(os.listdir(os.path.join(self.workdir, "cache")), [])

    def test_a_fetch_that_breaks_off_is_refused_and_leaves_no_part(self):
        class Broken:
            def __enter__(self):
                return self

            def __exit__(self, *_):
                return False

            def read(self, *_):
                raise http.client.IncompleteRead(b"half")

        with unittest.mock.patch("urllib.request.urlopen", lambda *a, **k: Broken()):
            self.refused("sources", inputs.image_path, {"url": "http://archive.test/a.fits"}, self.workdir)
        self.assertEqual(os.listdir(os.path.join(self.workdir, "cache")), [])


class IntegrityEdgeTests(unittest.TestCase):
    def setUp(self):
        self.root = support.deployed()
        self.addCleanup(shutil.rmtree, self.root, True)

    def test_a_stray_pyc_and_a_linked_folder_are_not_verbinals(self):
        support.write(os.path.join(self.root, "numpy.pyc"), "x")
        os.symlink(tempfile.gettempdir(), os.path.join(self.root, "scipy"))
        report = integrity.check(self.root)
        self.assertFalse(report["intact"])
        self.assertEqual(report["extra"], ["numpy.pyc", "scipy"])

    def test_a_manifest_of_another_shape_is_no_manifest(self):
        support.write(os.path.join(self.root, integrity.MANIFEST), '{"files": ["runner.py"]}')
        report = integrity.check(self.root)
        self.assertFalse(report["intact"])
        self.assertIn("No readable manifest", report["problem"])

    def test_a_file_that_cannot_be_read_is_changed(self):
        path = os.path.join(self.root, "verbinal_analysis", "envelope.py")
        os.remove(path)
        os.symlink(os.path.join(self.root, "nowhere"), path)
        report = integrity.check(self.root)
        self.assertEqual(report["changed"], ["verbinal_analysis/envelope.py"])


class KnownAnswerEdgeTests(unittest.TestCase):
    def test_none_or_nan_for_an_answer_is_a_wrong_answer_the_json_can_hold(self):
        report = known_answers.run([("a", (), lambda: {"x": None, "y": float("nan"), "z": [1.0]},
                                     {"x": 1.0, "y": 1.0, "z": 1.0}, 1e-9),
                                    ("b", (), lambda: None, {"x": 1.0}, 1e-9)])
        self.assertEqual([case["status"] for case in report["cases"]], ["wrong", "error"])
        self.assertEqual(report["cases"][0]["wrong"]["y"]["got"], "nan")
        envelope.dumps(report)


@unittest.skipUnless(HAVE_NUMBERS, "needs numpy and astropy: runs on the compute image")
class InputEdgeTests(Folder):
    def table(self, columns, rows):
        head = ["# %ECSV 1.0", "# ---", "# datatype:"]
        head += [f"# - {{name: {name}, unit: {unit}, datatype: float64}}" for name, unit in columns]
        head += ["# schema: astropy-2.0", " ".join(name for name, _ in columns)]
        support.write(os.path.join(self.workdir, "0.ecsv"), "\n".join(head + rows) + "\n")

    def test_a_spectrum_is_read_only_from_the_runs_folder(self):
        for source in ({"table": "../0.ecsv"}, {"table": "/etc/hosts"}, {}):
            self.refused("sources", inputs.spectrum, {"inputs": [source]}, self.workdir)

    def test_photometry_needs_only_its_axis_and_flux(self):
        self.table([("wavelength", "um"), ("flux", "mJy")], ["3.4 12.5", "1.2 20.1"])
        found = inputs.photometry({"inputs": [{"table": "0.ecsv"}]}, self.workdir)
        numpy.testing.assert_array_equal(found.flux, [20.1, 12.5])
        self.assertTrue(numpy.isnan(found.sigma).all())

    def test_an_hdu_that_is_no_image_is_refused_and_an_unnamed_one_is_known_by_its_place(self):
        column = fits.Column(name="a", format="E", array=[1.0])
        fits.HDUList([fits.PrimaryHDU(), fits.BinTableHDU.from_columns([column]),
                      fits.ImageHDU(numpy.ones((3, 4)))]).writeto(os.path.join(self.workdir, "a.fits"))
        for hdu in (0, 1):
            self.refused("sources", inputs.image, {"inputs": [{"file": "a.fits", "hdu": hdu}]}, self.workdir)
        self.assertEqual(inputs.image({"inputs": [{"file": "a.fits"}]}, self.workdir).hdu, 2)


@unittest.skipUnless(HAVE_NUMBERS, "needs numpy and astropy: runs on the compute image")
class CorrelationEdgeTests(Folder):
    def test_a_lag_longer_than_the_spectra_shares_nothing(self):
        a = numpy.arange(10.0)
        curve = logspectrum.correlation(a, numpy.ones(10), a, numpy.ones(10), numpy.array([-25, -10, 0, 10, 13]))
        self.assertAlmostEqual(curve[2], 1.0, places=12)
        self.assertTrue(numpy.isnan(curve[[0, 1, 3, 4]]).all())

    def test_many_lags_give_the_same_numbers_by_fft(self):
        rng = numpy.random.default_rng(5)
        a, b = rng.normal(size=1500), rng.normal(size=1500)
        wa, wb = rng.uniform(0, 10, 1500), rng.uniform(0, 10, 1500)
        wa[200:900] = 0.0
        wb[rng.random(1500) < 0.3] = 0.0
        lags = numpy.arange(-1600, 1601)
        # A few lags at a time are summed one by one: the reference.
        direct = numpy.concatenate([logspectrum.correlation(a, wa, b, wb, lags[i:i + 100])
                                    for i in range(0, len(lags), 100)])
        swift = logspectrum.correlation(a, wa, b, wb, lags)
        # Where a handful of channels overlap, a variance is all rounding: compared where there are some.
        enough = numpy.array([((wa[s] > 0) & (wb[t] > 0)).sum() >= 10
                              for s, t in (logspectrum.aligned(1500, int(lag)) for lag in lags)])
        numpy.testing.assert_array_equal(numpy.isnan(swift[enough]), numpy.isnan(direct[enough]))
        numpy.testing.assert_allclose(swift[enough], direct[enough], rtol=0, atol=1e-9)
        self.assertTrue(numpy.isnan(swift[numpy.abs(lags) >= 1500]).all())

    def test_a_top_outside_the_bins_or_a_missing_one_is_no_peak(self):
        lags = numpy.arange(-2, 3)
        self.assertEqual(logspectrum.vertex(lags, numpy.array([0.1, 0.5, numpy.nan, 0.5, 0.1])), (0.0, 0.0))
        # A nearly straight rise bends down so little that its top is far past the bins.
        self.assertEqual(logspectrum.vertex(lags, numpy.array([1.0, 2.0, 3.0, 4.0, 4.999])), (0.0, 0.0))

    def test_a_wavelength_of_0_or_below_is_refused(self):
        self.refused("sources", logspectrum.pixel_of, numpy.array([-1.0, 1.0, 2.0]), 1.0, 2.0)

    def test_the_peak_is_never_wider_than_the_reach(self):
        self.assertEqual(spec_radial_velocity._peak_width(0.9, -1e-14, 220), 220.0)
        self.assertEqual(spec_radial_velocity._peak_width(0.9, -0.1, 220), 3.0)
        self.assertEqual(spec_radial_velocity._peak_width(0.9, 0.0, 220), 0.0)

    def test_a_span_is_no_surer_than_its_ends(self):
        span = spec_radial_velocity._span_sigma
        self.assertEqual(span([None, 3.0, 4.0], 1, 2), 5.0)
        self.assertEqual(span([None, 3.0, None], 1, 0), 3.0, "the first is the reference: 0 by definition")
        self.assertIsNone(span([None, 3.0, None], 1, 2))
        self.assertIsNone(span([None, None], 1, 0))
        self.assertIsNone(span([None, 3.0], 0, 0))

    def test_an_axis_that_is_no_wavelength_is_refused(self):
        import astropy.units as u

        def source(unit):
            x = numpy.arange(1.0, 40.0)
            return inputs.Spectrum(x, x, None, unit, None, "unknown", "s")

        same = spec_radial_velocity.same_units
        self.refused("sources", same, [])
        self.refused("sources", same, [source(u.AA), source(None)])
        self.assertIn("velocity needs one", self.refused("sources", same, [source(u.km / u.s), source(u.km / u.s)]))


@unittest.skipUnless(HAVE_NUMBERS, "needs numpy and astropy: runs on the compute image")
class RecipeEdgeTests(Folder):
    def setUp(self):
        super().setUp()
        self.x = numpy.linspace(100.0, 101.0, 101)
        self.y = numpy.random.default_rng(3).normal(0.0, 1.0, 101)

    def test_clipping_that_leaves_too_few_keeps_the_baseline_before_it(self):
        found = spec_baseline.fit_baseline(self.x, self.y, None, order=1, clip=1e-6)
        self.assertEqual([w[0] for w in found["warnings"]], ["tooFewChannels"])
        self.assertEqual(found["channels"], 101)

    def test_a_baselines_parameters_are_refused_by_name(self):
        for name, given in (("order", {"order": 1.5}), ("order", {"order": "1"}), ("order", {"order": True}),
                            ("exclude", {"exclude": [[1.0]]}), ("exclude", {"exclude": [["a", "b"]]}),
                            ("exclude", {"exclude": [100.0]}), ("clip", {"clip": float("nan")}),
                            ("iterations", {"iterations": 0})):
            self.refused(name, spec_baseline.fit_baseline, self.x, self.y, None, **given)

    def test_a_given_rms_keeps_the_channels_the_files_errors_would_drop(self):
        sigma = numpy.zeros(101)
        found = spec_line_moments.line_moments(self.x, self.y + 5, sigma, rms=1.0)
        self.assertEqual(found["channels"], 101)
        for name, given in (("rms", {"rms": float("inf")}), ("clip", {"clip": float("inf")})):
            self.refused(name, spec_line_moments.line_moments, self.x, self.y, None, **given)

    def test_the_centroid_keeps_its_sigma_without_a_dispersion(self):
        x = numpy.arange(-5.0, 6.0)
        y = numpy.where(numpy.abs(x) > 3, -1.0, 0.0)
        y[5] = 20.0
        found = spec_line_moments.line_moments(x, y, None, rms=0.5)
        self.assertIsNone(found["m2"])
        self.assertEqual(found["m1"], 0.0)
        # √(Σ σ² Δx² (x − m1)²) / S, with S = 20 − 4 = 16.
        self.assertAlmostEqual(found["m1_sigma"], 0.5 * math.sqrt(float(numpy.sum(x ** 2))) / 16.0, places=12)

    def test_the_scatter_is_about_zero_and_a_channel_ignores_repeats(self):
        self.assertAlmostEqual(spec_fit_line_profile._scatter(numpy.full(10, 2.0), 0), 2.0, places=12)
        self.assertEqual(spec_fit_line_profile._channel_step(numpy.array([1.0, 1.0, 1.0, 1.0, 3.0, 5.0])), 2.0)

    def test_draws_of_the_covariance_never_count_a_negative_width(self):
        from astropy.modeling import models
        model = models.Gaussian1D(amplitude=1.0, mean=0.0, stddev=0.05)
        model.cov_matrix = types.SimpleNamespace(cov_matrix=numpy.diag([1e-12, 1e-12, 0.1 ** 2]))
        t = numpy.linspace(-1, 1, 21)
        spreads, _ = spec_fit_line_profile._uncertainties(model, t, t, None, 1, "gaussian", "none", 1.0, 1.0, 0.0, 0, "s")
        # σ of a normal of mean 0.05 and σ 0.1 cut at 0 is 0.068; uncut it is 0.1.
        self.assertLess(spreads[0]["fwhm"], 0.085 * spec_fit_line_profile.FWHM_PER_SIGMA)

    def test_a_fit_refuses_what_it_cannot_take(self):
        fit = spec_fit_line_profile.fit_profile
        ones = numpy.ones(101)
        self.refused("draws", fit, self.x, self.y, ones, draws=-1)
        self.refused("sources", fit, self.x[::-1], self.y, ones)
        self.refused("sources", fit, self.x, numpy.where(self.x > 100.5, numpy.nan, self.y), ones)
        self.refused("sources", fit, self.x, self.y, numpy.zeros(101))

    def test_a_continuum_refuses_what_it_cannot_take(self):
        normalize = spec_normalize_continuum.normalize_continuum
        for name, given in (("low", {"low": float("nan")}), ("high", {"high": float("inf")})):
            self.refused(name, normalize, self.x, self.y, None, spacing=20, **given)
        self.refused("sources", normalize, self.x[::-1], self.y, None, spacing=20)

    @unittest.skipUnless(HAVE_SCIPY, "needs scipy: runs on the compute image")
    def test_a_continuum_at_fewer_than_4_wavelengths_is_refused(self):
        x = numpy.repeat([1.0, 2.0, 3.0], 20)
        self.refused("band", spec_normalize_continuum.normalize_continuum, x, numpy.ones(60), None, spacing=10)


class FrameEdgeTests(unittest.TestCase):
    PLACED = {"ra": "150.0", "dec": "2.0", "latitude": "19.8", "longitude": "-155.5"}

    def test_the_modules_own_word_for_uncorrected_is_no_frame(self):
        for word in ("observed", "as observed", "OBSERVED"):
            self.assertEqual(frames.correction({"frame": word}, "none"), (0.0, frames.OBSERVED), word)

    def test_a_time_or_place_that_does_not_read_leaves_it_as_observed(self):
        for wrong in ({"date_obs": "TBD"}, {"mjd": float("nan")}, {"mjd": 60000.0, "dec": "north"},
                      {"mjd": 60000.0, "latitude": 190.0}):
            observation = dict(self.PLACED)
            observation.update(wrong)
            if HAVE_NUMBERS or "date_obs" not in wrong:
                self.assertIsNone(frames.barycentric(observation), wrong)

    @unittest.skipUnless(HAVE_NUMBERS, "numpy and astropy")
    def test_padding_and_the_ultraviolet_raise_no_warning(self):
        with numpy.errstate(all="raise"):
            out = frames.air_to_vacuum([0.0, 876.7, 1602.8, float("nan"), 6562.79])
        self.assertEqual(list(out[:3]), [0.0, 876.7, 1602.8])
        self.assertAlmostEqual(out[4], 6564.61, delta=0.013)  # the known answer's

if __name__ == "__main__":
    unittest.main()
