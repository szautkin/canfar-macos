# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""A run's sources, as the app sent them, and its products, as it keeps them.

The app sends each source as its viewer reads it (plan 55 2.3, 2.10): a
spectrum as ECSV with its units, cut to the band, so a recipe fits exactly
what the person sees; photometry as ECSV too, a row per band. An image is
not moved: one in the person's storage is read where it is, one only on
their Mac comes with the run, and one in CADC's archive is fetched by the
session into the project's ``cache/``, once. A product is written beside its
place and renamed there, so a reader sees all of it or none.
"""

import hashlib
import os

from .envelope import InvalidInput


class Spectrum:
    """One source's points, in order along the axis: ``x``, ``flux`` and
    ``sigma`` (None without an error column), with their astropy units;
    ``observation``, what the app read of when, where and in what frame.

    A unit astropy cannot do arithmetic with is None, and its text is kept
    as ``flux_unit_text``: a result is then in the file's own unit, said as
    the file says it, never a traceback (plan 59 1.1)."""

    def __init__(self, x, flux, sigma, x_unit, flux_unit, medium, name, axis="wavelength", observation=None,
                 flux_unit_text=None, described=None):
        # What the analyses that compare spectra read of each (``frames``): its medium and its axis's kind.
        self.observation = dict(observation or {}, medium=medium, axis=axis)
        self.axis = axis
        self.x = x
        self.flux = flux
        self.sigma = sigma
        self.x_unit = x_unit
        self.flux_unit = flux_unit
        self.flux_unit_text = flux_unit_text
        self.medium = medium
        self.name = name
        # What it is, as the app sent it (``DESCRIBED``): what a product carries of it.
        self.described = dict(described or {})

    @property
    def x_said(self):
        """The axis's unit as a result says it."""
        return _said(self.x_unit) or ""

    @property
    def flux_said(self):
        """The flux's unit as a result says it: astropy's, else the file's
        own text, else relative."""
        return _said(self.flux_unit) or self.flux_unit_text or "relative"

    @property
    def line_flux_said(self):
        """A line's flux unit, the flux's times the axis's, as a result says it."""
        if _said(self.flux_unit) and self.x_unit is not None:
            return (self.flux_unit * self.x_unit).to_string()
        if self.flux_unit_text:
            return f"{self.flux_unit_text} {self.x_said}".strip()
        return self.x_said or "relative"


def _said(unit):
    """``unit``'s text, or None for no unit or a dimensionless one."""
    if unit is None:
        return None
    return unit.to_string() or None


def arithmetic_unit(unit):
    """``unit`` when astropy can do arithmetic with it; None, with its text,
    when it cannot (an unrecognized spelling) or there is none."""
    if unit is None:
        return None, None
    from astropy import units as u
    if isinstance(unit, u.UnrecognizedUnit):
        return None, str(unit)
    return unit, None


def spectrum(request, workdir, index=0):
    """The source at ``index`` of the request, read from its table: every
    segment's points together, in order, the non-finite ones left out."""
    import numpy
    from astropy.table import Table

    source = _source(request, index)
    table = Table.read(_inside(workdir, source.get("table", ""), source), format="ascii.ecsv")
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
    x_unit, _ = arithmetic_unit(table[axis].unit)
    flux_unit, unread = arithmetic_unit(table["flux"].unit)
    # A unit Verbinal does not know comes as none, its text in the meta.
    flux_text = table.meta.get("flux_unit_text") or unread
    # The table says its medium too, so its code as Python reads what the run read.
    medium = source.get("medium") or table.meta.get("medium", "unknown")
    described = {key: table.meta[key] for key in DESCRIBED if table.meta.get(key) is not None}
    described["medium"] = medium
    if flux_unit is None and flux_text:
        described["flux_unit_text"] = flux_text
    return Spectrum(x[keep][order], flux[keep][order], None if sigma is None else sigma[keep][order],
                    x_unit, flux_unit, medium, source.get("name") or table.meta.get("name", "source"), axis=axis,
                    observation=_observation(table.meta), flux_unit_text=None if flux_unit is not None else flux_text,
                    described=described)


# What a source is, as the app sends it in its table's meta (``Observation.described``): what a run's
# product carries of its sources, so it opens in Spec Viewer as they did (plan 66 piece 0) — its time and
# site too, so a product of a spectrum not yet in a frame can still be put in one (plan 68 T6).
DESCRIBED = ("object", "ra", "dec", "telescope", "instrument", "program", "date_obs", "mjd", "exposure", "latitude",
             "longitude", "elevation", "resolving_power", "temperature_scale", "rest_frequency", "rest_wavelength",
             "velocity_convention", "source_frame", "line", "frame", "frame_velocity", "medium", "flux_unit_text")

