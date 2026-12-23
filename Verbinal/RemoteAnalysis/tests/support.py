# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""What every test of ``verbinal_analysis`` shares: the package on the path,
a deployed copy with its manifest, as Verbinal writes it, and what a recipe's
run is given: a folder of its own and the app's table."""

import importlib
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


def have(*modules):
    """Whether the science ``modules`` import here: the compute image has them."""
    try:
        for module in modules:
            importlib.import_module(module)
    except ImportError:
        return False
    return True


def scratch(test, prefix):
    """A temporary folder of ``test``'s own, removed when it ends."""
    folder = tempfile.mkdtemp(prefix=prefix)
    test.addCleanup(shutil.rmtree, folder, ignore_errors=True)
    return folder


def ecsv(columns, values, meta=None):
    """A spectrum's table as the app writes it: ``columns`` as (name, unit or
    None), ``values`` one sequence per column, ``meta`` what the app says of
    the source (``Observation.described``)."""
    lines = ["# %ECSV 1.0", "# ---", "# datatype:"]
    for name, unit in columns:
        said = f"unit: {unit}, " if unit else ""
        lines.append(f"# - {{name: {name}, {said}datatype: float64}}")
    if meta:
        lines += ["# meta:"] + [f"#   {key}: {value}" for key, value in meta.items()]
    lines += ["# schema: astropy-2.0", " ".join(name for name, _ in columns)]
    lines += [" ".join(repr(float(value)) for value in row) for row in zip(*values)]
    return "\n".join(lines) + "\n"


def write_input(workdir, run, text, index=0):
    """A run's input table where the app puts it."""
    write(os.path.join(workdir, "runs", run, "inputs", f"{index}.ecsv"), text)
