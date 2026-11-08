# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

import os
import shutil
import unittest

import support
from verbinal_analysis import integrity


class IntegrityTests(unittest.TestCase):
    def setUp(self):
        self.root = support.deployed()

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def test_a_package_as_deployed_is_intact_whatever_python_writes_beside_it(self):
        support.write(os.path.join(self.root, "verbinal_analysis", "__pycache__", "runner.cpython-311.pyc"), "x")
        report = integrity.check(self.root)
        self.assertTrue(report["intact"], report)
        self.assertEqual(report["version"], "1.0.0")
        self.assertEqual(len(report["manifest"]), 64)

    def test_an_edited_a_missing_and_a_stray_file_are_each_named(self):
        with open(os.path.join(self.root, "verbinal_analysis", "envelope.py"), "a", encoding="utf-8") as handle:
            handle.write("\n# edited in the person's home\n")
        os.remove(os.path.join(self.root, "verbinal_analysis", "known_answers.py"))
        support.write(os.path.join(self.root, "numpy.py"), "raise SystemExit")
        report = integrity.check(self.root)
        self.assertFalse(report["intact"])
        self.assertEqual(report["changed"], ["verbinal_analysis/envelope.py"])
        self.assertEqual(report["missing"], ["verbinal_analysis/known_answers.py"])
        self.assertEqual(report["extra"], ["numpy.py"], "a stray numpy.py beside the package would be imported")
        self.assertEqual(integrity.describe(report),
                         "Verbinal's analysis package is not as it was deployed: verbinal_analysis/envelope.py is "
                         "changed; verbinal_analysis/known_answers.py is missing; numpy.py is not Verbinal's.")

    def test_without_a_manifest_nothing_is_trusted(self):
        os.remove(os.path.join(self.root, integrity.MANIFEST))
        report = integrity.check(self.root)
        self.assertFalse(report["intact"])
        self.assertIn("No readable manifest", report["problem"])


if __name__ == "__main__":
    unittest.main()
