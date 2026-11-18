# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Normalize continuum against synthetic truth (plan 55, the CANFAR
analyses). These need numpy, scipy and astropy: they run where the
analyses run, on the compute image, through Verbinal (D9), and are skipped
elsewhere."""

import os
import shutil
import tempfile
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
    from verbinal_analysis.recipes import spec_normalize_continuum as recipe


def gaussian(x, depth, centre, sigma):
    return depth * numpy.exp(-0.5 * ((x - centre) / sigma) ** 2)


def table_text(x, flux, sigma=None, meta=None):
    lines = ["# %ECSV 1.0", "# ---", "# datatype:",
             "# - {name: wavelength, unit: Angstrom, datatype: float64}",
             "# - {name: flux, unit: erg s-1 cm-2 Angstrom-1, datatype: float64}"]
    if sigma is not None:
        lines.append("# - {name: uncertainty, unit: erg s-1 cm-2 Angstrom-1, datatype: float64}")
    # What the app says of the source, as it writes it (``Observation.described``).
    if meta:
        lines += ["# meta:"] + [f"#   {key}: {value}" for key, value in meta.items()]
    lines += ["# schema: astropy-2.0", "wavelength flux" + (" uncertainty" if sigma is not None else "")]
    for index, (a, b) in enumerate(zip(x, flux)):
        lines.append(f"{float(a)!r} {float(b)!r}" + (f" {float(sigma[index])!r}" if sigma is not None else ""))
    return "\n".join(lines) + "\n"


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy: runs on the compute image")
class NormalizeContinuumTests(unittest.TestCase):
    def setUp(self):
        self.x = numpy.linspace(5000.0, 6000.0, 2001)
        self.continuum = 2.0 + 0.3 * numpy.sin(2 * numpy.pi * (self.x - 5000.0) / 700.0)
        self.lines = sum(gaussian(self.x, 0.6, c, 1.5) for c in (5200.0, 5450.0, 5800.0))

    def test_absorption_lines_are_left_out_and_the_continuum_given_back(self):
        y = self.continuum * (1.0 - self.lines)
        found = recipe.normalize_continuum(self.x, y, numpy.full_like(self.x, 0.001), spacing=100)
        away = numpy.all([numpy.abs(self.x - c) > 10 for c in (5200.0, 5450.0, 5800.0)], axis=0)
        numpy.testing.assert_allclose(found["continuum"][away], self.continuum[away], rtol=2e-3)
        line = int(numpy.argmin(numpy.abs(self.x - 5450.0)))
        self.assertFalse(found["continuum_points"][line], "the line's core is not continuum")
        self.assertAlmostEqual(found["normalized"][line], 0.4, places=2, msg="its depth, normalized")
        self.assertGreater(found["continuum_fraction"], 0.9)

    def test_an_emission_line_is_left_out_too(self):
        y = self.continuum * (1.0 + gaussian(self.x, 1.5, 5600.0, 2.0))
        found = recipe.normalize_continuum(self.x, y, numpy.full_like(self.x, 0.001), spacing=100)
        line = int(numpy.argmin(numpy.abs(self.x - 5600.0)))
        self.assertFalse(found["continuum_points"][line])
        self.assertAlmostEqual(found["continuum"][line], self.continuum[line], delta=0.01 * self.continuum[line])

    def test_a_noisy_spectrums_snr_is_its_own(self):
        rng = numpy.random.default_rng(7)
        snr = 80.0
        y = self.continuum * (1.0 - self.lines) + rng.normal(0.0, self.continuum / snr)
        found = recipe.normalize_continuum(self.x, y, self.continuum / snr, spacing=150)
        self.assertAlmostEqual(found["snr"], snr, delta=0.1 * snr)
        self.assertAlmostEqual(float(numpy.nanmedian(found["normalized"][found["continuum_points"]])), 1.0, places=2)

    def test_on_pure_noise_the_snr_is_the_noises_at_every_clip(self):
        """Plan 59 1.6 (S8): the S/N of the continuum points' plain spread ran
        about 7 % high, clipping having cut their tails. Over pure noise of
        S/N 50, at several clip limits, it is the noise's to within 3 %."""
        x = numpy.linspace(5000.0, 6000.0, 20001)
        rng = numpy.random.default_rng(11)
        y = 1.0 + rng.normal(0, 0.02, x.size)
        for low, high in ((2.0, 3.0), (2.5, 2.5), (3.0, 3.0), (2.0, 4.0)):
            found = recipe.normalize_continuum(x, y, numpy.full_like(x, 0.02), low=low, high=high, spacing=500)
            self.assertAlmostEqual(found["snr"] / 50.0, 1.0, delta=0.03, msg=f"clipped at {low}, {high}: {found['snr']:.1f}")

    def test_the_running_median_follows_the_continuum_as_well(self):
        y = self.continuum * (1.0 - self.lines)
        found = recipe.normalize_continuum(self.x, y, numpy.full_like(self.x, 0.001), method="median", spacing=60)
        # A running median is coarser beside a line, where its window is one-sided.
        away = numpy.all([numpy.abs(self.x - c) > 45 for c in (5200.0, 5450.0, 5800.0)], axis=0)
        numpy.testing.assert_allclose(found["continuum"][away], self.continuum[away], rtol=1e-2)

    def test_without_an_error_column_sigma_comes_from_the_scatter_and_says_so(self):
        rng = numpy.random.default_rng(3)
        y = self.continuum * (1.0 - self.lines) + rng.normal(0.0, 0.01, self.x.size)
        found = recipe.normalize_continuum(self.x, y, None, spacing=150)
        self.assertIn("noErrorColumn", [code for code, *_ in found["warnings"]])
        self.assertIsNone(found["normalized_sigma"])
        self.assertFalse(found["continuum_points"][int(numpy.argmin(numpy.abs(self.x - 5450.0)))])

    def test_what_it_cannot_do_it_refuses_naming_the_input(self):
        y = self.continuum
        cases = [({"method": "poly"}, "method"), ({"spacing": 2}, "spacing"), ({"spacing": 5000}, "spacing"),
                 ({"low": 0.0}, "low"), ({"iterations": 0}, "iterations")]
        for given, named in cases:
            with self.assertRaises(envelope.InvalidInput) as raised:
                recipe.normalize_continuum(self.x, y, None, **given)
            self.assertEqual(raised.exception.input, named, given)
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.normalize_continuum(self.x[:10], y[:10], None)
        self.assertEqual(raised.exception.input, "band")

    def test_a_run_reads_the_apps_table_and_keeps_the_normalized_spectrum(self):
        workdir = tempfile.mkdtemp(prefix="verbinal-normalize-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            y = 1e-15 * self.continuum * (1.0 - self.lines)
            with open(os.path.join(workdir, "runs", "r1", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(self.x, y, numpy.full_like(self.x, 1e-18)))
            request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "x1d.fits"}],
                       "parameters": {"method": "spline", "spacing": 100, "low": 2.0, "high": 3.0, "iterations": 10}}
            result = recipe.run(request, workdir)
            self.assertEqual(set(result.values), {"rms", "snr", "continuumFraction"})
            self.assertEqual(set(result.series), {"flux", "continuum", "normalized"})
            product = result.products["table"]
            self.assertEqual(product, "products/r1_normalized.ecsv")
            from astropy.table import Table
            table = Table.read(os.path.join(workdir, product), format="ascii.ecsv")
            self.assertEqual(table.colnames[:2], ["wavelength", "flux"])
            for column in ("continuum", "normalized", "normalized_uncertainty", "continuum_point"):
                self.assertIn(column, table.colnames)
            self.assertEqual(str(table["continuum"].unit), str(table["flux"].unit))
            self.assertEqual(table.meta["parameters"]["spacing"], 100)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_the_normalized_spectrum_carries_what_its_source_is(self):
        """Plan 66 piece 0: it opens in Spec Viewer as its source did — the
        object, the instrument, the frame its axis is in, a line's rest."""
        workdir = tempfile.mkdtemp(prefix="verbinal-normalize-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            y = 1e-15 * self.continuum * (1.0 - self.lines)
            said = {"object": "HD 12345", "instrument": "STIS", "frame": "barycentric", "frame_velocity": 1234.5,
                    "rest_wavelength": 6.5628e-07, "line": "H-alpha", "medium": "vacuum"}
            with open(os.path.join(workdir, "runs", "r1", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(self.x, y, numpy.full_like(self.x, 1e-18), meta=said))
            request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "x1d.fits"}], "parameters": {}}
            from astropy.table import Table
            table = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            for key, value in said.items():
                self.assertEqual(table.meta[key], value, key)
            self.assertEqual(table.meta["analysis"], "spec_normalize_continuum", "the run's own keys too")
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_the_normalized_spectrum_carries_when_and_where_it_was_observed(self):
        """Plan 68 T6: a source not yet in a frame — its product is put in one
        only with its time, position and site, as the source would be."""
        workdir = tempfile.mkdtemp(prefix="verbinal-normalize-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r1", "inputs"))
            y = 1e-15 * self.continuum * (1.0 - self.lines)
            said = {"object": "Betelgeuse", "ra": 88.7929, "dec": 7.4071, "telescope": "CFHT",
                    "mjd": 55971.32019, "exposure": 1.2,
                    "latitude": 19.8253, "longitude": -155.4689, "elevation": 4204.0}
            with open(os.path.join(workdir, "runs", "r1", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(self.x, y, numpy.full_like(self.x, 1e-18), meta=said))
            request = {"runID": "r1", "inputs": [{"table": "runs/r1/inputs/0.ecsv", "name": "i.fits"}], "parameters": {}}
            from astropy.table import Table
            table = Table.read(os.path.join(workdir, recipe.run(request, workdir).products["table"]), format="ascii.ecsv")
            for key, value in said.items():
                self.assertEqual(table.meta[key], value, key)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_its_code_as_python_gives_the_runs_own_values(self):
        """Show Code's As Python: the input read as the script reads it, the
        function called with the values written out — the run's numbers."""
        from verbinal_analysis import inputs
        workdir = tempfile.mkdtemp(prefix="verbinal-python-")
        try:
            os.makedirs(os.path.join(workdir, "runs", "r2", "inputs"))
            rng = numpy.random.default_rng(5)
            y = self.continuum * (1.0 - self.lines) + rng.normal(0.0, 0.02, self.x.size)
            with open(os.path.join(workdir, "runs", "r2", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
                handle.write(table_text(self.x, y, numpy.full_like(self.x, 0.02)))
            request = {"runID": "r2", "inputs": [{"table": "runs/r2/inputs/0.ecsv", "name": "x1d.fits"}],
                       "parameters": {"method": "median", "spacing": 80, "low": 2.5, "high": 3.0, "iterations": 8}}
            ran = recipe.run(request, workdir).values
            spectrum = inputs.spectrum({"inputs": [{"table": "runs/r2/inputs/0.ecsv"}]}, workdir)
            found = recipe.normalize_continuum(spectrum.x, spectrum.flux, spectrum.sigma, method="median", spacing=80,
                                               low=2.5, high=3.0, iterations=8, seed="r2")
            for name, (value, sigma, unit) in recipe.measured(found, spectrum).items():
                self.assertEqual(value, ran[name]["value"], name)
        finally:
            shutil.rmtree(workdir, ignore_errors=True)

    def test_its_known_answer_is_registered_and_right(self):
        from verbinal_analysis import known_answers
        report = known_answers.run([c for c in known_answers.CASES if c[0] == "spec_normalize_continuum"])
        self.assertEqual(report["cases"], [{"name": "spec_normalize_continuum", "status": "ok"}])


if __name__ == "__main__":
    unittest.main()
