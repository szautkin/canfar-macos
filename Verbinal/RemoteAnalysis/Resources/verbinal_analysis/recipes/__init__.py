# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""The recipes, one module per analysis, named as the analysis is.

A recipe module says ``ANALYSIS``, ``VERSION`` (its descriptor's) and
``NEEDS``, and has ``run(request, workdir) -> Result``. It is found by its
name, so a new recipe is one file and no list is edited.
"""

import importlib
import pkgutil
import re

_NAME = re.compile(r"^[a-z][a-z0-9]*(_[a-z0-9]+)+$")


def find(analysis):
    """The recipe module for ``analysis``, or None when there is none."""
    if not isinstance(analysis, str) or not _NAME.match(analysis):
        return None
    try:
        return importlib.import_module(f"{__name__}.{analysis}")
    except ModuleNotFoundError as error:
        if error.name == f"{__name__}.{analysis}":
            return None
        raise


def load_all():
    """Imports every recipe, so each one's known answer is registered."""
    for module in pkgutil.iter_modules(__path__):
        if _NAME.match(module.name):
            importlib.import_module(f"{__name__}.{module.name}")
