# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""What every test of ``verbinal_analysis`` shares: the package on the path,
and a deployed copy with its manifest, as Verbinal writes it."""

import hashlib
import json
import os
import shutil
import sys
import tempfile

RESOURCES = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Resources")
PACKAGE = os.path.join(RESOURCES, "verbinal_analysis")
if RESOURCES not in sys.path:
    sys.path.insert(0, RESOURCES)


def deployed():
    """A temporary version folder holding a copy of the package and the
    manifest Verbinal would write for it."""
    root = tempfile.mkdtemp(prefix="verbinal-analysis-")
    shutil.copytree(PACKAGE, os.path.join(root, "verbinal_analysis"),
                    ignore=shutil.ignore_patterns("__pycache__", "*.pyc"))
    write_manifest(root)
    return root


def write_manifest(root, version="1.0.0"):
    from verbinal_analysis import integrity
    files = {path: integrity.file_hash(os.path.join(root, path)) for path in integrity.files_in(root)}
    with open(os.path.join(root, integrity.MANIFEST), "w", encoding="utf-8") as handle:
        json.dump({"format": 1, "version": version, "files": files}, handle)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)


def fake_distribution(site_directory, name, version, module_text="", module=None):
    """A package ``name`` at ``version`` installed in ``site_directory``."""
    module = module or name
    write(os.path.join(site_directory, module, "__init__.py"), module_text or f"__version__ = '{version}'\n")
    write(os.path.join(site_directory, f"{name}-{version}.dist-info", "METADATA"),
          f"Metadata-Version: 2.1\nName: {name}\nVersion: {version}\n")


def sha256(text):
    return hashlib.sha256(text.encode()).hexdigest()
