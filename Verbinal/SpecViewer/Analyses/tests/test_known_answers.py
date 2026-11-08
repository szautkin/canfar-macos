# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

import unittest

import support  # noqa: F401
from verbinal_analysis import environment, known_answers


class KnownAnswerTests(unittest.TestCase):
    def test_each_case_is_right_wrong_an_error_or_skipped_for_what_is_missing(self):
        cases = [
            ("right", (), lambda: {"x": 2.0}, {"x": 2.0 + 1e-12}, 1e-9),
            ("wrong", (), lambda: {"x": 2.1}, {"x": 2.0}, 1e-9),
            ("raises", (), lambda: 1 / 0, {"x": 1}, 1e-9),
            ("needs", ("numpy",), lambda: {"x": 1}, {"x": 1}, 1e-9),
        ]
        report = known_answers.run(cases, missing=["numpy"])
        self.assertEqual([c["status"] for c in report["cases"]], ["ok", "wrong", "error", "skipped"])
        self.assertEqual(report["cases"][1]["wrong"], {"x": {"expected": 2.0, "got": 2.1}})
        self.assertEqual(report["cases"][2]["error"], "ZeroDivisionError: division by zero")
        self.assertEqual((report["passed"], report["failed"], report["skipped"]), (1, 2, 1))

    def test_every_package_the_analyses_need_has_a_known_answer(self):
        names = [c[0] for c in known_answers.CASES]
        self.assertEqual(len(names), len(set(names)))
        needed = {p["name"] for p in environment.requirements()["packages"]}
        covered = {package for case in known_answers.CASES for package in case[1]}
        self.assertEqual(needed - covered, set())


if __name__ == "__main__":
    unittest.main()
