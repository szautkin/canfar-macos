# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""The live check of the compute environment (plan 55, layer 2).

What the analyses need is ``requirements.json``, the one list the app reads
too. For ``python3`` as the session runs it, this reports each package:
whether it imports, its version, and where it came from — the image,
Verbinal's own package folder for the image, or the account's
``~/.local``, which can shadow the image's — plus whether numpy's linear
algebra works, whether the project can be written, whether CADC files can
be fetched, the session's scratch room and its cores and memory.

Only facts: which analyses they allow is the app's to say, from its
descriptors.
"""

import http.client
import importlib
import importlib.metadata
import json
import math
import os
import platform
import re
import shutil
import site
import ssl
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request

REQUIREMENTS = os.path.join(os.path.dirname(__file__), "requirements.json")
CERTIFICATE = os.path.expanduser("~/.ssl/cadcproxy.pem")


def requirements(path=REQUIREMENTS):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


# MARK: - Versions

def parse_version(text):
    """``"2.4.6"`` → ``(2, 4, 6)``; ``"2.0rc1"`` → ``(2, 0)``: the leading
    numbers, which is what a minimum compares."""
    numbers = []
    for part in str(text).split("."):
        match = re.match(r"\d+", part)
        if not match:
            break
        numbers.append(int(match.group()))
        if match.end() != len(part):
            break
    return tuple(numbers)


def at_least(found, minimum):
    found, minimum = parse_version(found), parse_version(minimum)
    width = max(len(found), len(minimum))
    return found + (0,) * (width - len(found)) >= minimum + (0,) * (width - len(minimum))


# MARK: - Where a package comes from

class Places:
    """Where packages can come from: Verbinal's folder for this image (first
    on the path while an analysis runs), the account's user site, and the
    image's own site directories."""

    def __init__(self, verbinal=None, user_site=None, image=None):
        self.verbinal = _real(verbinal)
        self.user_site = _real(user_site)
        self.image = [path for path in (_real(p) for p in (image or [])) if path]

    @classmethod
    def of_this_session(cls, verbinal=None):
        user_site = site.getusersitepackages() if site.ENABLE_USER_SITE is not False else None
        image = []
        for entry in sys.path:
            real = _real(entry)
            if not real or not real.endswith(("site-packages", "dist-packages")):
                continue
            if real in (_real(user_site), _real(verbinal)):
                continue
            image.append(real)
        return cls(verbinal, user_site, image)

    def origin(self, path):
        real = _real(path)
        if not real:
            return "unknown"
        for name, root in (("verbinal", self.verbinal), ("userSite", self.user_site)):
            if root and _inside(real, root):
                return name
        if any(_inside(real, root) for root in self.image):
            return "image"
        return "other"


def _real(path):
    return os.path.realpath(path) if path else None


def _inside(path, root):
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def _normalized(name):
    return re.sub(r"[-_.]+", "-", name).lower()


def installed(name, directories):
    """The version of ``name`` installed in ``directories``, or None."""
    if not directories:
        return None
    for distribution in importlib.metadata.distributions(path=list(directories)):
        # A broken .dist-info has no metadata to read.
        metadata = distribution.metadata
        if metadata is not None and _normalized(metadata["Name"] or "") == _normalized(name):
            return distribution.version
    return None


# MARK: - Each requirement

def package(requirement, places):
    """One requirement as this session has it: ``ok``, ``missing``,
    ``tooOld``, ``broken`` (it exists but will not import) or ``shadowed``
    (the account's user site hides the image's or Verbinal's copy)."""
    name = requirement["name"]
    module_name = requirement.get("import", name)
    minimum = requirement.get("minimum")
    report = {"name": name, "minimum": minimum}
    try:
        module = importlib.import_module(module_name)
    except ModuleNotFoundError as error:
        # Missing: the module itself, or a package it is in. Its own submodule
        # or a dependency not found is an install that is broken.
        if error.name and (error.name == module_name or module_name.startswith(error.name + ".")):
            report["status"] = "missing"
        else:
            report.update(status="broken", error=f"ModuleNotFoundError: {error}")
        return report
    except Exception as error:  # an ABI break, a missing symbol: anything import raises
        report.update(status="broken", error=f"{type(error).__name__}: {error}")
        return report
    path = getattr(module, "__file__", None)
    try:
        version = importlib.metadata.version(name)
    except importlib.metadata.PackageNotFoundError:
        version = str(getattr(module, "__version__", "") or "")
    report.update(version=version, origin=places.origin(path), path=path)
    hidden = None
    if report["origin"] == "userSite":
        hidden = installed(name, places.image) or installed(name, [places.verbinal] if places.verbinal else [])
        if hidden:
            report["shadows"] = hidden
    if minimum and not (version and at_least(version, minimum)):
        report["status"] = "tooOld"
    elif hidden:
        report["status"] = "shadowed"
    else:
        report["status"] = "ok"
    return report


# MARK: - The rest of the session

def linear_algebra():
    """A small solve: an import that works can still compute wrongly."""
    try:
        import numpy
        solved = numpy.linalg.solve(numpy.array([[3.0, 1.0], [1.0, 2.0]]), numpy.array([9.0, 8.0]))
        got = [float(v) if math.isfinite(v) else str(float(v)) for v in solved]  # JSON has no NaN
        return {"ok": bool(numpy.allclose(solved, [2.0, 3.0])), "got": got}
    except Exception as error:
        return {"ok": False, "error": f"{type(error).__name__}: {error}"}