#: What puts a spectrum in a frame: its time and site. A product already in one carries none of it, so
#: nothing corrects it a second time (plan 68 T6).
WHEN_AND_WHERE = ("mjd", "exposure", "latitude", "longitude", "elevation")


def carried(sources):
    """What every one of ``sources`` says alike of itself: what their
    product carries. One source's is all of its own; a stack's, what its
    epochs share."""
    if not sources:
        return {}
    shared = {}
    for key in DESCRIBED:
        values = [source.described.get(key) for source in sources]
        if values[0] is not None and all(value == values[0] for value in values):
            shared[key] = values[0]
    return shared


def _observation(meta):
    """When, where and in what frame, as the app wrote them in the table's
    meta; numbers as numbers. Absent for an analysis that does not ask."""
    found = {}
    for key in ("mjd", "exposure", "ra", "dec", "latitude", "longitude", "elevation", "frame_velocity"):
        if meta.get(key) is not None:
            found[key] = float(meta[key])
    for key in ("date_obs", "telescope", "frame"):
        if meta.get(key):
            found[key] = str(meta[key])
    return found


def write_product(workdir, run_id, name, extension, write):
    """Writes a product with ``write(path)`` to ``products/<run>_<name>.<ext>``
    atomically, and answers that path from ``workdir``."""
    file_name = f"{run_id}_{name}.{extension}"
    if os.path.basename(file_name) != file_name:
        raise InvalidInput("runID", f"A run's name cannot hold a path: {run_id}")
    relative = f"products/{file_name}"
    final = os.path.join(workdir, relative)
    os.makedirs(os.path.dirname(final), exist_ok=True)
    partial = os.path.join(os.path.dirname(final), f".{os.path.basename(final)}.partial-{os.getpid()}")
    try:
        write(partial)
        os.replace(partial, final)
    finally:
        # A write that failed leaves nothing behind.
        if os.path.exists(partial):
            os.remove(partial)
    return relative


# MARK: - Photometry

class Photometry:
    """One source's flux points, in order along the axis: ``x``, ``flux``
    and ``sigma`` (NaN where a point has none), each band's name, and the
    units (None for one astropy cannot do arithmetic with)."""

    def __init__(self, x, flux, sigma, bands, x_unit, flux_unit, name, axis="wavelength"):
        self.axis = axis
        self.x = x
        self.flux = flux
        self.sigma = sigma
        self.bands = bands
        self.x_unit = x_unit
        self.flux_unit = flux_unit
        self.name = name


def photometry(request, workdir, index=0):
    """The photometry at ``index`` of the request, read from its table."""
    import numpy
    from astropy.table import Table

    source = _source(request, index)
    table = Table.read(_inside(workdir, source.get("table", ""), source), format="ascii.ecsv")
    names = table.colnames
    if "flux" not in names or len(names) < 2:
        raise InvalidInput("sources", f"{source.get('name', 'The photometry')} came without its flux column.")
    axis = next((n for n in names if n in ("wavelength", "frequency", "energy", "wavenumber")), None)
    if axis is None:
        raise InvalidInput("sources", f"{source.get('name', 'The photometry')} came without its bands' wavelength.")
    x = numpy.asarray(table[axis], dtype=float)
    flux = numpy.asarray(table["flux"], dtype=float)
    sigma = numpy.asarray(table["uncertainty"], dtype=float) if "uncertainty" in names else numpy.full_like(flux, numpy.nan)
    bands = [str(b) for b in table["band"]] if "band" in names else [""] * len(x)
    keep = numpy.isfinite(x) & numpy.isfinite(flux)
    order = numpy.argsort(x[keep], kind="stable")
    sigma = numpy.where(numpy.isfinite(sigma) & (sigma > 0), sigma, numpy.nan)[keep][order]
    x_unit, _ = arithmetic_unit(table[axis].unit)
    flux_unit, _ = arithmetic_unit(table["flux"].unit)
    return Photometry(x[keep][order], flux[keep][order], sigma, [bands[i] for i in numpy.flatnonzero(keep)[order]],
                      x_unit, flux_unit, source.get("name", "photometry"), axis=axis)


# MARK: - Images

class Image:
    """One image: its pixels (``data``, float, NaN where blank), its header,
    its WCS when it has a celestial one, and where its file is."""

    def __init__(self, data, header, wcs, path, name, hdu):
        self.data = data
        self.header = header
        self.wcs = wcs
        self.path = path
        self.name = name
        self.hdu = hdu


