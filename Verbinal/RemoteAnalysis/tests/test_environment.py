# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""The live check against fake environments: a package missing, too old,
shadowed by the account's user site, or present but broken."""

import importlib
import json
import os
import shutil
import sys
import tempfile
import unittest

import support
from verbinal_analysis import environment


class VersionTests(unittest.TestCase):
    def test_a_minimum_compares_the_leading_numbers(self):
        self.assertEqual(environment.parse_version("2.4.6"), (2, 4, 6))
        self.assertEqual(environment.parse_version("2.0rc1"), (2, 0))
        self.assertEqual(environment.parse_version("1.17.1.dev0+g1"), (1, 17, 1))
        self.assertTrue(environment.at_least("6.1", "6.1.0"))
        self.assertTrue(environment.at_least("8.0.1", "6.1"))
        self.assertFalse(environment.at_least("6.0.9", "6.1"))
        self.assertFalse(environment.at_least("", "1.0"))


class PackageTests(unittest.TestCase):
    """Each fake package lives in its own site directory, put on the path for
    the test and taken off after it."""

    def setUp(self):
        self.base = tempfile.mkdtemp(prefix="verbinal-env-")
        self.image = os.path.join(self.base, "image", "site-packages")
        self.user = os.path.join(self.base, "user", "site-packages")
        self.verbinal = os.path.join(self.base, "verbinal", "packages", "image-hash")
        for directory in (self.image, self.user, self.verbinal):
            os.makedirs(directory)
        self.saved_path = list(sys.path)
        self.places = environment.Places(verbinal=self.verbinal, user_site=self.user, image=[self.image])

    def tearDown(self):
        sys.path[:] = self.saved_path
        for name in [m for m in sys.modules if m.startswith("vafake") or m.startswith("vabroken")]:
            del sys.modules[name]
        importlib.invalidate_caches()
        shutil.rmtree(self.base, ignore_errors=True)

    def on_path(self, *directories):
        sys.path[:0] = list(directories)
        importlib.invalidate_caches()

    def test_a_package_from_the_image_at_its_minimum_is_ok(self):
        support.fake_distribution(self.image, "vafake", "2.1.0")
        self.on_path(self.image)
        report = environment.package({"name": "vafake", "minimum": "2.0"}, self.places)
        self.assertEqual((report["status"], report["version"], report["origin"]), ("ok", "2.1.0", "image"))

    def test_one_below_its_minimum_is_too_old(self):
        support.fake_distribution(self.image, "vafake", "1.9.3")
        self.on_path(self.image)
        report = environment.package({"name": "vafake", "minimum": "2.0"}, self.places)
        self.assertEqual(report["status"], "tooOld")

    def test_one_absent_is_missing(self):
        report = environment.package({"name": "vafake_absent", "minimum": "1.0"}, self.places)
        self.assertEqual(report, {"name": "vafake_absent", "minimum": "1.0", "status": "missing"})

    def test_the_user_site_hiding_the_images_copy_is_shadowed_and_says_which(self):
        support.fake_distribution(self.image, "vafake", "2.1.0")
        support.fake_distribution(self.user, "vafake", "2.5.0")
        self.on_path(self.user, self.image)
        report = environment.package({"name": "vafake", "minimum": "2.0"}, self.places)
        self.assertEqual((report["status"], report["version"], report["origin"], report["shadows"]),
                         ("shadowed", "2.5.0", "userSite", "2.1.0"))

    def test_too_old_in_the_user_site_is_too_old_first(self):
        support.fake_distribution(self.image, "vafake", "2.1.0")
        support.fake_distribution(self.user, "vafake", "1.0.0")
        self.on_path(self.user, self.image)
        report = environment.package({"name": "vafake", "minimum": "2.0"}, self.places)
        self.assertEqual((report["status"], report["shadows"]), ("tooOld", "2.1.0"))

    def test_verbinals_own_folder_is_where_its_installs_come_from_not_a_shadow(self):
        support.fake_distribution(self.image, "vafake", "1.0.0")
        support.fake_distribution(self.verbinal, "vafake", "2.2.0")
        self.on_path(self.verbinal, self.image)
        report = environment.package({"name": "vafake", "minimum": "2.0"}, self.places)
        self.assertEqual((report["status"], report["origin"]), ("ok", "verbinal"))

    def test_one_that_will_not_import_is_broken_with_the_reason(self):
        support.fake_distribution(self.image, "vabroken", "3.0.0",
                                  module_text="raise ImportError('undefined symbol: _ZN5numpy')\n")
        support.fake_distribution(self.image, "vafake", "1.0.0", module_text="import vafake_missing_dependency\n")
        self.on_path(self.image)
        broken = environment.package({"name": "vabroken"}, self.places)
        self.assertEqual(broken["status"], "broken")
        self.assertEqual(broken["error"], "ImportError: undefined symbol: _ZN5numpy")
        dependency = environment.package({"name": "vafake"}, self.places)
        self.assertEqual(dependency["status"], "broken", "its own dependency missing is not it missing")

    def test_a_missing_submodule_of_its_own_is_broken_and_a_missing_parent_is_missing(self):
        support.fake_distribution(self.image, "vafake", "2.1.0", module_text="import vafake._compiled\n")
        self.on_path(self.image)
        self.assertEqual(environment.package({"name": "vafake"}, self.places)["status"], "broken")
        dotted = environment.package({"name": "va", "import": "vafake_absent.part"}, self.places)
        self.assertEqual(dotted["status"], "missing")


