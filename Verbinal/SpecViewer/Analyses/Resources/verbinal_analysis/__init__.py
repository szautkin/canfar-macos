# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Verbinal's analyses, run on the person's CANFAR session (plan 55).

Verbinal deploys this package to ``~/.verbinal/analysis/<version>/`` and
sends a three-line stub that calls :func:`main` with a request file. Each
answer is one JSON document on stdout: an analysis's envelope, or the
environment's report. Nothing here is imported at module level beyond the
standard library, so a broken numpy is reported, never a traceback.
"""

__version__ = "1.5.0"

from .runner import main  # noqa: E402,F401
