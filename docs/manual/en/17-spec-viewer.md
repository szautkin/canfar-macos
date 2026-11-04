# Spec Viewer

Spec Viewer is where spectra are opened, looked at and measured: an HST or JWST extracted spectrum,
an ESPaDOnS product, a one-dimensional image, or a table you wrote yourself. It works without signing
in. Open it from its Home tile, or **Go ▸ Spec Viewer** (⌘9).

This chapter grows with Verbinal 1.4.3: the plot, units, lines, marks and measurements come next.

## Opening a spectrum

- **Open Spectrum…** on the empty viewer, or drop a file onto it.
- With spectra open, **Open Spectrum…** under the list adds another.
- It reads:
  - FITS tables, such as an HST `_x1d`, a JWST `x1d` or an SDSS spectrum;
  - images whose rows are a spectrum, such as CFHT ESPaDOnS products;
  - one-dimensional images with a wavelength axis;
  - CSV and ECSV tables.

A file that holds no spectrum says so, and nothing else changes.

## Sources

Each file opened is a source in the list on the left; the one selected is shown. **Close**, in a
source's menu, closes it.

Some files hold more than one spectrum. An ESPaDOnS product holds four: normalized or not, each with
or without the automatic wavelength correction. **Spectrum** chooses which one is shown.

## What was read

Beside the list, Spec Viewer says what it read and how:

- **Read as**: the kind of file, and the columns or rows it took.
- **Points** and **Range**: the spectrum's size, in its own unit.
- **Flux** and **Uncertainty**: the flux unit, as the file wrote it, and whether the file gives an
  uncertainty.
- **Wavelengths**: in air, in vacuum, or not said.
- **Already corrected**: a velocity correction the file's pipeline already applied, such as the
  heliocentric one in an ESPaDOnS product. A radial velocity measured on it must not be corrected
  again.
- **Taken, as the file does not say**: every unit or fact the file left out, and what Spec Viewer took
  for it. An ESPaDOnS product, for one, writes its wavelengths in nm without saying so.