def image(request, workdir, index=0, timeout=300):
    """The image at ``index`` of the request: its file — in the person's
    home (``~/…``), sent with the run (``runs/…``), or fetched from its
    ``url`` into ``cache/`` once — opened at its HDU (``hdu``, else the first
    with an image)."""
    import numpy
    from astropy.io import fits
    from astropy.wcs import WCS

    source = _source(request, index)
    path = image_path(source, workdir, timeout=timeout)
    name = source.get("name", os.path.basename(path))
    with fits.open(path, memmap=False) as hdus:
        wanted = source.get("hdu")
        if wanted is not None:
            try:
                hdu = hdus[wanted]
            except (KeyError, IndexError):
                raise InvalidInput("sources", f"{name} has no HDU {wanted}.")
        else:
            hdu = next((h for h in hdus if getattr(h, "data", None) is not None and h.data.ndim >= 2), None)
            if hdu is None:
                raise InvalidInput("sources", f"{name} holds no image.")
        if hdu.data is None:
            raise InvalidInput("sources", f"{name}'s HDU {wanted} holds no data.")
        try:
            data = numpy.asarray(hdu.data, dtype=float)
        except (TypeError, ValueError):
            raise InvalidInput("sources", f"{name}'s HDU {wanted} is a table, not an image.")
        # An extension without a name is known by its place.
        found = wanted if wanted is not None else hdu.name or next(i for i, h in enumerate(hdus) if h is hdu)
        while data.ndim > 2 and data.shape[0] == 1:
            data = data[0]
        if data.ndim != 2:
            raise InvalidInput("sources", f"{name}'s HDU {found} is not an image: it has {data.ndim} axes.")
        header = hdu.header.copy()
    try:
        wcs = WCS(header, naxis=2)
        wcs = wcs if wcs.has_celestial else None
    except Exception:
        wcs = None
    return Image(data, header, wcs, path, name, found)


def image_path(source, workdir, timeout=300):
    """Where an image's file is on this session, fetching it first when it
    is CADC's and not yet in ``cache/``."""
    if source.get("file"):
        given = source["file"]
        if given.startswith("~"):
            # The person's own home, named as theirs and never climbed out of.
            if not given.startswith("~/") or ".." in given.split("/"):
                raise InvalidInput("sources", f"{source.get('name', 'A source')} is not in your home folder: {given}")
            path = os.path.expanduser(given)
        else:
            path = _inside(workdir, given, source)
        if not os.path.isfile(path):
            raise InvalidInput("sources", f"{source.get('name', given)} is not at {given}.")
        return path
    url = source.get("url")
    if not url:
        raise InvalidInput("sources", f"{source.get('name', 'An image')} came with neither its file nor its URL.")
    key = source.get("checksum") or url
    cached = os.path.join(workdir, "cache", hashlib.sha256(key.encode()).hexdigest()[:24] + ".fits")
    if not os.path.isfile(cached):
        _fetch(url, cached, timeout)
    return cached


def _fetch(url, path, timeout):
    """``url`` into ``path``, written beside and renamed, with the person's
    proxy certificate — CADC's files are theirs to read. Only the web: a
    ``file:`` URL would copy any file of the session into the project."""
    import http.client
    import shutil
    import urllib.error
    import urllib.parse
    import urllib.request

    from .environment import ssl_context
    os.makedirs(os.path.dirname(path), exist_ok=True)
    partial = f"{path}.partial-{os.getpid()}"
    try:
        scheme = urllib.parse.urlsplit(url).scheme
        if scheme not in ("https", "http"):
            raise InvalidInput("sources", f"The image's address is not a web one: {url}")
        context = ssl_context() if scheme == "https" else None
        with urllib.request.urlopen(url, timeout=timeout, context=context) as response, open(partial, "wb") as out:
            shutil.copyfileobj(response, out, 1 << 20)
        os.replace(partial, path)
    except (urllib.error.URLError, http.client.HTTPException, OSError, ValueError) as error:
        raise InvalidInput("sources", f"The image could not be fetched from CADC: {getattr(error, 'reason', error)}")
    finally:
        if os.path.exists(partial):
            os.remove(partial)


# MARK: - Where a source is

def _source(request, index):
    sources = request.get("inputs") or []
    if index >= len(sources):
        raise InvalidInput("sources", f"The analysis needs source {index + 1}, and {len(sources)} came.")
    return sources[index]


def _inside(workdir, relative, source):
    """``relative`` within ``workdir``: a source never reaches outside it."""
    if not relative or os.path.isabs(relative) or ".." in relative.split("/"):
        raise InvalidInput("sources", f"{source.get('name', 'A source')} is not in the run's folder: {relative}")
    return os.path.join(workdir, relative)
