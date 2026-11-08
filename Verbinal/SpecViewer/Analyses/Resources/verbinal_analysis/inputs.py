# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""A run's sources, as the app sent them, and its products, as it keeps them.

The app sends each source as the spectrum its viewer reads — ECSV with its
units, cut to the band (plan 55 2.3) — so a recipe fits exactly what the
person sees. A product is written beside its place and renamed there, so a
reader sees all of it or none.
"""

import os

from .envelope import InvalidInput


class Spectrum:
    """One source's points, in order along the axis: ``x``, ``flux`` and
    ``sigma`` (None without an error column), with their astropy units."""

    def __init__(self, x, flux, sigma, x_unit, flux_unit, medium, name, axis="wavelength"):
        self.axis = axis
        self.x = x
        self.flux = flux
        self.sigma = sigma
        self.x_unit = x_unit
        self.flux_unit = flux_unit
        self.medium = medium
        self.name = name


def spectrum(request, workdir, index=0):
    """The source at ``index`` of the request, read from its table: every
    segment's points together, in order, the non-finite ones left out."""
    import numpy
    from astropy.table import Table

    sources = request.get("inputs") or []
    if index >= len(sources):
        raise InvalidInput("sources", f"The analysis needs source {index + 1}, and {len(sources)} came.")
    source = sources[index]
    table = Table.read(os.path.join(workdir, source["table"]), format="ascii.ecsv")
    names = table.colnames
    if len(names) < 2 or "flux" not in names:
        raise InvalidInput("sources", f"{source.get('name', 'The source')} came without its flux column.")
    axis = names[0]
    x = numpy.asarray(table[axis], dtype=float)
    flux = numpy.asarray(table["flux"], dtype=float)
    sigma = numpy.asarray(table["uncertainty"], dtype=float) if "uncertainty" in names else None
    keep = numpy.isfinite(x) & numpy.isfinite(flux)
    if sigma is not None:
        usable = numpy.isfinite(sigma) & (sigma > 0)
        # An error column mostly empty is no error column: its points are not dropped for it.
        if usable[keep].sum() < 0.5 * keep.sum():
            sigma = None
        else:
            keep &= usable
    order = numpy.argsort(x[keep], kind="stable")
    x_unit = table[axis].unit
    flux_unit = table["flux"].unit
    return Spectrum(x[keep][order], flux[keep][order], None if sigma is None else sigma[keep][order],
                    x_unit, flux_unit, source.get("medium", "unknown"), source.get("name", "source"), axis=axis)


def write_product(workdir, run_id, name, extension, write):
    """Writes a product with ``write(path)`` to ``products/<run>_<name>.<ext>``
    atomically, and answers that path from ``workdir``."""
    relative = f"products/{run_id}_{name}.{extension}"
    final = os.path.join(workdir, relative)
    os.makedirs(os.path.dirname(final), exist_ok=True)
    partial = os.path.join(os.path.dirname(final), f".{os.path.basename(final)}.partial-{os.getpid()}")
    write(partial)
    os.replace(partial, final)
    return relative
