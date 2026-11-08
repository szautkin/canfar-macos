# Spec Viewer

Spec Viewer is where spectra are opened, looked at and measured: an HST or JWST extracted spectrum,
an ESPaDOnS product, a one-dimensional image, or a table you wrote yourself. It works without signing
in. Open it from its Home tile, or **Go ▸ Spec Viewer** (⌘9).

This chapter grows with Verbinal 1.4.3: measurements and analyses come next.

## Opening a spectrum

- **Open Spectrum…** on the empty viewer, or drop a file onto it.
- With spectra open, **Open Spectrum…** under the list adds another.
- From the [FITS Viewer](04-fits-viewer.md): a table that holds a spectrum has **Open in Spec Viewer**.
- From [Research](03-research.md): **Open In** on any file of an observation, such as its `_x1d`.
- From [Search](02-search.md): **Open in Spec Viewer** on a spectrum's detail. It finds which file is
  the spectrum from the files' headers and keeps it in Research.
- From [Storage](09-storage.md): **Open** on a FITS spectrum, or **Open in Spec Viewer** on a table.
- From the [Cube Viewer](05-cube-viewer.md): the spectrum probe's **Send to Spec Viewer** sends the
  spectrum of the pixel probed, on the cube's spectral axis. A velocity axis is shown as frequencies,
  from the cube's rest frequency, and Spec Viewer says so. A circle's or a box's **Send Its Spectrum to
  Spec Viewer** sends the mean spectrum of the spaxels inside it.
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

## Projects

A project keeps spectra worked on together, and how they are shown: their units, the line lists and
z, and the one selected. It saves itself as you change them. Marks are not copied into it: they stay
with each file, so a file shows its marks in any project, and outside one.

- **Where it is kept.** In your CANFAR storage first, in `Verbinal-Analysis/<name>/project.json`: it
  opens on any Mac you sign in on, and offline from this one, from this Mac's copy. On this Mac when
  you choose so, and when you are signed out or your account has no CANFAR storage. Spec Viewer says
  that once, and then a laptop badge beside the project's name says it. A cloud badge means storage.
- **The project menu**, over the sources (or **Projects** on the empty viewer):
  - **New Project…**: its name, where it is kept, and the spectra open go in it. With none open, it
    starts empty and keeps those you open.
  - **Open Project**: every project, a cloud for storage and a laptop for this Mac. It opens each file
    from where it is: your storage, Research, or this Mac. A file this Mac does not have stays in the
    project and is named under it, **Not on this Mac**. Open it from Research or your storage and it is
    shown.
  - **Copy to CANFAR Storage…**: a project made on this Mac, once you are signed in. It opens from
    storage after, and the copy on this Mac stays until you remove it.
  - **Remove the Copy on This Mac…**: only for a project that is in your storage too. It stays there.
  - **Close Project**: the project and its spectra.
- **Two Macs.** Each save is one revision on. When another Mac saved the project since this one read
  it, the two are merged field by field: a spectrum either added is kept, and where both changed the
  same thing, storage's is kept. Without the network, changes are kept on this Mac (the bar says so)
  and sent with the next save.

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

Everything the plot does has a control over it. **?** lists every gesture.

- **Move · Select Band · Mark Line** says what a drag on the plot does: move along the spectrum, select
  a band, or, with a click, mark a line. Esc goes back to **Move**.
- The magnifiers zoom out and in around the middle of the view (⌘− and ⌘+); **Fit**, ⌥⌘0 or a
  double-click shows the whole spectrum.
- Scroll, ⌘-scroll or pinch to zoom around the pointer; swipe or drag to move along the spectrum.
- ⌥-scroll zooms the flux; **Auto Flux** gives the range back to what is in view.
- ⌘-drag selects a band, whatever the tool; **Clear Band**, or Esc, clears it.
- The strip under the plot is the whole spectrum, with its marks and the band, and the stretch the plot
  shows framed on it. Drag the frame to move it, one of its edges to widen or narrow it, or anywhere else
  to draw a new one; a click centres it there, and a double-click shows it all.

