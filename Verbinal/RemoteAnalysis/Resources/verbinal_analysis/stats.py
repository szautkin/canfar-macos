# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Numbers more than one recipe uses, said once."""

import hashlib
import math

#: A Gaussian's FWHM per σ.
FWHM_PER_SIGMA = 2.0 * math.sqrt(2.0 * math.log(2.0))
#: The median absolute deviation per σ of a normal distribution, inverted.
MAD_PER_SIGMA = 1.4826


def seeded_rng(seed):
    """A generator seeded by ``seed``'s text, so a run gives the same draws again."""
    import numpy

    return numpy.random.default_rng(int(hashlib.sha256(str(seed).encode()).hexdigest()[:16], 16))
