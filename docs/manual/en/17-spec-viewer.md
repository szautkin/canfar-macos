# Spec Viewer

Spec Viewer is where spectra are opened, looked at and measured: an HST or JWST extracted spectrum,
an ESPaDOnS product, a one-dimensional image, or a table you wrote yourself. It works without signing
in. Open it from its Home tile, or **Go ▸ Spec Viewer** (⌘9).

This chapter grows with Verbinal 1.4.3: the plot, units, lines, marks and measurements come next.

## Opening a spectrum

- **Open Spectrum…** on the empty viewer, or drop a file onto it.
- With spectra open, **Open Spectrum…** under the list adds another.
- From the [FITS Viewer](04-fits-viewer.md): a table that holds a spectrum has **Open in Spec Viewer**.
- From the [Cube Viewer](05-cube-viewer.md): the spectrum probe's **Send to Spec Viewer** sends the
  spectrum of the pixel probed, on the cube's spectral axis. A velocity axis is shown as frequencies,
  from the cube's rest frequency, and Spec Viewer says so.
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

## The plot

The selected spectrum is drawn at full resolution at every zoom: a narrow line is never averaged away.
Echelle orders alternate in blue and orange, so where they overlap you see both. The cursor reads the
wavelength and flux under it, and, when the file gives an uncertainty, σ and S/N.

- Scroll, ⌘-scroll or pinch to zoom around the pointer; swipe or drag to move along the spectrum.
- ⌥-scroll zooms the flux; **Auto Flux** gives the range back to what is in view.
- ⌘-drag selects a band; **Clear Band**, or Esc, clears it.
- Double-click the plot, or **Fit**, to show the whole spectrum.
- The strip under the plot is the whole spectrum, with what is shown framed on it: drag or click it to
  move the view.

Over the plot, the **Spectral unit** menu shows the axis in Å, nm, µm, cm⁻¹, GHz, MHz or keV, and the
**Flux unit** menu shows the flux in any unit it converts to, such as Jy or AB magnitudes. A choice of
unit only changes what you see: measurements are made on the data in its own units. **±1σ** shows or
hides the band of the file's uncertainty.

## Marks

Marks name what you find on a spectrum: a line, or a band over a stretch of it, such as the window
of a line or of the continuum. They are kept with the file, as wavelengths, so they stay on their
feature in whatever unit you show the spectrum in.

- ⌘-drag a band, then **Mark Band**.
- Right-click the plot, then **Mark a Line Here**.
- The **Marks** list beside the plot names each mark and where it is. Type a mark's label and press
  Return to keep it; click a mark to centre the view on it; its bin deletes it. Right-click a mark on the
  plot to remove it.

Your marks are vermillion, an assistant's bluish green.
