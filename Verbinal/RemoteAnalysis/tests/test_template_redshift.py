# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Template redshift against synthetic truth and its library (plan 55, the
CANFAR analyses). What needs numpy, scipy and astropy runs on the compute
image, through Verbinal, and is skipped elsewhere."""

import json
import os
import unittest

import support

HAVE_SCIENCE = support.have("numpy", "astropy", "scipy")
if HAVE_SCIENCE:
    import numpy

from verbinal_analysis import envelope

if HAVE_SCIENCE:
    from verbinal_analysis.recipes import spec_template_redshift as recipe

FOLDER = os.path.join(support.PACKAGE, "templates")
RNG_SEED = 7


def emission(x, z=0.0, height=3.0, width=6.0):
    rest = x / (1 + z)
    centres = (3728.5, 4102.9, 4341.7, 4862.7, 4960.3, 5008.2, 6549.9, 6564.6, 6585.3, 6718.3, 6732.7)
    return 1.0 + sum(height * numpy.exp(-0.5 * ((rest - c) / width) ** 2) for c in centres)


def axis(low, high, step=3e-4):
    return numpy.exp(numpy.arange(numpy.log(low), numpy.log(high), step))


def template(flux, kind="galaxy", name="lines", low=3000.0, high=9500.0):
    x = axis(low, high)
    return {"id": name, "title": name, "class": kind, "wavelength": x, "flux": flux(x)}


class LibraryTests(unittest.TestCase):
    """What the shipped library promises; needs only the standard library."""

    def setUp(self):
        with open(os.path.join(FOLDER, "index.json"), encoding="utf-8") as file:
            self.index = json.load(file)

    def test_every_entry_has_its_file_and_cites_cadc(self):
        self.assertGreaterEqual(len(self.index["templates"]), 10)
        for entry in self.index["templates"]:
            self.assertTrue(os.path.isfile(os.path.join(FOLDER, entry["id"] + ".ecsv")), entry["id"])
            self.assertTrue(entry["publisherID"].startswith("ivo://cadc.nrc.ca/"), entry["id"])
            self.assertIn(entry["class"], ("galaxy", "quasar", "star"))

    def test_every_kind_is_there(self):
        self.assertEqual({entry["class"] for entry in self.index["templates"]}, {"galaxy", "quasar", "star"})

    def test_the_stars_span_o_to_m(self):
        # 1.4.0: F and K from CFHT ESPaDOnS, the gap SDSS's stars showed.
        stars = {entry["id"].split("_")[1] for entry in self.index["templates"] if entry["class"] == "star"}
        self.assertEqual(stars, {"o", "b", "a", "f", "g", "k", "m"})

    def test_a_composite_cites_every_product(self):
        red = next(entry for entry in self.index["templates"] if entry["id"] == "galaxy_red_sdss")
        self.assertGreaterEqual(len(red["products"]), 50)
        self.assertTrue(all(product.startswith("ivo://cadc.nrc.ca/SDSS?") for product in red["products"]))

    def test_no_stray_file(self):
        names = {entry["id"] + ".ecsv" for entry in self.index["templates"]} | {"index.json"}
        self.assertEqual(set(os.listdir(FOLDER)), names)


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy, scipy and astropy")
class RedshiftTests(unittest.TestCase):
    def test_the_redshift_comes_back(self):
        x = axis(3800.0, 9000.0)
        for z in (0.02, 0.1234, 0.45):
            found = recipe.template_redshift(x, emission(x, z), None, telluric=False, among=[template(emission)])
            self.assertAlmostEqual(found["z"], z, delta=3e-4 * (1 + z), msg=str(z))
            self.assertGreater(found["peak"], 0.9)

    def test_noise_leaves_it_within_its_sigma(self):
        rng = numpy.random.default_rng(RNG_SEED)
        x = axis(3800.0, 9000.0)
        sigma = numpy.full(len(x), 0.2)
        y = emission(x, 0.2) + rng.normal(0.0, 0.2, len(x))
        found = recipe.template_redshift(x, y, sigma, telluric=False, among=[template(emission)])
        self.assertAlmostEqual(found["z"], 0.2, delta=max(5 * found["sigma"], 3e-4))
        self.assertGreater(found["sigma"], 0.0)

    def test_the_sigma_never_claims_better_than_the_library_allows(self):
        x = axis(3800.0, 9000.0)
        found = recipe.template_redshift(x, emission(x, 0.5), None, telluric=False, among=[template(emission)])
        self.assertGreaterEqual(found["sigma"], 1.5 * recipe.LIBRARY_KMS / recipe.C_KMS * 0.999)

    def test_an_absorption_template_never_fits_emission_upside_down(self):
        x = axis(3800.0, 9000.0)
        def absorption(values):
            return 2.0 - (emission(values) - 1.0) * 0.2
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.template_redshift(x, emission(x, 0.1), None, telluric=False, zmax=0.0001,
                                     among=[template(absorption, kind="star")])
        self.assertEqual(raised.exception.input, "sources")
        # Searched where the lines do lie over each other, upside down: that redshift explains nothing.
        found = recipe.template_redshift(x, emission(x, 0.1), None, telluric=False, zmax=0.3,
                                         among=[template(absorption)])
        at = int(numpy.argmin(numpy.abs(numpy.asarray(found["score_z"]) - 0.1)))
        self.assertEqual(found["score"][at], 0.0)

    def test_stars_are_only_tried_near_rest(self):
        x = axis(3800.0, 9000.0)
        stellar = template(emission, kind="star", name="star")
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.template_redshift(x, emission(x, 0.3), None, telluric=False, among=[stellar])
        self.assertEqual(raised.exception.input, "sources")
        found = recipe.template_redshift(x, emission(x, 0.001), None, telluric=False, among=[stellar])
        self.assertAlmostEqual(found["z"], 0.001, delta=4e-4)

    def test_the_best_template_wins(self):
        x = axis(3800.0, 9000.0)
        def other(values):
            return 1.0 + 3.0 * numpy.exp(-0.5 * ((values - 5500.0) / 3.0) ** 2)
        found = recipe.template_redshift(x, emission(x, 0.1), None, telluric=False,
                                         among=[template(other, name="other"), template(emission, name="right")])
        self.assertEqual(found["template"], "right")

    def test_one_line_is_ambiguous_and_says_so(self):
        # Short enough that neither answer predicts a second line in sight.
        x = axis(6000.0, 8000.0)
        def pair(values):
            return 1.0 + sum(5.0 * numpy.exp(-0.5 * ((values - c) / 3.0) ** 2) for c in (5000.0, 6500.0))
        def line(values):
            return 1.0 + 5.0 * numpy.exp(-0.5 * ((values - 7000.0) / 3.0) ** 2)
        found = recipe.template_redshift(x, line(x), None, telluric=False, among=[template(pair)])
        self.assertIn("ambiguous", [code for code, _, _ in found["warnings"]])
        self.assertTrue(found["alternatives"])

    def test_redshifts_that_could_not_be_tried_are_said(self):
        """3C 273's far-ultraviolet spectrum, z 0.158: asked to z 2, nothing past 0.130 was tried, and it
        was given z 0.019 with nothing said."""
        def codes(low, high, **asked):
            x = axis(low, high)
            found = recipe.template_redshift(x, emission(x, 0.05), None, telluric=False, among=[template(emission)], **asked)
            return {code: data for code, _, data in found["warnings"]}
        # The template begins at 3000 Å: it covers half of 3200 to 5000 Å up to z 0.333.
        said = codes(3200.0, 5000.0, zmax=1.0)
        self.assertAlmostEqual(said["notAllTried"]["high"], 1 / 3, delta=0.01)
        self.assertEqual(said["notAllTried"]["low"], 0.0, "from rest, not from the little below it")
        self.assertNotIn("notAllTried", codes(3200.0, 5000.0, zmax=0.3), "all that was asked was tried")
        # One with lines all the way to 9500 Å covers half of 9000 to 14000 Å only from z 0.18 on.
        def everywhere(x):
            return 1.0 + 0.5 * numpy.sin(numpy.log(x) * 900.0 + 40.0 * numpy.sin(numpy.log(x) * 11.0))
        x = axis(9000.0, 14000.0)
        found = recipe.template_redshift(x, everywhere(x / 1.6), None, telluric=False, zmax=1.0, among=[template(everywhere)])
        self.assertAlmostEqual({code: data for code, _, data in found["warnings"]}["notAllTried"]["low"], 0.18, delta=0.01)

    def test_stars_tried_near_rest_are_not_all_that_was_tried(self):
        x = axis(3200.0, 5000.0)
        both = [template(emission), template(emission, kind="star", name="star")]
        for among, expected in ((both, True), (both[1:], False)):
            found = recipe.template_redshift(x, emission(x), None, telluric=False, zmax=1.0, among=among)
            self.assertEqual("notAllTried" in [code for code, _, _ in found["warnings"]], expected)

    def test_a_short_stretch_of_the_ultraviolet_is_said_to_be_one(self):
        def said(low, high, **asked):
            mrk = next(entry for entry in recipe.library("quasar") if entry["id"] == "agn_broad_mrk817")
            x = axis(low, high)
            y = numpy.interp(x / 1.1, mrk["wavelength"], mrk["flux"])
            found = recipe.template_redshift(x, y, None, telluric=False, **asked)
            return "shortUltraviolet" in [code for code, _, _ in found["warnings"]]
        self.assertTrue(said(1250.0, 1700.0))
        self.assertTrue(said(2200.0, 3100.0))
        self.assertFalse(said(1250.0, 3000.0), "long enough: none was wrong in the checks")
        self.assertFalse(said(3800.0, 7000.0), "the visible")

    def test_too_little_shared_is_refused(self):
        x = axis(20000.0, 21000.0)
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.template_redshift(x, emission(x), None, telluric=False, zmax=0.01, among=[template(emission)])
        self.assertEqual(raised.exception.input, "sources")

    def test_a_kind_and_a_range_are_checked(self):
        x = axis(3800.0, 9000.0)
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.template_redshift(x, emission(x), None, templates="planet")
        self.assertEqual(raised.exception.input, "templates")
        with self.assertRaises(envelope.InvalidInput) as raised:
            recipe.template_redshift(x, emission(x), None, zmax=0)
        self.assertEqual(raised.exception.input, "zmax")

    def test_strong_lines_are_kept(self):
        x = axis(3800.0, 9000.0)
        strong = recipe.template_redshift(x, emission(x, 0.1, height=500.0), None, telluric=False, among=[template(emission)])
        self.assertAlmostEqual(strong["z"], 0.1, delta=4e-4)

    def test_air_goes_to_vacuum(self):
        x = axis(3800.0, 9000.0)
        vacuum = emission(x, 0.1)
        air = x / (recipe.air_to_vacuum(x) / x)
        found = recipe.template_redshift(air, vacuum, None, telluric=False, medium="air", among=[template(emission)])
        self.assertAlmostEqual(found["z"], 0.1, delta=3e-4)
        # Read as vacuum, the same axis gives a z short by (1 + z) × the air's 2.8e-4.
        unconverted = recipe.template_redshift(air, vacuum, None, telluric=False, among=[template(emission)])
        self.assertAlmostEqual(found["z"] - unconverted["z"], 3.05e-4, delta=1.2e-4)

    def test_the_whole_library_reads(self):
        for entry in recipe.library():
            self.assertGreater(len(entry["wavelength"]), 500, entry["id"])
            self.assertTrue(numpy.all(numpy.diff(entry["wavelength"]) > 0), entry["id"])
            self.assertTrue(numpy.all(numpy.isfinite(entry["flux"])), entry["id"])

    def test_each_template_finds_itself_redshifted(self):
        for entry in recipe.library():
            z = 0.0 if entry["class"] == "star" else 0.1
            x = entry["wavelength"] * (1 + z)
            found = recipe.template_redshift(x, entry["flux"], None, telluric=False, templates=entry["class"])
            self.assertAlmostEqual(found["z"], z, delta=6e-4, msg=entry["id"])
            self.assertEqual(found["template"], entry["id"])

    def test_a_run_answers_and_keeps_its_products(self):
        folder = support.scratch(self, "verbinal-redshift-")
        import astropy.units as u
        from astropy.table import Table
        x = axis(3800.0, 9000.0)
        table = Table()
        table["wavelength"] = x * u.AA
        table["flux"] = emission(x, 0.1)
        table.meta["medium"] = "vacuum"
        table.write(os.path.join(folder, "input.ecsv"), format="ascii.ecsv")
        request = {"runID": "r1", "inputs": [{"table": "input.ecsv", "name": "lines"}],
                   "parameters": {"templates": "galaxy", "zmax": 0.5, "telluric": False}}
        result = recipe.run(request, folder)
        self.assertLess(abs(result.values["z"]["value"] - 0.1), 0.01)
        self.assertTrue(result.texts["template"])
        candidates = Table.read(os.path.join(folder, result.products["candidates"]), format="ascii.ecsv")
        self.assertEqual(candidates.colnames, ["z", "template", "kind", "score", "peak"])
        self.assertAlmostEqual(candidates["z"][0], 0.1, delta=0.01)
        self.assertEqual(set(candidates["kind"]), {"galaxy"})
        comparison = Table.read(os.path.join(folder, result.products["comparison"]), format="ascii.ecsv")
        self.assertEqual(comparison.colnames, ["rest_wavelength", "spectrum", "template"])
        self.assertEqual(comparison["rest_wavelength"].unit, u.AA)
        self.assertGreater(len(comparison), 500)
        self.assertEqual({"score", "spectrum", "match"}, set(result.series))


if __name__ == "__main__":
    unittest.main()
