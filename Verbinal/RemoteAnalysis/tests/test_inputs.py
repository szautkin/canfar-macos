# This Source Code Form is subject to the terms of the Mozilla Public
# License, v. 2.0. If a copy of the MPL was not distributed with this
# file, You can obtain one at https://mozilla.org/MPL/2.0/.
#
# Copyright (C) 2025-2026 Serhii Zautkin

"""A run's sources of every kind (plan 55 2.10): photometry as the app
sends it, and images where they are — sent with the run, in the person's
home, or fetched once into the project's cache. These need numpy and
astropy: they run on the compute image, and are skipped elsewhere."""

import io
import os
import shutil
import tempfile
import unittest
import unittest.mock

import support  # noqa: F401

try:
    import numpy
    from astropy.io import fits
    HAVE_SCIENCE = True
except ImportError:
    HAVE_SCIENCE = False

from verbinal_analysis import envelope, inputs

PHOTOMETRY = """# %ECSV 1.0
# ---
# datatype:
# - {name: band, datatype: string}
# - {name: wavelength, unit: um, datatype: float64}
# - {name: flux, unit: mJy, datatype: float64}
# - {name: uncertainty, unit: mJy, datatype: float64}
# schema: astropy-2.0
band wavelength flux uncertainty
"WISE W1" 3.4 12.5 0.4
"2MASS J" 1.235 20.1 0.6
"WISE W2" 4.6 9.0 nan
"""


def image_hdus(shape=(20, 30)):
    data = numpy.arange(shape[0] * shape[1], dtype=float).reshape(shape)
    header = fits.Header()
    header.update(CTYPE1="RA---TAN", CTYPE2="DEC--TAN", CRVAL1=10.0, CRVAL2=40.0, CRPIX1=15.0, CRPIX2=10.0,
                  CDELT1=-0.0001, CDELT2=0.0001, FILTER="r", EXPTIME=30.0)
    return fits.HDUList([fits.PrimaryHDU(), fits.ImageHDU(data, header=header, name="SCI")])


@unittest.skipUnless(HAVE_SCIENCE, "needs numpy and astropy: runs on the compute image")
class InputsTests(unittest.TestCase):
    def setUp(self):
        self.workdir = tempfile.mkdtemp(prefix="verbinal-inputs-")
        os.makedirs(os.path.join(self.workdir, "runs", "r1", "inputs"))

    def tearDown(self):
        shutil.rmtree(self.workdir, ignore_errors=True)

    def test_photometry_is_read_in_order_with_its_bands_and_missing_sigma(self):
        with open(os.path.join(self.workdir, "runs", "r1", "inputs", "0.ecsv"), "w", encoding="utf-8") as handle:
            handle.write(PHOTOMETRY)
        request = {"inputs": [{"kind": "photometry", "table": "runs/r1/inputs/0.ecsv", "name": "sed.csv"}]}
        found = inputs.photometry(request, self.workdir)
        self.assertEqual(found.bands, ["2MASS J", "WISE W1", "WISE W2"])
        numpy.testing.assert_allclose(found.x, [1.235, 3.4, 4.6])
        self.assertTrue(numpy.isnan(found.sigma[2]))
        import astropy.units as u
        self.assertEqual(found.x_unit, u.um)
        self.assertEqual(found.flux_unit, u.mJy)

    def test_an_image_sent_with_the_run_is_opened_at_its_image_with_its_wcs(self):
        image_hdus().writeto(os.path.join(self.workdir, "runs", "r1", "inputs", "0.fits"))
        request = {"inputs": [{"kind": "image", "file": "runs/r1/inputs/0.fits", "name": "r.fits"}]}
        found = inputs.image(request, self.workdir)
        self.assertEqual(found.data.shape, (20, 30))
        self.assertEqual(found.header["FILTER"], "r")
        self.assertIsNotNone(found.wcs)
        self.assertEqual(found.hdu, "SCI")

    def test_an_image_in_the_persons_home_is_read_where_it_is(self):
        home = tempfile.mkdtemp(prefix="verbinal-home-")
        old = os.environ.get("HOME")
        try:
            os.environ["HOME"] = home
            image_hdus().writeto(os.path.join(home, "m31.fits"))
            found = inputs.image({"inputs": [{"kind": "image", "file": "~/m31.fits"}]}, self.workdir)
            self.assertEqual(found.path, os.path.join(home, "m31.fits"))
        finally:
            if old is not None:
                os.environ["HOME"] = old
            shutil.rmtree(home, ignore_errors=True)

    def test_an_archive_image_is_fetched_once_into_the_cache(self):
        elsewhere = tempfile.mkdtemp(prefix="verbinal-archive-")
        try:
            original = os.path.join(elsewhere, "cfht.fits")
            image_hdus().writeto(original)
            with open(original, "rb") as handle:
                served = handle.read()
            asked = []

            def urlopen(url, timeout=None, context=None):
                asked.append(url)
                return io.BytesIO(served)

            source = {"kind": "image", "url": "https://archive.test/cfht.fits", "checksum": "md5:abc", "name": "cfht.fits"}
            with unittest.mock.patch("urllib.request.urlopen", urlopen):
                found = inputs.image({"inputs": [source]}, self.workdir)
                self.assertTrue(found.path.startswith(os.path.join(self.workdir, "cache")))
                again = inputs.image({"inputs": [source]}, self.workdir)
            self.assertEqual(again.path, found.path, "the cached copy, not asked again")
            self.assertEqual(asked, [source["url"]])
            self.assertEqual([n for n in os.listdir(os.path.join(self.workdir, "cache")) if "partial" in n], [])
        finally:
            shutil.rmtree(elsewhere, ignore_errors=True)

    def test_a_source_outside_the_run_or_without_an_image_is_refused_by_name(self):
        fits.HDUList([fits.PrimaryHDU(), fits.BinTableHDU.from_columns([fits.Column(name="a", format="E", array=[1.0])])]) \
            .writeto(os.path.join(self.workdir, "runs", "r1", "inputs", "table.fits"))
        for source in ({"file": "../secret.fits"}, {"file": "/etc/passwd"}, {"file": "runs/r1/inputs/none.fits"},
                       {"file": "runs/r1/inputs/table.fits"}, {"name": "nothing"}):
            with self.assertRaises(envelope.InvalidInput) as raised:
                inputs.image({"inputs": [dict(source, kind="image")]}, self.workdir)
            self.assertEqual(raised.exception.input, "sources", source)


if __name__ == "__main__":
    unittest.main()
