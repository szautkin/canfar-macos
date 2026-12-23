# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

import json
import math
import unittest

import support  # noqa: F401
from verbinal_analysis import envelope

#: The keys Verbinal's AnalysisEnvelope reads; any other is lost.
SWIFT_KEYS = {"analysis", "version", "status", "values", "texts", "series", "products", "warnings", "problem", "env", "timing"}


class EnvelopeTests(unittest.TestCase):
    def test_a_value_is_finite_and_its_sigma_usable_or_said(self):
        result = envelope.Result().value("flux", 3.1e-15, 0.2e-15, "erg / (s cm2)")
        self.assertEqual(result.values["flux"], {"value": 3.1e-15, "sigma": 0.2e-15, "unit": "erg / (s cm2)"})
        result.value("centre", 6563.0, -1.0)
        self.assertNotIn("sigma", result.values["centre"])
        self.assertEqual(result.warnings[-1]["code"], "noSigma")
        with self.assertRaises(envelope.Failure) as caught:
            result.value("chi2r", math.nan)
        self.assertEqual(caught.exception.code, "notFinite")

    def test_a_series_drops_what_json_cannot_hold_and_never_bins_a_spike_away(self):
        self.assertEqual(envelope.binned([1, 2, 3], [1.0, math.nan, 3.0]), {"x": [1.0, 3.0], "y": [1.0, 3.0]})
        x = list(range(100_000))
        y = [0.0] * 100_000
        y[51_234] = 9.0
        y[70_001] = -4.0
        binned = envelope.binned(x, y, points=200)
        self.assertLessEqual(len(binned["x"]), 200)
        self.assertIn(9.0, binned["y"])
        self.assertIn(-4.0, binned["y"])
        self.assertEqual(binned["x"], sorted(binned["x"]), "in order along the axis")

    def test_a_product_is_written_only_inside_products(self):
        result = envelope.Result().product("profile", "products/HD12345_profile_20261109.ecsv")
        self.assertEqual(result.products, {"profile": "products/HD12345_profile_20261109.ecsv"})
        for path in ("../profile.ecsv", "products/../x.ecsv", "/arc/home/x.ecsv", "products/", "products/.",
                     "products//x.ecsv", "products/..\\x.ecsv", "products/x\x00.ecsv"):
            with self.assertRaises(envelope.Failure):
                result.product("profile", path)

    def test_binning_keeps_the_last_point_whatever_the_length(self):
        for count in (4004, 4007, 4012, 4015, 4020):
            x = list(range(count))
            self.assertEqual(envelope.binned(x, x)["x"][-1], count - 1.0, count)

    def test_a_number_json_cannot_hold_is_a_failure_said_not_a_crash(self):
        document = envelope.envelope("spec_x_y", "1.0.0", env={"odd": math.nan})
        answer = json.loads(envelope.dumps(document))
        self.assertEqual((answer["status"], answer["problem"]["code"]), ("failed", "notFinite"))

    def test_a_remedy_whose_band_has_no_end_is_left_out(self):
        self.assertIsNone(envelope.remedy("n", "Narrow", band=(6560, math.inf, "Angstrom")))
        result = envelope.Result().warn("w", "text", remedies=[None])
        self.assertNotIn("remedies", result.warnings[0])

    def test_the_envelope_has_only_what_the_app_reads(self):
        document = envelope.envelope("spec_x_y", "1.0.0", result=envelope.Result().value("a", 1),
                                     problem=envelope.problem("c", "t", input="band"), env={"python": "3.11"},
                                     seconds=1.23456)
        self.assertLessEqual(set(document), SWIFT_KEYS)
        self.assertEqual(document["timing"], {"seconds": 1.235})
        self.assertEqual(json.loads(envelope.dumps(document)), document)

    def test_an_answer_too_large_is_binned_to_fit_and_says_so(self):
        long = list(range(200_000))
        document = envelope.envelope("spec_x_y", "1.0.0", result=envelope.Result())
        document["series"] = {"model": {"x": [v + 0.123456789 for v in long], "y": [v * 1.000000001 for v in long]}}
        text = envelope.dumps(document)
        self.assertLessEqual(len(text.encode()), envelope.MAX_BYTES)
        answer = json.loads(text)
        self.assertEqual(answer["status"], "ok")
        self.assertEqual([w["code"] for w in answer["warnings"]], ["seriesBinned"])
        self.assertIsInstance(answer["warnings"][0]["args"]["points"], int, "its number, for the app to say")

    def test_an_answer_that_cannot_fit_says_so_rather_than_being_cut(self):
        document = envelope.envelope("spec_x_y", "1.0.0", result=envelope.Result())
        document["warnings"] = [{"code": "x", "text": "y" * (envelope.MAX_BYTES + 10)}]
        answer = json.loads(envelope.dumps(document))
        self.assertEqual(answer["status"], "failed")
        self.assertEqual(answer["problem"]["code"], "tooLarge")


if __name__ == "__main__":
    unittest.main()


class RemedyTests(unittest.TestCase):
    """A warning's remedies (plan 59 M3), as the app's AnalysisRemedy reads them."""

    def test_a_remedy_is_written_as_the_app_reads_it(self):
        made = envelope.remedy("moreComponents", "Fit 2 components and run again", args={"components": 2},
                               set={"components": 2}, run=True)
        self.assertEqual(made, {"code": "moreComponents", "text": "Fit 2 components and run again", "run": True,
                                "args": {"components": 2}, "set": {"components": 2}})
        self.assertEqual(envelope.remedy("w", "Use the whole spectrum", band="whole")["band"], "whole")
        self.assertEqual(envelope.remedy("n", "Narrow", band=(6560, 6566.5, "Angstrom"))["band"],
                         {"lower": 6560.0, "upper": 6566.5, "unit": "Angstrom"})

    def test_warnings_carry_their_remedies_and_only_theirs(self):
        result = envelope.Result()
        result.warn_all([("poorFit", "…", {"chi2r": 9.0}), ("noErrorColumn", "…", {})],
                        lambda code: [envelope.remedy("x", "X", set={"a": 1})] if code == "poorFit" else [])
        self.assertEqual(result.warnings[0]["remedies"][0]["code"], "x")
        self.assertNotIn("remedies", result.warnings[1], "a warning that only informs has none")
        self.assertEqual(json.loads(envelope.dumps(envelope.envelope("a", "1", result=result)))["warnings"][0]["remedies"][0]["set"],
                         {"a": 1})
