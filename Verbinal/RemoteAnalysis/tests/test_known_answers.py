# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

import importlib
import importlib.util
import pkgutil
import unittest

import support  # noqa: F401
from verbinal_analysis import environment, known_answers, recipes


def recipe_modules():
    """Every recipe, imported: each registers its known answer as it is."""
    return [importlib.import_module(f"{recipes.__name__}.{module.name}")
            for module in pkgutil.iter_modules(recipes.__path__)]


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

    def test_every_recipes_own_known_answer_is_right_here(self):
        """Where the science is — the compute image — every recipe's own known
        answer holds: a wrong one blocks its analysis there (plan 66 P2, live:
        Baseline's was wrong, its line's wings reaching past its window, and no
        test ran the recipes' own cases)."""
        modules = recipe_modules()
        names = {case[0] for case in known_answers.CASES}
        self.assertEqual([module.ANALYSIS for module in modules if module.ANALYSIS not in names], [],
                         "a recipe without a known answer of its own")
        missing = [p["name"] for p in environment.requirements()["packages"]
                   if importlib.util.find_spec(p.get("import", p["name"])) is None]
        report = known_answers.run(missing=missing)
        self.assertEqual([case for case in report["cases"] if case["status"] in ("wrong", "error")], [])
        if missing:
            self.skipTest(f"the cases needing {', '.join(missing)} run on the compute image")
        self.assertEqual(report["passed"], len(known_answers.CASES))

    def test_every_package_the_analyses_need_has_a_known_answer(self):
        recipe_modules()
        names = [c[0] for c in known_answers.CASES]
        self.assertEqual(len(names), len(set(names)))
        needed = {p["name"] for p in environment.requirements()["packages"]}
        covered = {package for case in known_answers.CASES for package in case[1]}
        self.assertEqual(needed - covered, set())


class BlameTests(unittest.TestCase):
    """What a wrong known answer blames (plan 59 Q1): written twice,
    differently — the runner blamed every package a case needs, so a recipe's
    wrong answer blocked numpy, scipy and astropy; the app blamed what the
    case's name began with. One rule, the case's own `blames`, from one
    fixture the app's tests judge too."""

    def setUp(self):
        import json
        import os
        with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fixtures", "known_answer_blame.json"),
                  encoding="utf-8") as handle:
            self.fixture = json.load(handle)

    def checked(self):
        return {"environment": {"packages": [{"name": n, "status": "ok"} for n in self.fixture["needs"]]},
                "knownAnswers": {"cases": self.fixture["cases"]}}

    def test_a_wrong_answer_blames_only_what_its_case_says(self):
        from verbinal_analysis import runner
        self.assertEqual(runner.unusable_needs(self.checked(), self.fixture["needs"]), self.fixture["unusable"])

    def test_a_recipes_wrong_answer_blames_the_recipe(self):
        from verbinal_analysis import runner
        self.assertEqual(runner.recipes_wrong(self.checked()), self.fixture["recipesWrong"])

    def test_each_case_says_what_it_blames(self):
        from verbinal_analysis import runner  # noqa: F401  (registers every recipe's case)
        report = known_answers.run([("spec_x", ("numpy",), lambda: {"x": 1}, {"x": 2}, 1e-9)])
        self.assertEqual(report["cases"][0]["blames"], ["spec_x"], "a case named for a recipe blames it")
        blames = {name: known_answers.blames_of(name) for name, *_ in known_answers.CASES}
        self.assertEqual(blames["scipy.optimize.least_squares"], ["scipy"], "not numpy, which it also needs")
        self.assertEqual(blames["spec_fit_line_profile"], ["spec_fit_line_profile"])
        for name, blamed in blames.items():
            self.assertEqual(len(blamed), 1, name)


if __name__ == "__main__":
    unittest.main()
