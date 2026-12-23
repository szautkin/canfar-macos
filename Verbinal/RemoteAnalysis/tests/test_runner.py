# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""One request in, one JSON document out, whatever the recipe does."""

import contextlib
import io
import json
import os
import shutil
import sys
import tempfile
import types
import unittest
import unittest.mock

import support
import verbinal_analysis
from verbinal_analysis import envelope, environment, known_answers, runner

FAKE = "spec_fake_measure"


def fake_recipe(run, version="1.0.0"):
    module = types.ModuleType(f"verbinal_analysis.recipes.{FAKE}")
    module.ANALYSIS, module.VERSION, module.NEEDS = FAKE, version, []
    module.run = run
    sys.modules[module.__name__] = module


class RunnerTests(unittest.TestCase):
    def setUp(self):
        self.root = support.deployed()
        # The request is the run's, in the project's runs/, never beside the package.
        self.runs = tempfile.mkdtemp(prefix="verbinal-runs-")
        self.saved_path = list(sys.path)

    def tearDown(self):
        sys.path[:] = self.saved_path
        sys.modules.pop(f"verbinal_analysis.recipes.{FAKE}", None)
        shutil.rmtree(self.root, ignore_errors=True)
        shutil.rmtree(self.runs, ignore_errors=True)

    def answer(self, request):
        path = os.path.join(self.runs, "run.json")
        with open(path, "w", encoding="utf-8") as handle:
            json.dump(request, handle)
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stderr(err):
            code = runner.main(path, out=out, root=self.root)
        lines = out.getvalue().splitlines()
        self.assertEqual(len(lines), 1, "stdout carries the answer alone")
        return code, json.loads(lines[0]), err.getvalue()

    def request(self, **fields):
        return {"command": "run", "analysis": FAKE, "version": "1.0.0", "workdir": self.runs, **fields}

    def test_a_recipes_result_is_its_envelope_with_what_it_ran_with(self):
        def run(request, workdir):
            print("a library's chatter")
            return envelope.Result().value("flux", 2.5, 0.1, "Jy Angstrom").add_series("model", [1, 2], [3, 4])
        fake_recipe(run)
        code, answer, err = self.answer(self.request())
        self.assertEqual(code, 0)
        self.assertEqual(answer["status"], "ok")
        self.assertEqual(answer["values"]["flux"], {"value": 2.5, "sigma": 0.1, "unit": "Jy Angstrom"})
        self.assertEqual(answer["series"]["model"], {"x": [1.0, 2.0], "y": [3.0, 4.0]})
        self.assertEqual(answer["env"]["verbinal_analysis"], verbinal_analysis.__version__)
        self.assertIn("python", answer["env"])
        self.assertIn("seconds", answer["timing"])
        self.assertIn("a library's chatter", err)

    def test_what_a_recipe_refuses_names_the_input_and_what_breaks_is_a_sentence(self):
        def refuse(request, workdir):
            raise envelope.InvalidInput("band", "The band holds 3 points; a fit needs 8.")
        fake_recipe(refuse)
        code, answer, _ = self.answer(self.request())
        self.assertEqual(code, 0)
        self.assertEqual((answer["status"], answer["problem"]["input"], answer["problem"]["text"]),
                         ("invalidInput", "band", "The band holds 3 points; a fit needs 8."))

        def crash(request, workdir):
            raise ValueError("operands could not be broadcast\nmore detail")
        fake_recipe(crash)
        code, answer, err = self.answer(self.request())
        self.assertEqual(code, 0)
        self.assertEqual(answer["status"], "failed")
        self.assertEqual(answer["problem"], {"code": "recipeFailed",
                                             "text": "The analysis stopped: ValueError: operands could not be broadcast."})
        self.assertIn("Traceback", err, "the traceback is the log behind Details")

    def test_an_unknown_analysis_or_another_version_is_never_run(self):
        code, answer, _ = self.answer(self.request(analysis="spec_not_here"))
        self.assertEqual(code, 0)
        self.assertEqual(answer["problem"]["code"], "unknownAnalysis")
        code, answer, _ = self.answer(self.request(analysis="../../etc"))
        self.assertEqual(code, 0)
        self.assertEqual(answer["problem"]["code"], "unknownAnalysis")
        fake_recipe(lambda request, workdir: envelope.Result(), version="1.1.0")
        code, answer, _ = self.answer(self.request())
        self.assertEqual(code, 0)
        self.assertEqual(answer["problem"]["code"], "versionMismatch")

    def test_a_changed_package_answers_package_changed_and_runs_nothing(self):
        ran = []
        fake_recipe(lambda request, workdir: ran.append(1) or envelope.Result())
        support.write(os.path.join(self.root, "numpy.py"), "")
        code, answer, _ = self.answer(self.request())
        self.assertEqual(code, 0)
        self.assertEqual(answer["status"], "packageChanged")
        self.assertIn("numpy.py is not Verbinal's", answer["problem"]["text"])
        self.assertEqual(ran, [])

    def test_verbinals_package_folder_goes_first_on_the_path(self):
        folder = os.path.join(self.runs, "packages", "image-hash")
        os.makedirs(folder)
        fake_recipe(lambda request, workdir: envelope.Result().value("first", float(sys.path[0] == folder)))
        code, answer, _ = self.answer(self.request(packagesFolder=folder))
        self.assertEqual(code, 0)
        self.assertEqual(answer["values"]["first"]["value"], 1.0)

    def test_the_check_is_the_environment_and_the_known_answers_in_one_answer(self):
        code, answer, _ = self.answer({"command": "check", "workdir": os.path.join(self.runs, "project")})
        self.assertEqual(code, 0)
        self.assertEqual(answer["check"], "environment")
        self.assertEqual(answer["package"], verbinal_analysis.__version__)
        self.assertTrue(answer["environment"]["package"]["intact"])
        answers = answer["knownAnswers"]
        self.assertEqual(len(answers["cases"]), len(known_answers.CASES))
        missing = {p["name"] for p in answer["environment"]["packages"] if p["status"] in ("missing", "broken")}
        for case in answers["cases"]:
            if case["status"] == "skipped":
                self.assertTrue(set(case["needs"]) <= missing, case)

    def test_the_answer_is_also_kept_whole_where_the_request_says(self):
        fake_recipe(lambda request, workdir: envelope.Result().value("flux", 2.5, 0.1, "Jy"))
        code, answer, _ = self.answer(self.request(result="runs/r1/result.json"))
        self.assertEqual(code, 0)
        with open(os.path.join(self.runs, "runs", "r1", "result.json"), encoding="utf-8") as handle:
            self.assertEqual(json.load(handle), answer)
        self.assertEqual(os.listdir(os.path.join(self.runs, "runs", "r1")), ["result.json"], "no partial left")

    def test_paths_from_the_home_are_the_persons(self):
        home = support.scratch(self, "verbinal-home-")
        seen = []
        fake_recipe(lambda request, workdir: seen.append(workdir) or envelope.Result())
        with unittest.mock.patch.dict(os.environ, {"HOME": home}):
            code, _, _ = self.answer(self.request(workdir="~/Verbinal-Analysis/HD 12345"))
        self.assertEqual(code, 0)
        self.assertEqual(seen, [os.path.join(home, "Verbinal-Analysis/HD 12345")])

    def test_a_run_asked_to_check_keeps_the_report_beside_it_and_refuses_what_it_lacks(self):
        ran = []
        module_needs = ["vafake_not_installed"]
        fake_recipe(lambda request, workdir: ran.append(1) or envelope.Result())
        sys.modules[f"verbinal_analysis.recipes.{FAKE}"].NEEDS = module_needs
        original = environment.requirements
        environment.requirements = lambda path=None: {"format": 1, "python": "3.0",
                                                      "packages": [{"name": "vafake_not_installed", "minimum": "1"}]}
        try:
            code, answer, _ = self.answer(self.request(check=True, result="runs/r2/result.json"))
            self.assertEqual(code, 0)
        finally:
            environment.requirements = original
        self.assertEqual(answer["status"], "failed")
        self.assertEqual(answer["problem"], {"code": "needsPackages", "input": "vafake_not_installed",
                                             "text": "The compute image needs vafake_not_installed."})
        self.assertEqual(ran, [], "a recipe without its packages is not run")
        with open(os.path.join(self.runs, "runs", "r2", "check.json"), encoding="utf-8") as handle:
            kept = json.load(handle)
        self.assertEqual(kept["environment"]["packages"][0]["status"], "missing")

    def test_a_run_asked_to_check_with_everything_there_runs(self):
        fake_recipe(lambda request, workdir: envelope.Result().value("flux", 1.0, 0.1, "Jy"))
        code, answer, _ = self.answer(self.request(check=True, result="runs/r3/result.json"))
        self.assertEqual(code, 0)
        self.assertEqual(answer["status"], "ok", "it needs nothing the session lacks")
        self.assertTrue(os.path.exists(os.path.join(self.runs, "runs", "r3", "check.json")))

    def test_a_request_that_cannot_be_read_says_so(self):
        out = io.StringIO()
        code = runner.main(os.path.join(self.runs, "absent.json"), out=out, root=self.root)
        self.assertEqual(code, 1)
        self.assertEqual(json.loads(out.getvalue())["problem"]["code"], "badRequest")

    def test_a_result_outside_the_runs_folder_is_refused_and_nothing_runs(self):
        ran = []
        fake_recipe(lambda request, workdir: ran.append(1) or envelope.Result())
        for result in ("", "/tmp/x.json", "../x.json", "runs/../../x.json", "runs/"):
            code, answer, _ = self.answer(self.request(result=result))
            self.assertEqual((code, answer["status"], answer["problem"]["input"]), (1, "invalidInput", "result"), result)
        self.assertEqual(ran, [])

    def test_a_result_that_cannot_be_kept_still_answers_and_leaves_no_part(self):
        fake_recipe(lambda request, workdir: envelope.Result())
        os.makedirs(os.path.join(self.runs, "taken", "result.json"))  # a folder where the file goes
        code, answer, err = self.answer(self.request(result="taken/result.json"))
        self.assertEqual((code, answer["status"]), (0, "ok"))
        self.assertEqual(os.listdir(os.path.join(self.runs, "taken")), ["result.json"])
        self.assertIn("Error", err)

    def test_a_request_that_is_no_object_is_a_bad_request(self):
        code, answer, _ = self.answer([1, 2])
        self.assertEqual((code, answer["problem"]["code"]), (1, "badRequest"))

if __name__ == "__main__":
    unittest.main()
