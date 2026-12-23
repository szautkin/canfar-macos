# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Stack epochs against synthetic truth (plan 55, the CANFAR analyses).
These need numpy, scipy and astropy: they run on the compute image, through
Verbinal, and are skipped elsewhere."""

import math
import os
import shutil
import tempfile
import types
import unittest

import support  # noqa: F401

try:
    import numpy
    import astropy  # noqa: F401
    import scipy  # noqa: F401
    HAVE_SCIENCE = True
except ImportError:
    HAVE_SCIENCE = False

from verbinal_analysis import envelope

if HAVE_SCIENCE:
    from verbinal_analysis import inputs
    from verbinal_analysis.recipes import spec_stack_epochs as recipe

AREA = 2.0 * 1.5 * math.sqrt(2 * math.pi)


def line(x, centre=6563.0):
    return 1.0 + 2.0 * numpy.exp(-0.5 * ((x - centre) / 1.5) ** 2)


def table_text(x, flux, sigma, x_unit="Angstrom", flux_unit="erg s-1 cm-2 Angstrom-1", meta=None):
    lines = ["# %ECSV 1.0", "# ---", "# datatype:",
             f"# - {{name: wavelength, unit: {x_unit}, datatype: float64}}",
             f"# - {{name: flux, unit: {flux_unit}, datatype: float64}}",
             f"# - {{name: uncertainty, unit: {flux_unit}, datatype: float64}}"]
    # What the app says of the source, as it writes it (``Observation.described``).
    if meta:
        lines += ["# meta:"] + [f"#   {key}: {value}" for key, value in meta.items()]
    lines += ["# schema: astropy-2.0", "wavelength flux uncertainty"]
    lines += [f"{float(a)!r} {float(b)!r} {float(c)!r}" for a, b, c in zip(x, flux, sigma)]
    return "\n".join(lines) + "\n"


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class StackEpochsTests(unittest.TestCase):
    def setUp(self):
        self.grids = [numpy.linspace(6500.0, 6620.0, n) for n in (1201, 961, 601)]

    def test_one_line_on_three_grids_keeps_its_flux_on_the_coarsest(self):
        found = recipe.stack_epochs(self.grids, [line(x) for x in self.grids],
                                    [numpy.full_like(x, 0.01) for x in self.grids], scale=False)
        numpy.testing.assert_allclose(found["x"][1:-1], self.grids[2][1:-1])
        step = float(numpy.median(numpy.diff(found["x"])))
        self.assertAlmostEqual(float(numpy.nansum(found["flux"] - 1.0) * step), AREA, delta=2e-3 * AREA)
        self.assertEqual(found["count"], 3)
        self.assertTrue(numpy.all(found["used"][1:-1] == 3))

    def test_the_weighted_mean_has_the_sigma_of_its_weights(self):
        rng = numpy.random.default_rng(11)
        x = self.grids[2]
        sigmas = [0.02, 0.04, 0.08]
        ys = [line(x) + rng.normal(0, s, x.size) for s in sigmas]
        found = recipe.stack_epochs([x, x, x], ys, [numpy.full_like(x, s) for s in sigmas], scale=False)
        expected = 1.0 / math.sqrt(sum(1 / s ** 2 for s in sigmas))
        self.assertAlmostEqual(float(numpy.nanmedian(found["sigma"])), expected, delta=0.02 * expected)
        residual = (found["flux"] - line(x))[1:-1]
        self.assertAlmostEqual(float(numpy.std(residual)), expected, delta=0.15 * expected)

    def test_the_median_is_not_moved_by_one_bad_epoch(self):
        x = self.grids[2]
        bad = line(x) + 5.0
        found = recipe.stack_epochs([x, x, x], [line(x), line(x), bad], [None, None, None], combine="median", scale=False)
        numpy.testing.assert_allclose(found["flux"][1:-1], line(x)[1:-1], rtol=1e-9)

    def test_each_is_scaled_to_the_first_by_their_median_ratio(self):
        x = self.grids[2]
        found = recipe.stack_epochs([x, x], [line(x), 2.0 * line(x)], [numpy.full_like(x, 0.01)] * 2)
        self.assertAlmostEqual(found["scales"][1], 0.5, places=9)
        numpy.testing.assert_allclose(found["flux"][1:-1], line(x)[1:-1], rtol=1e-9)

    def test_spectra_covering_different_stretches_stack_where_all_do(self):
        a = numpy.linspace(6500.0, 6620.0, 601)
        b = numpy.linspace(6540.0, 6660.0, 601)
        found = recipe.stack_epochs([a, b], [line(a), line(b)], [None, None], scale=False)
        self.assertGreaterEqual(found["lower"], 6539.0)
        self.assertLessEqual(found["upper"], 6621.0)
        warned = {code: args for code, _, args in found["warnings"]}
        self.assertIn("partialOverlap", warned)
        self.assertAlmostEqual(warned["partialOverlap"]["lost"], 1 / 3, places=2, msg="a third of each is left out")
        self.assertAlmostEqual(warned["partialOverlap"]["lower"], 6540.0, places=6)
        # Ends a few pixels apart, as every pair of epochs has them: not said
        # (live, 2026-11-10: 0.3 nm in 678 nm was warned of).
        nudged = a + 0.4
        quiet = recipe.stack_epochs([a, nudged], [line(a), line(nudged)], [None, None], scale=False)
        self.assertNotIn("partialOverlap", [code for code, *_ in quiet["warnings"]])
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.stack_epochs([a, a + 500.0], [line(a), line(a)], [None, None])
        self.assertEqual(raised.exception.input, "sources")

    def test_what_it_cannot_do_it_refuses_naming_the_input(self):
        x = self.grids[2]
        for given, named in (({"combine": "sum"}, "combine"), ({"grid": "finest"}, "grid")):
            with self.assertRaises(envelope.InvalidInput) as raised:
                recipe.stack_epochs([x, x], [line(x), line(x)], [None, None], **given)
            self.assertEqual(raised.exception.input, named)
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.stack_epochs([x], [line(x)], [None])
        self.assertEqual(raised.exception.input, "sources")

    def test_spectra_in_other_units_are_put_in_the_firsts(self):
        workdir = tempfile.mkdtemp(prefix="verbinal-stack-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            x = self.grids[2]
            flam = 1e-15 * line(x)
            # The same spectrum in nm and in Jy (F_ν = F_λ λ² / c).
            fnu_jy = flam * x ** 2 / 2.99792458e18 / 1e-23
            with open(os.path.join(workdir, "runs", "r1", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(x, flam, numpy.full_like(x, 1e-17)))
            with open(os.path.join(workdir, "runs", "r1", "inputs", "1.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(x / 10.0, fnu_jy, fnu_jy * 0.01, x_unit="nm", flux_unit="Jy"))
            request = {"inputs": [{"table": "runs/r1/inputs/0.ecsv"}, {"table": "runs/r1/inputs/1.ecsv"}]}
            sources = [inputs.spectrum(request, workdir, i) for i in range(2)]
            xs, ys, sigmas = recipe.same_units(sources)
            numpy.testing.assert_allclose(xs[1], xs[0], rtol=1e-12)
            numpy.testing.assert_allclose(ys[1], ys[0], rtol=1e-6)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_a_stack_carries_what_its_epochs_share(self):
        """Plan 66 piece 0: the stack opens as its epochs did — the object,
        the instrument, the medium and the frame they share — but never one
        epoch's own date or velocity; in vacuum when both media were there."""
        workdir = tempfile.mkdtemp(prefix="verbinal-stack-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            epochs = [{"object": "Betelgeuse", "instrument": "ESPaDOnS", "medium": "air", "frame": "heliocentric",
                       "frame_velocity": velocity, "date_obs": date}
                      for velocity, date in ((-24324.0, "2012-02-14"), (28714.0, "2012-09-26"))]
            for index, (x, meta) in enumerate(zip(self.grids[:2], epochs)):
                with open(os.path.join(workdir, "runs", "r1", "inputs", f"{index}.ecsv"), "w", encoding="utf-8") as handle:
                    handle.write(table_text(x, 1e-15 * line(x), numpy.full_like(x, 1e-17), meta=meta))
            request = {"runID": "r1", "inputs": [{"table": f"runs/r1/inputs/{i}.ecsv", "name": f"e{i}.fits"} for i in range(2)],
                       "parameters": {}}
            from astropy.table import Table
            table = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            self.assertEqual(table.meta["object"], "Betelgeuse")
            self.assertEqual(table.meta["instrument"], "ESPaDOnS")
            self.assertEqual(table.meta["medium"], "air")
            self.assertEqual(table.meta["frame"], "heliocentric", "both already in it: not corrected again")
            self.assertNotIn("frame_velocity", table.meta, "each epoch's own")
            self.assertNotIn("date_obs", table.meta, "each epoch's own")

            epochs[1]["medium"] = "vacuum"
            with open(os.path.join(workdir, "runs", "r1", "inputs", "1.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(self.grids[1], 1e-15 * line(self.grids[1]), numpy.full_like(self.grids[1], 1e-17),
                                        meta=epochs[1]))
            mixed = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            self.assertEqual(mixed.meta["medium"], "vacuum", "air put in vacuum")

            # Epochs in no frame yet, with their time, place and observatory: the stack put them in the
            # barycentric one, and says so — their tables did not.
            for index, (x, mjd) in enumerate(zip(self.grids[:2], (55971.2, 56196.6))):
                timed = {"object": "Betelgeuse", "medium": "air", "mjd": mjd, "ra": 88.7929, "dec": 7.4071,
                         "latitude": 19.8253, "longitude": -155.4689, "elevation": 4204.0}
                with open(os.path.join(workdir, "runs", "r1", "inputs", f"{index}.ecsv"), "w", encoding="utf-8") as handle:
                    handle.write(table_text(x, 1e-15 * line(x), numpy.full_like(x, 1e-17), meta=timed))
            corrected = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            self.assertEqual(corrected.meta["frame"], "barycentric", "the frame it put them in")
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_a_stack_in_a_frame_carries_no_time_or_site_to_correct_it_again(self):
        """Plan 68 T6: epochs of one exposure share their time and site; put in
        a frame, their stack is in it, and carries nothing that would invite a
        second correction. Stacked as they are, it carries what they share."""
        workdir = tempfile.mkdtemp(prefix="verbinal-stack-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            shared = {"object": "Betelgeuse", "medium": "air", "mjd": 55971.2, "exposure": 1.2, "ra": 88.7929, "dec": 7.4071,
                      "latitude": 19.8253, "longitude": -155.4689, "elevation": 4204.0}
            for index, x in enumerate(self.grids[:2]):
                with open(os.path.join(workdir, "runs", "r1", "inputs", f"{index}.ecsv"), "w", encoding="utf-8") as handle:
                    handle.write(table_text(x, 1e-15 * line(x), numpy.full_like(x, 1e-17), meta=shared))
            request = {"runID": "r1", "inputs": [{"table": f"runs/r1/inputs/{i}.ecsv", "name": f"e{i}.fits"} for i in range(2)],
                       "parameters": {}}
            from astropy.table import Table
            corrected = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            self.assertEqual(corrected.meta["frame"], "barycentric")
            for key in ("mjd", "exposure", "latitude", "longitude", "elevation"):
                self.assertNotIn(key, corrected.meta, key)
            self.assertEqual(corrected.meta["object"], "Betelgeuse", "what they are, still")

            request["parameters"] = {"frames": "asTheyAre"}
            as_they_are = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            self.assertNotIn("frame", as_they_are.meta)
            for key in ("mjd", "exposure", "latitude", "longitude", "elevation"):
                self.assertEqual(as_they_are.meta[key], shared[key], key)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_a_run_reads_the_apps_tables_and_keeps_the_stack(self):
        workdir = tempfile.mkdtemp(prefix="verbinal-stack-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            for index, x in enumerate(self.grids[:2]):
                with open(os.path.join(workdir, "runs", "r1", "inputs", f"{index}.ecsv"), "w", encoding="utf-8") as handle:
                    handle.write(table_text(x, 1e-15 * line(x), numpy.full_like(x, 1e-17)))
            request = {"runID": "r1", "inputs": [{"table": f"runs/r1/inputs/{i}.ecsv", "name": f"e{i}.fits"} for i in range(2)],
                       "parameters": {"combine": "mean", "grid": "coarsest", "scale": True}}
            result = recipe.run(request, workdir)
            self.assertEqual(set(result.values), {"epochs", "lower", "upper", "snr"})
            self.assertEqual(result.values["epochs"]["value"], 2)
            self.assertEqual(result.values["lower"]["unit"], "Angstrom")
            self.assertEqual(set(result.series), {"stack"})
            product = result.products["table"]
            self.assertEqual(product, "products/r1_stack.ecsv")
            from astropy.table import Table
            table = Table.read(os.path.join(workdir, product), format="ascii.ecsv")
            for column in ("wavelength", "flux", "uncertainty", "epochs", "epoch_1", "epoch_2"):
                self.assertIn(column, table.colnames)
            self.assertEqual(list(table.meta["sources"]), ["e0.fits", "e1.fits"])

            # Its code as Python: the same tables, same_units, the function — the run's numbers.
            sources = [inputs.spectrum(request, workdir, i) for i in range(2)]
            xs, ys, sigmas = recipe.same_units(sources)
            found = recipe.stack_epochs(xs, ys, sigmas, combine="mean", grid="coarsest", scale=True, seed="r1")
            for name, (value, sigma, unit) in recipe.measured(found, sources[0]).items():
                self.assertEqual(value, result.values[name]["value"], name)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_its_known_answer_is_registered_and_right(self):
        from verbinal_analysis import known_answers
        report = known_answers.run([c for c in known_answers.CASES if c[0] == "spec_stack_epochs"])
        self.assertEqual(report["cases"], [{"name": "spec_stack_epochs", "status": "ok"}])



def _width(x, flux):
    """A line's second moment above its continuum of 1, in x's unit."""
    above = numpy.clip(numpy.nan_to_num(flux - 1.0), 0, None)
    centre = float(numpy.sum(x * above) / numpy.sum(above))
    return math.sqrt(float(numpy.sum((x - centre) ** 2 * above) / numpy.sum(above)))


#: CFHT on Maunakea, and Betelgeuse: two nights half a year apart.
SITE = {"latitude": 19.8253, "longitude": -155.4689, "elevation": 4204.0, "ra": 88.7929, "dec": 7.4071}


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class OneMediumOneFrameTests(unittest.TestCase):
    """Plan 59 1.3 (S2): epochs in air and in vacuum, or in different frames,
    were stacked side by side — one line came out as two."""

    def setUp(self):
        self.x = numpy.linspace(6540.0, 6590.0, 2001)
        self.sigma = numpy.full_like(self.x, 0.01)

    def test_one_line_in_air_and_in_vacuum_stacks_to_one_line_of_its_own_width(self):
        from verbinal_analysis import frames
        vacuum = frames.air_to_vacuum(6563.0)
        sources = [inputs.Spectrum(self.x, line(self.x, 6563.0), self.sigma, None, None, "air", "a"),
                   inputs.Spectrum(self.x, line(self.x, vacuum), self.sigma, None, None, "vacuum", "b")]
        import astropy.units as u
        for source in sources:
            source.x_unit = u.AA
        xs, ys, sigmas = recipe.same_units(sources)
        found = recipe.stack_epochs(xs, ys, sigmas, scale=False, observations=[s.observation for s in sources])
        self.assertIn("mixedMedia", [code for code, *_ in found["warnings"]])
        self.assertAlmostEqual(_width(found["x"], found["flux"]), 1.5, delta=0.05, msg="one line, not two")

    def test_epochs_half_a_year_apart_stack_to_one_line_once_corrected(self):
        from verbinal_analysis import frames
        nights = [dict(SITE, mjd=56000.5, medium="vacuum", axis="wavelength"),
                  dict(SITE, mjd=56180.5, medium="vacuum", axis="wavelength")]
        corrections = [frames.barycentric(night) for night in nights]
        self.assertGreater(abs(corrections[0] - corrections[1]), 40.0, "the two nights' corrections differ by tens of km/s")
        # What each night saw of a line at rest at 6563 Å in the barycentre: moved back by its correction.
        seen = [line(self.x, 6563.0 / (1 + v / frames.C_KMS)) for v in corrections]
        found = recipe.stack_epochs([self.x, self.x], seen, [self.sigma, self.sigma], scale=False, observations=nights)
        self.assertEqual(found["frames"], ["barycentric", "barycentric"])
        self.assertAlmostEqual(_width(found["x"], found["flux"]), 1.5, delta=0.05, msg="one line, not two")
        apart = recipe.stack_epochs([self.x, self.x], seen, [self.sigma, self.sigma], scale=False, frames="asTheyAre",
                                    observations=nights)
        self.assertGreater(_width(apart["x"], apart["flux"]), 1.6, "as they are, the two stay apart")

    def test_an_epoch_that_cannot_be_corrected_is_stacked_as_it_is_and_named(self):
        nights = [dict(SITE, mjd=56000.5, medium="vacuum"), {"medium": "vacuum", "date_obs": "2012-03-14"}]
        found = recipe.stack_epochs([self.x, self.x], [line(self.x), line(self.x)], [self.sigma, self.sigma],
                                    scale=False, observations=nights)
        warning = next(w for w in found["warnings"] if w[0] == "notCorrected")
        self.assertEqual(warning[2], {"spectrum": 2})
        self.assertEqual(found["frames"], ["barycentric", "as observed"])

    def test_an_epoch_already_in_a_frame_is_not_corrected_again(self):
        nights = [dict(SITE, mjd=56000.5, frame="heliocentric"), dict(SITE, mjd=56180.5, frame="heliocentric")]
        found = recipe.stack_epochs([self.x, self.x], [line(self.x), line(self.x)], [self.sigma, self.sigma],
                                    scale=False, observations=nights)
        self.assertEqual(found["corrections"], [0.0, 0.0])
        self.assertEqual([code for code, *_ in found["warnings"]], [])
        mixed = recipe.stack_epochs([self.x, self.x], [line(self.x), line(self.x)], [self.sigma, self.sigma], scale=False,
                                    observations=[nights[0], dict(nights[1], frame="barycentric")])
        self.assertIn("mixedFrames", [code for code, *_ in mixed["warnings"]])


class StackEdgeTests(unittest.TestCase):
    def setUp(self):
        try:
            import numpy  # noqa: F401
            from scipy import sparse  # noqa: F401
            import astropy.units as u
        except ImportError:
            self.skipTest("numpy, scipy and astropy")
        self.u = u

    def test_a_channel_without_a_value_or_a_sigma_leaves_its_bin_empty(self):
        import numpy
        x = numpy.arange(10.0)
        y, sigma = numpy.ones(10), numpy.full(10, 0.1)
        y[3], sigma[6] = numpy.nan, numpy.nan
        flux, variance = recipe.resample(x, y, sigma, recipe._edges(x))
        self.assertEqual(list(numpy.flatnonzero(numpy.isnan(flux))), [3, 6])
        self.assertEqual(list(numpy.flatnonzero(numpy.isnan(variance))), [3, 6])
        self.assertTrue(numpy.allclose(flux[~numpy.isnan(flux)], 1.0))

    def test_a_median_over_no_epoch_has_no_sigma(self):
        import numpy
        x = numpy.arange(6500.0, 6520.0)
        y = numpy.ones(20)
        y[5] = numpy.nan
        found = recipe.stack_epochs([x, x], [y, y], [numpy.full(20, 0.1)] * 2, combine="median", scale=False)
        self.assertTrue(numpy.isnan(found["sigma"][5]))

    def test_one_spectrum_with_a_unit_beside_one_without_is_refused(self):
        import numpy
        u = self.u
        x = numpy.arange(6500.0, 6520.0)

        def source(flux_unit, x_unit=u.AA):
            return types.SimpleNamespace(x=x, flux=numpy.ones(20), sigma=None, x_unit=x_unit, flux_unit=flux_unit,
                                         flux_unit_text=None, flux_said="flux", medium="unknown", name="s",
                                         observation={})

        for pair in ([source(u.Jy), source(None)], [source(u.Jy), source(u.Jy, None)]):
            with self.assertRaises(recipe.InvalidInput) as caught:
                recipe.same_units(pair)
            self.assertEqual(caught.exception.input, "sources")
        recipe.in_first_units([source(u.Jy), source(None)], one_flux=False)

    def test_fewer_than_2_sources_is_refused_before_any_is_read(self):
        with self.assertRaises(recipe.InvalidInput):
            recipe.run({"inputs": []}, "/nowhere")
        with self.assertRaises(recipe.InvalidInput):
            recipe.same_units([])

if __name__ == "__main__":
    unittest.main()
