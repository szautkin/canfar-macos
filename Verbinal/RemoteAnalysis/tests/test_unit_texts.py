# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""One unit text between the engines (plan 59 1.1): every machine text
Verbinal writes reads in astropy as the size the kit gives it, from the
fixture the kit's tests read too. Needs astropy: it runs on the compute
image, through Verbinal, and is skipped elsewhere."""

import json
import math
import os
import unittest

import support  # noqa: F401

try:
    import astropy.units as u
    HAVE_ASTROPY = True
except ImportError:
    HAVE_ASTROPY = False

FIXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "unit_texts.json")

#: The SI unit each kind of flux is measured in.
SI_FLUX = {
    "perWavelength": "W m-3", "perFrequency": "W m-2 Hz-1", "integrated": "W m-2", "photonsPerWavelength": "ph s-1 m-3",
}


@unittest.skipUnless(HAVE_ASTROPY, "needs astropy: runs on the compute image")
class UnitTextTests(unittest.TestCase):
    def setUp(self):
        with open(FIXTURE, encoding="utf-8") as handle:
            self.fixture = json.load(handle)

    def test_every_flux_text_is_the_size_the_kit_gives_it(self):
        for entry in self.fixture["flux"]:
            text, kind = entry["machine"], entry["kind"]
            with self.subTest(text=text):
                if not text:
                    self.assertIn(kind, ("other", "relative"), "only a unit Verbinal does not know is written as none")
                    continue
                unit = u.Unit(text)
                self.assertNotIsInstance(unit, u.UnrecognizedUnit)
                if kind == "abMagnitude":
                    self.assertEqual(unit, u.ABmag)
                    continue
                si = u.Unit(SI_FLUX[kind]) / (u.sr if entry.get("per_sr") else 1)
                self.assertTrue(math.isclose(unit.to(si), entry["si"], rel_tol=1e-9), f"{text}: {unit.to(si)}")

    def test_every_spectral_text_is_the_size_the_kit_gives_it(self):
        si = {"m": u.m, "cm": u.m, "mm": u.m, "um": u.m, "nm": u.m, "a": u.m, "hz": u.Hz, "khz": u.Hz, "mhz": u.Hz,
              "ghz": u.Hz, "ev": u.J, "kev": u.J, "mev": u.J, "gev": u.J, "m-1": 1 / u.m, "cm-1": 1 / u.m}
        for entry in self.fixture["spectral"]:
            with self.subTest(text=entry["machine"]):
                self.assertTrue(math.isclose(u.Unit(entry["machine"]).to(si[entry["id"]]), entry["si"], rel_tol=1e-9))


if __name__ == "__main__":
    unittest.main()
