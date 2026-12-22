# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""The package checks its own files before it runs anything.

Verbinal writes ``manifest.json`` beside the package when it deploys it:
every file's SHA-256. Someone may edit a file in their home, or leave one
beside the package — a stray ``numpy.py`` there would be imported in
numpy's place. Either answers ``packageChanged`` and Verbinal deploys again;
a changed package is never used silently.
"""

import hashlib
import json
import os

MANIFEST = "manifest.json"
#: What Python itself writes beside the files, never part of the package.
#: Only the folder: a ``.pyc`` anywhere else is imported as a module is.
_IGNORED_DIRECTORIES = {"__pycache__"}


def file_hash(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 16), b""):
            digest.update(chunk)
    return digest.hexdigest()


def files_in(root):
    """Every file under ``root`` but the manifest and Python's own, by its
    path relative to ``root`` with ``/``."""
    found = []
    for directory, subdirectories, names in os.walk(root):
        subdirectories[:] = sorted(d for d in subdirectories if d not in _IGNORED_DIRECTORIES)
        # A linked folder is not walked into, and Python would import from it: named as a file.
        linked = [d for d in subdirectories if os.path.islink(os.path.join(directory, d))]
        for name in sorted(names + linked):
            relative = os.path.relpath(os.path.join(directory, name), root).replace(os.sep, "/")
            if relative != MANIFEST:
                found.append(relative)
    return found


def _differs(path, expected):
    """Whether the file is not the manifest's: one that cannot be read is not."""
    try:
        return file_hash(path) != expected
    except OSError:
        return True


def check(root):
    """Whether the files under ``root`` (the deployed version's folder)
    are the manifest's: which changed, are missing, or are extra."""
    manifest_path = os.path.join(root, MANIFEST)
    try:
        with open(manifest_path, "rb") as handle:
            raw = handle.read()
        manifest = json.loads(raw)
        listed = manifest["files"]
        if not isinstance(listed, dict):
            raise TypeError("its files are not names with their hashes")
    except (OSError, ValueError, KeyError, TypeError) as error:
        return {"intact": False, "version": None, "manifest": None, "changed": [], "missing": [], "extra": [],
                "problem": f"No readable manifest: {error}"}
    present = set(files_in(root))
    changed = sorted(path for path, expected in listed.items()
                     if path in present and _differs(os.path.join(root, path), expected))
    missing = sorted(path for path in listed if path not in present)
    extra = sorted(present - set(listed))
    return {
        "intact": not (changed or missing or extra),
        "version": manifest.get("version"),
        "manifest": hashlib.sha256(raw).hexdigest(),
        "changed": changed,
        "missing": missing,
        "extra": extra,
    }


def describe(report):
    """One sentence for the person: what is not as deployed."""
    if report.get("problem"):
        return report["problem"]
    parts = []
    for key, said in (("changed", "changed"), ("missing", "missing"), ("extra", "not Verbinal's")):
        if report.get(key):
            parts.append(f"{', '.join(report[key])} {'is' if len(report[key]) == 1 else 'are'} {said}")
    return "Verbinal's analysis package is not as it was deployed: " + "; ".join(parts) + "."