def writable(directory):
    try:
        os.makedirs(directory, exist_ok=True)
        probe = os.path.join(directory, f".verbinal-write-check-{os.getpid()}")
        try:
            with open(probe, "w", encoding="utf-8") as handle:
                handle.write("ok")
        finally:
            if os.path.exists(probe):  # a full disk leaves it empty
                os.remove(probe)
        return {"path": directory, "ok": True}
    except OSError as error:
        return {"path": directory, "ok": False, "error": str(error)}


def ssl_context(certificate=CERTIFICATE):
    """TLS for CADC's services, with the person's proxy certificate when
    the session has one — the one way a recipe reaches CADC's files."""
    context = ssl.create_default_context()
    if os.path.isfile(certificate):
        context.load_cert_chain(certificate)
    return context


def cadc(data_url=None, certificate=CERTIFICATE, timeout=15):
    """Whether the person's proxy certificate is here, and a ``HEAD`` on a
    data URL the app names (from its registry), when it names one."""
    report = {"proxyCertificate": os.path.isfile(certificate)}
    if not data_url:
        report["data"] = "notChecked"
        return report
    try:
        context = ssl_context(certificate)
    except (OSError, ssl.SSLError) as error:
        report.update(data="failed", error=f"The proxy certificate could not be read: {error}")
        return report
    try:
        # urlopen also reads file:, ftp: and data: addresses.
        if urllib.parse.urlsplit(str(data_url)).scheme.lower() not in ("https", "http"):
            raise ValueError("The data address is not a web address.")
        request = urllib.request.Request(data_url, method="HEAD")
        with urllib.request.urlopen(request, timeout=timeout, context=context) as response:
            report.update(data="ok", status=response.status)
    except urllib.error.HTTPError as error:
        report.update(data="failed", status=error.code, error=str(error.reason))
    except (urllib.error.URLError, http.client.HTTPException, OSError, ValueError) as error:
        report.update(data="failed", error=str(getattr(error, "reason", error)))
    return report


def scratch():
    """The session's own scratch disk — never the person's storage, whose
    room ``get_storage_quota`` says, not ``disk_usage``."""
    path = "/scratch" if os.path.isdir("/scratch") else tempfile.gettempdir()
    try:
        return {"path": path, "freeBytes": shutil.disk_usage(path).free}
    except OSError as error:
        return {"path": path, "error": str(error)}


def resources(cgroup="/sys/fs/cgroup"):
    """The cores and memory the container may use: its cgroup's limits,
    else what the machine has."""
    cores = memory = None
    words = (_read(os.path.join(cgroup, "cpu.max")) or "").split()
    if len(words) >= 2:
        cores = _cores(words[0], words[1])
    if cores is None:
        cores = _cores(_read(os.path.join(cgroup, "cpu/cpu.cfs_quota_us")),
                       _read(os.path.join(cgroup, "cpu/cpu.cfs_period_us")))
    for path in ("memory.max", "memory/memory.limit_in_bytes"):
        limit = _whole(_read(os.path.join(cgroup, path)))
        if limit is not None and limit < (1 << 60):
            memory = limit
            break
    if cores is None:
        cores = os.cpu_count()
    if memory is None:
        try:
            memory = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
        except (ValueError, OSError, AttributeError):
            memory = None
    return {"cores": cores, "memoryBytes": memory}


def _whole(text):
    """A cgroup file's number; None for ``max`` or anything else."""
    try:
        return int(text)
    except (TypeError, ValueError):
        return None


def _cores(quota, period):
    """A quota over its period; None without a limit (``max``, -1) or one that reads."""
    quota, period = _whole(quota), _whole(period)
    if quota is None or period is None or quota <= 0 or period <= 0:
        return None
    return round(quota / period, 2)


def _read(path):
    try:
        with open(path, encoding="utf-8") as handle:
            return handle.read().strip()
    except OSError:
        return None


# MARK: - The report

def check(request, integrity_report, places=None, requirements_path=REQUIREMENTS):
    """The live check's report for ``request``: its ``workdir`` (the
    project's folder), ``packagesFolder`` and ``dataURL``."""
    wanted = requirements(requirements_path)
    places = places or Places.of_this_session(request.get("packagesFolder"))
    workdir = request.get("workdir") or os.path.expanduser("~/.verbinal/analysis")
    python = platform.python_version()
    return {
        "check": "environment",
        "python": {"path": sys.executable, "version": python,
                   "minimum": wanted.get("python"),
                   "ok": at_least(python, wanted.get("python", "0"))},
        "packages": [package(requirement, places) for requirement in wanted["packages"]],
        "places": {"verbinal": places.verbinal, "userSite": places.user_site, "image": places.image},
        "linearAlgebra": linear_algebra(),
        "writable": {"project": writable(workdir), "cache": writable(os.path.join(workdir, "cache"))},
        "cadc": cadc(request.get("dataURL")),
        "scratch": scratch(),
        "resources": resources(),
        "package": integrity_report,
    }