Over the plot, the **Spectral unit** menu shows the axis in Å, nm, µm, cm⁻¹, GHz, MHz or keV, and the
**Flux unit** menu shows the flux in any unit it converts to, such as Jy or AB magnitudes. A choice of
unit only changes what you see: measurements are made on the data in its own units. **±1σ** shows or
hides the band of the file's uncertainty.

## Lines and redshift

**Lines** over the plot lays known lines over the spectrum, from lists kept in Verbinal with their sources
(the SDSS line list and the NIST Atomic Spectra Database):

- **Nebulae and galaxies**: Hα, Hβ, [O III], [N II], [S II], [O II] and the other emission lines of H II
  regions, planetary nebulae and star-forming galaxies.
- **Stars and galaxies, absorption**: Ca II H and K, Mg b, Na D, the Ca II triplet and the Balmer lines.
- **Ultraviolet: quasars and hot stars**: Lyα, C IV, C III], Mg II and their neighbours, seen in the
  optical at a quasar's redshift.
- **Near-infrared hydrogen and helium**: the Paschen and Brackett lines, and helium at 1.083 µm.

The lines are drawn at the redshift in the **z** field beside the menu: type it, or step it. Each list is
written in vacuum. A spectrum in air gets air wavelengths (Morton 2000), and **Wavelengths** in the menu
chooses air or vacuum when the file does not say. Move the pointer near a line and the readout says how far
it is from that line, in km/s. Right-click a line, then **Mark Hα Here**, to keep it as a mark of yours,
named. The lists, their z and their medium go on an exported figure's legend.

## Marks

Marks name what you find on a spectrum: a line, or a band over a stretch of it, such as the window
of a line or of the continuum. They are kept with the file, as wavelengths, so they stay on their
feature in whatever unit you show the spectrum in.

- With **Select Band** (or ⌘-drag), select a band, then **Mark Band**.
- With **Mark Line**, click the plot where the line is. Or right-click the plot, then **Mark a Line Here**.
- The **Marks** list beside the plot gives each mark and where it is in the unit shown, in order along
  the spectrum as the plot draws them. Type a mark's label and press Return to keep it; click a mark to
  pick it out and centre the view on it; its bin deletes it. Right-click a mark on the plot to remove it.
- ⌘Z takes back a mark you added, renamed or removed; ⇧⌘Z does it again.
- **Filter marks…** finds marks by the words of their labels or by where they are: "Hα", "Ha" and
  "H alpha" all find Hα, "OIII" finds [O III], and "656" finds what is at 656 nm. Its menu shows only
  lines, bands or labels, and only yours or the assistant's. The list counts what is found ("2 of 7"),
  the plot and the strip show the rest faint, and the words also find the marks in the other spectra
  open, under **In other sources**: a click shows that spectrum at its mark.
- **‹ ›** step to the mark before or after along the spectrum, among those found.

Labels close together are written one under the other, so none covers another.

Your marks are vermillion, an assistant's bluish green.

## Export

**Export…** over the plot saves a figure of the spectrum or its data, of all of it or a part, as the
FITS and Cube viewers do:

- **Whole spectrum**, the **View on screen**, the **Selected band**, or **Around** the mark picked out (a
  band with its width again on each side; a line with ±0.5 % of its wavelength, ±1,500 km/s).
- A **Figure** is the plot as you see it — its units, ±1σ band and marks — on the plate every viewer's
  figure has: the object, the instrument, the file and when the figure was made at the top; under it, a
  legend of what of the spectrum it is (the region and its range), the flux unit, the number of points,
  the date observed, the resolving power, air or vacuum, and the marks; where the spectrum came from
  (CADC's observation, your storage or this Mac, and its program); and "Exported from Verbinal". An ECSV says
  where it came from in its header too. Choose its theme, font, text colour and scale; Spec Viewer keeps your choices. With a
  transparent background the preview shows a checkerboard where the page will show through: Journal
  light's dark ink is for a light page, Cockpit dark's light ink for a dark one. Save it as PNG at 2× or
  4×, or as a PDF.
- **Data** is a table of the points: ECSV, which astropy reads with its units and what is known of the
  spectrum, or CSV, with each column's unit in its name. Write it in the units shown or the file's own.
  Spec Viewer opens what it writes.

When you keep your results in CANFAR storage, exports go there too (Settings ▸ Storage).
