# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""Where several spectra are measured from (plan 59 1.3): one medium, one
frame — what Stack epochs and Radial velocity both need, in one place.

Air against vacuum alone is 83 km/s; heliocentric against barycentric up
to 13 m/s; two epochs half a year apart, uncorrected, up to 60 km/s. A
spectrum its file — or the person — says is already in a frame is never
corrected again; one not in a frame gets astropy's barycentric correction
from its time, position and observatory, or, when one of them is not
known, stays as observed, and is named.

Air is put in vacuum by the inverse Verbinal's own ``AirVacuum`` uses (the
IAU standard, Morton 2000, as VALD inverts it, N. Piskunov), with its floor:
below 2000 Å air and vacuum are the same. The kit's test and the case below
hold the same numbers (plan 59 Q4).
"""

import math

from .known_answers import case

#: km/s.
C_KMS = 299792.458
#: Below it (Å) air and vacuum are taken to be the same, as the IAU's formula is for air.
AIR_FLOOR = 2000.0
#: What a spectrum not in a frame is, and stays when it cannot be corrected.
OBSERVED = "as observed"


def air_to_vacuum(angstrom):
    """Air wavelengths (Å) in vacuum; those below 2000 Å as they are."""
    import numpy

    a = numpy.asarray(angstrom, dtype=float)
    # The formula has poles below the floor, and 0 pads a spectrum: not evaluated there.
    s2 = (1e4 / numpy.where(a >= AIR_FLOOR, a, AIR_FLOOR)) ** 2
    n = 1 + 8.336624212083e-5 + 2.408926869968e-2 / (130.1065924522 - s2) + 1.599740894897e-4 / (38.92568793293 - s2)
    out = numpy.where(a >= AIR_FLOOR, a * n, a)
    return float(out) if out.ndim == 0 else out


def media(observations):
    """The media of these spectra, and whether air is put in vacuum: only
    when both are there; unknown is left as it is."""
    found = {observation.get("medium", "unknown") for observation in observations}
    return found, "air" in found and "vacuum" in found


def correction(observation, kind="auto"):
    """A spectrum's velocity correction to add, in km/s, and the frame it
    is then in: 0 for one already in a frame, or for ``kind`` ``none``; None
    when it needs one that cannot be computed."""
    frame = observation.get("frame")
    if frame and str(frame).strip().lower() not in ("observed", OBSERVED):
        return 0.0, str(frame)
    if kind == "none":
        return 0.0, OBSERVED
    value = barycentric(observation)
    return (None, None) if value is None else (value, "barycentric")


def barycentric(observation):
    """astropy's barycentric correction at the exposure's middle, in km/s;
    None without its time, position and observatory. IERS's own bundled
    table: a session need not reach out, and it changes this by far less
    than a m/s."""
    time = observation_time(observation)
    needed = [_number(observation.get(key)) for key in ("ra", "dec", "latitude", "longitude")]
    exposure = _number(observation.get("exposure") or 0.0)
    elevation = _number(observation.get("elevation") or 0.0)
    if any(value is None for value in [time, exposure, elevation, *needed]):
        return None
    if abs(needed[1]) > 90 or abs(needed[2]) > 90:  # no such declination or latitude
        return None
    import astropy.units as u
    from astropy.coordinates import EarthLocation, SkyCoord
    from astropy.time import Time
    from astropy.utils import iers

    ra, dec, latitude, longitude = needed
    middle = time + exposure / 2 / 86400
    place = EarthLocation.from_geodetic(longitude * u.deg, latitude * u.deg, elevation * u.m)
    with iers.conf.set_temp("auto_download", False), iers.conf.set_temp("auto_max_age", None), \
            iers.conf.set_temp("iers_degraded_accuracy", "ignore"):
        sky = SkyCoord(ra * u.deg, dec * u.deg, frame="icrs")
        value = sky.radial_velocity_correction(kind="barycentric", obstime=Time(middle, format="mjd", scale="utc"), location=place)
    return float(value.to_value(u.km / u.s))


def observation_time(observation):
    """When it was observed, as an MJD; None when only a day is known: the
    Earth's speed along a line of sight changes by 0.5 km/s in a day."""
    mjd = _number(observation.get("mjd"))
    if mjd is not None:
        return mjd
    date = observation.get("date_obs")
    if date and "T" in str(date):
        from astropy.time import Time
        try:
            return _number(Time(str(date), scale="utc").mjd)
        except ValueError:  # "TBD", or another placeholder
            return None
    return None


def _number(value):
    """``value`` as a finite float; None when it is not one."""
    try:
        number = float(value)
    except (TypeError, ValueError):
        return None
    return number if math.isfinite(number) else None


def shifted(x, velocity_kms, axis="wavelength"):
    """``x`` seen from a frame moving at ``velocity_kms`` (added, as a
    correction is): a wavelength grows by (1 + v/c), a frequency, an energy
    or a wavenumber shrinks by it."""
    import numpy

    factor = 1.0 + float(velocity_kms) / C_KMS
    x = numpy.asarray(x, dtype=float)
    return x * factor if axis == "wavelength" else x / factor


# MARK: - Its known answer: the numbers the kit's AirVacuum test holds

@case("verbinal_analysis.frames", ["numpy"], {"halpha": 6564.61, "sodium": 5891.583, "lyman": 1215.67}, rel=2e-6,
      blames="verbinal_analysis")
def _known_answer():
    return {"halpha": air_to_vacuum(6562.79), "sodium": air_to_vacuum(5889.950), "lyman": air_to_vacuum(1215.67)}