class SessionTests(unittest.TestCase):
    def setUp(self):
        self.base = tempfile.mkdtemp(prefix="verbinal-env-")

    def tearDown(self):
        shutil.rmtree(self.base, ignore_errors=True)

    def test_writable_says_where_and_why_not(self):
        self.assertTrue(environment.writable(os.path.join(self.base, "project"))["ok"])
        support.write(os.path.join(self.base, "file"), "x")
        refused = environment.writable(os.path.join(self.base, "file", "cache"))
        self.assertFalse(refused["ok"])
        self.assertIn("error", refused)

    def test_the_containers_limits_are_its_cores_and_memory(self):
        cgroup = os.path.join(self.base, "cgroup")
        support.write(os.path.join(cgroup, "cpu.max"), "200000 100000\n")
        support.write(os.path.join(cgroup, "memory.max"), "4294967296\n")
        self.assertEqual(environment.resources(cgroup), {"cores": 2.0, "memoryBytes": 4294967296})
        support.write(os.path.join(cgroup, "cpu.max"), "max 100000\n")
        support.write(os.path.join(cgroup, "memory.max"), "max\n")
        unlimited = environment.resources(cgroup)
        self.assertEqual(unlimited["cores"], os.cpu_count())
        self.assertEqual(unlimited["memoryBytes"], os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES"),
                         "no limit: the machine's")

    def test_limits_that_do_not_read_are_the_machines(self):
        cgroup = os.path.join(self.base, "cgroup")
        support.write(os.path.join(cgroup, "cpu.max"), "100000 0\n")
        support.write(os.path.join(cgroup, "memory.max"), "lots\n")
        self.assertEqual(environment.resources(cgroup)["cores"], os.cpu_count())

    def test_only_a_web_address_is_checked(self):
        secret = os.path.join(self.base, "secret")
        support.write(secret, "x")
        for url in ("file://" + secret, "data:,x", "not an address"):
            report = environment.cadc(url, certificate=os.path.join(self.base, "none.pem"))
            self.assertEqual(report["data"], "failed", url)

    def test_without_a_data_url_cadc_is_not_checked_and_the_certificate_is_looked_for(self):
        certificate = os.path.join(self.base, "cadcproxy.pem")
        report = environment.cadc(None, certificate=certificate)
        self.assertEqual(report, {"proxyCertificate": False, "data": "notChecked"})
        support.write(certificate, "not read without a data URL")
        report = environment.cadc(None, certificate=certificate)
        self.assertEqual(report, {"proxyCertificate": True, "data": "notChecked"})

    def test_the_report_has_every_part_the_app_reads(self):
        requirements = os.path.join(self.base, "requirements.json")
        with open(requirements, "w", encoding="utf-8") as handle:
            json.dump({"format": 1, "python": "3.0", "packages": [{"name": "vafake_absent", "minimum": "1"}]}, handle)
        report = environment.check({"workdir": os.path.join(self.base, "project")}, {"intact": True},
                                   places=environment.Places(), requirements_path=requirements)
        self.assertEqual(set(report), {"check", "python", "packages", "places", "linearAlgebra", "writable", "cadc",
                                       "scratch", "resources", "package"})
        self.assertTrue(report["python"]["ok"])
        self.assertEqual(report["packages"][0]["status"], "missing")
        self.assertTrue(report["writable"]["cache"]["ok"])
        self.assertEqual(report["cadc"]["data"], "notChecked")

    def test_the_packaged_requirements_are_the_one_list(self):
        wanted = environment.requirements()
        names = [p["name"] for p in wanted["packages"]]
        self.assertEqual(names, ["numpy", "scipy", "astropy", "specutils", "photutils"])
        self.assertTrue(all(environment.parse_version(p["minimum"]) for p in wanted["packages"]))


if __name__ == "__main__":
    unittest.main()
