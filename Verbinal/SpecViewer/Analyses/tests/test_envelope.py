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
        for path in ("../profile.ecsv", "products/../x.ecsv", "/arc/home/x.ecsv"):
            with self.assertRaises(envelope.Failure):
                result.product("profile", path)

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
