# Spec Viewer

Spec Viewer is where spectra are opened, looked at and measured: an HST or JWST extracted spectrum,
an ESPaDOnS product, a one-dimensional image, or a table you wrote yourself. It works without signing
in. Open it from its Home tile, or **Go ▸ Spec Viewer** (⌘9).

What is measured from spectra — a line's profile, the continuum, epochs stacked, radial velocities, a
redshift — runs on CANFAR, on your own compute session: see [Analyses](#analyses).

## Opening a spectrum

- **In a project** (see [Projects](#projects)): **Add Source** under its list — **From This Mac…**,
  **From Research** or **From Storage** — or drop a file onto the viewer.
- **Without a project**, to look at a file: **Open…** on the start screen, or drop a file onto it. The
  analyses need a project.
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
  - separate flux, wavelength and blaze images, a row an order, such as CFHT SPIRou `e` files;
  - one-dimensional images with a wavelength axis;
  - cubes of one pointing along a spectral axis, such as JCMT ACSIS reduced spectra: the axis as the file
    writes it (a frequency stays a frequency), σ from the variance beside it, and the intensity in K on
    the temperature scale the file names (TA*, the corrected antenna temperature, for JCMT) — never turned
    into a flux, which would need the telescope's efficiencies;
  - CSV and ECSV tables.

A file that holds no spectrum says so, and nothing else changes.

With a project open, a file opened from another screen goes into it only when you say so: Spec Viewer
asks **Add b.fits to “16293-2422”?** — **Add** or **Cancel**.

## Sources

Each file opened is a source in the list on the left; the one selected is shown. In a project, a
source's menu has **Remove from Project**: it takes the file out of the project and never deletes it,
and **Edit ▸ Undo** puts it back as it was. Without a project, **Close** closes it. **Show in Finder**
shows its file.

**Delete…**, below it in a project, is the file itself, and asks first. It names the other projects
that refer to the file — they keep it, shown as not found — and who deletes it: a file only this Mac
has goes to the Trash (and out of the project) with **Move to Trash**; one Research keeps is deleted
there, by Research's rules (**Show in Research**); one from your storage is deleted in Storage, which
asks first (**Show in Storage**).

Some files hold more than one spectrum. An ESPaDOnS product holds four: normalized or not, each with
or without the automatic wavelength correction. A SPIRou `e` file holds two for each fibre — divided by
its blaze, the flat view it opens on, and as extracted — the science fibre, AB, first. Its wavelengths
are vacuum, as measured on Gl 251's K I and Al I lines (they agree in vacuum, and would be 82 km/s off in
air), and it is as observed: its BERV is not applied,
and **Source** says so. **Spectrum** chooses which one is shown.

## Projects

> **Remote Analysis.** Projects and the analyses are in **Remote Analysis**, a tile of their own on
> the home screen, locked until you sign in. Spec Viewer is for looking: a file you look at there goes
> into a project with **Add to Project**, in its Source pane or its row's menu. Remote Analysis shows a
> project's sources as Spec Viewer shows its own; what follows describes its screen.

A project keeps spectra worked on together — images and photometry tables too — and how they are
shown: their units, the line lists and z, and the one selected. It saves itself as you change them. It
refers to each file where it is: nothing is moved or copied into it, and taking a file out of it never
deletes the file. Marks are not copied into it either: they stay with each file, so a file shows its
marks in any project, and outside one.

- **Where it is kept.** In your CANFAR storage first, in `Verbinal-Analysis/<folder>/project.json`: it
  opens on any Mac you sign in on, and offline from this one, from this Mac's copy. On this Mac when
  you choose so, and when you are signed out or your account has no CANFAR storage. Spec Viewer says
  that once, and then a laptop badge beside the project's title says it. A cloud badge means storage.
- **With no project**, the start screen offers **New Project…**, **Open Project**, and **Open…**, a
  file without a project.
- **New Project…**: its title and where it is kept. It starts empty. With files open, you are asked
  **Add what is open to “…”?** — **Add**, or **Start Empty**, which closes them; their files stay where
  they are.
  - **A title is one project's.** One like another project's, whatever its case, is refused, and the
    same title with today's date is offered. Its folder is the title as CANFAR storage takes a name
    ("NGC 6720 North" in `NGC_6720_North`), with the time added when that folder is taken.
- **A project open shows the viewer**, even empty: its list on the left, with **Add Source** under it.
- **Project**, the side pane's third tab: the title and notes, which you can change; where it is kept;
  how many sources and runs it has. A new title keeps the project's folder as it was made.
- **A file this Mac does not have** stays in the project, listed under **Not on This Mac**. **Locate…**
  finds it where it is now, and it is shown as it was kept; opened from Research or your storage, it is
  shown too. **Remove from Project**, in its menu, takes it out.
- **An assistant** adds a file to the project open only when its call says so, and takes one out only
  as Remove from Project does: the file stays. The bar says which — **An assistant added b.fits.**, with
  **Remove from Project**, or **An assistant removed b.fits from the project.**, with **Put It Back** —
  and a title or notes it changes are proposals of the notes kind: they apply at once or wait in
  Pending, as your setting for notes says (Settings ▸ AI Agent).
- **The project menu**, over the sources:
  - **New Project…**, as above.
  - **Open Project**: every project by its title, a cloud for storage and a laptop for this Mac. It
    opens each file from where it is: your storage, Research, or this Mac.
  - **Copy to CANFAR Storage…**: a project made on this Mac, once you are signed in. It opens from
    storage after, and the copy on this Mac stays until you remove it.
  - **Remove the Copy on This Mac…**: only for a project that is in your storage too. It stays there.
  - **Close Project**: the project and its spectra.
  - **Delete Project…** (also at the foot of the Project tab): its file and its runs, with their
    results, go from where it is kept — your CANFAR storage and the copy of it on this Mac, or this
    Mac. You are told first what goes and what stays: the files it refers to stay where they are,
    with their marks. Not offline: your storage is asked first.
- **Deleted on another Mac.** A project deleted on another Mac, or in Storage, is not saved back
  there from this one: the bar says so, and what this Mac shows stays open until you close it.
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

**Smooth** draws the spectrum smoothed, to see a weak line through the noise: **Hanning** (¼ ½ ¼, the
radio astronomer's three channels), a **Boxcar** of 3, 5 or 9 channels, or a **Gaussian** of FWHM 2, 3,
5 or 10 channels. Each order of an echelle spectrum is smoothed on its own; a gap stays a gap, and at an
edge the channels there are used. The ±1σ band and the cursor's σ and S/N are the smoothed spectrum's.
The menu says the smoothing chosen, and a figure's legend says it ("Hanning-smoothed"). It is for the
eye only: analyses, Export's data and the assistants' `get_spectrum` take the spectrum as read.

When the file names a line's rest (a radio spectrum's `RESTFRQ`, or a `RESTWAV`), the menu's
**Velocity** section shows the axis in km/s from it, as a radio astronomer reads a line:

- in the radio or the optical convention, the one the observatory used (`DOPPLER`) first;
- in the frame the file's axis is in, and in LSRK when that frame is barycentric or heliocentric and
  the file gives the direction. LSRK is the Sun's 20 km/s toward 18h +30° (B1900), as astropy defines it.
  The source's frame comes first when the file names it (`SSYSSRC`).

The axis is named with its convention and frame, such as "Velocity, radio, LSRK (km/s)". A figure's
legend gives the rest and the line (`MOLECULE`, `TRANSITI`). Wavelengths in air are not offered a
velocity: against a vacuum rest they would be 82 km/s off. A band chosen, or a centre typed, on a
velocity axis goes to a run in the spectrum's own unit, and a mark stays on its feature in any unit.

A spectrum whose file names no rest, an optical one most often, gets a velocity axis from a line you mark:
the gauge button on a line mark in **Marks** shows the axis in km/s from it. The rest is the mark's place
in the spectrum's own medium, so an air spectrum too; the menu then offers its conventions and frames,
named "from Hα".

While the axis shows a velocity, a fit's **Result** gives, under its values in the data's unit, what a
radio astronomer reports: the centre as a velocity, the FWHM and the σs as velocity widths, and the line
flux as an integrated intensity, such as K km/s.

A table written on a velocity axis says, in its meta (in a CSV, its comments), the rest, convention,
frame and offset it is from, so it opens again on the same axis.

## Lines and redshift

**Lines** over the plot lays known lines over the spectrum, from lists kept in Verbinal with their sources
(the SDSS line list and the NIST Atomic Spectra Database):

- **Nebulae and galaxies**: Hα, Hβ, [O III], [N II], [S II], [O II] and the other emission lines of H II
  regions, planetary nebulae and star-forming galaxies.
- **Stars and galaxies, absorption**: Ca II H and K, Mg b, Na D, the Ca II triplet and the Balmer lines.
- **Ultraviolet: quasars and hot stars**: Lyα, C IV, C III], Mg II and their neighbours, seen in the
  optical at a quasar's redshift.
- **Near-infrared hydrogen and helium**: the Paschen and Brackett lines, and helium at 1.083 µm.
- **Radio: molecules and masers**: CO and its isotopologues, HCO⁺, HCN, HNC, CS, SiO, N₂H⁺ and other
  dense-gas tracers, [C I] and [C II], H I 21 cm, OH, water and ammonia, and the methanol maser, by their rest
  frequencies (CDMS and Lovas 2004).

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
  the date observed, the resolving power, air or vacuum, and the marks; and, for an echelle spectrum, how
  many orders it shows, which alternate in colour; its smoothing, when it is smoothed; where the spectrum came from
  (CADC's observation, your storage or this Mac, and its program); and "Exported from Verbinal". An ECSV says
  where it came from in its header too. Choose its theme, font, text colour and scale; Spec Viewer keeps your choices. With a
  transparent background the preview shows a checkerboard where the page will show through: Journal
  light's dark ink is for a light page, Cockpit dark's light ink for a dark one. Save it as PNG at 2× or
  4×, or as a PDF.
- **Data** is a table of the points: ECSV, which astropy reads with its units and what is known of the
  spectrum, or CSV, with each column's unit in its name. Write it in the units shown or the file's own.
  Spec Viewer opens what it writes.

When you keep your results in CANFAR storage, exports go there too (Settings ▸ Storage).

## Analyses

> **Remote Analysis.** Projects and the analyses are in **Remote Analysis**, a tile of their own on
> the home screen, locked until you sign in. Spec Viewer is for looking: a file you look at there goes
> into a project with **Add to Project**, in its Source pane or its row's menu. Remote Analysis shows a
> project's sources as Spec Viewer shows its own; what follows describes its screen.

An analysis measures something from the spectra open, and says how far to trust it. Each runs on
CANFAR: Verbinal's analysis code, on the compute image you choose, in your compute session and on your
allocation. None of it runs on this Mac, and each run is kept, with everything it ran with, so it can be
read again, changed and run again. **Source · Analyses**, over the side pane, shows them.

### Getting ready

The chip at the top of **Analyses** says whether CANFAR analyses can run. **Get Ready…** chooses the
compute image (it is also in **Settings ▸ AI Compute**) and checks it: Verbinal puts its analysis code in
your storage, in `.verbinal/analysis/<version>/`; checks the image's Python and the packages each
analysis needs; and works out one known answer for each package and each analysis. A wrong answer blocks
only what it is about: a package's, the analyses that need that package; an analysis's, that analysis.
The chip says which, and **Get Ready…** what to do.

The chip also names the image analyses run on: the running session's, or else the one chosen. On a
session where Verbinal's runner does not answer, it says **no runner**. Analyses are then blocked until
you choose an image with the runner and stop the session (see [Remote Compute](10-remote-compute.md)).

### Setting one up

**Analyses** has three parts: **Analysis**, **Result** and **Runs**.

- **Analysis** lists the analyses. Choose one and the list folds to it, with its form: the spectra to
  run on (tick them when it takes more than one), the **Band** — **The whole spectrum** or the band
  selected on the plot — and its values, each with what it does and its default. Values on the axis, and
  ranges of it such as **Baseline**'s **Leave out**, are typed in the unit the plot shows, km/s too — a
  range as you would write it, `6555–6570, 6580–6590`, a hyphen or `to` too. Change the unit and what you
  typed follows it. A run is set up in the spectrum's own unit on a velocity axis (GHz for a radio
  spectrum), as it keeps no rest, and its record says the unit. Some values are filled for you, said under
  the field, until you type your own: a line's **Starting centres** from the band's strongest peaks;
  **Leave out** from the spectrum's band marks, those inside the band when the run is on it; and **Line
  moments**' **Channel rms** and **Baseline's channels** from the spectrum's **Baseline** run — "From
  Baseline, run …". The rms is filled only for a spectrum without errors, and the channels only on
  Baseline's own **Subtracted** spectrum, the one its baseline was taken off.
- **Before you run**, what Verbinal can see of the spectra and the form is said over **Run**: a spectrum
  with no error column, one that does not say air or vacuum, spectra in air and in vacuum, in different
  frames or some corrected and some not, a band left selected that the analysis would not use. Each says
  what it changes in the result, and has its buttons: one changes the form, one changes it and runs, one
  says what the file does not (below). An assistant is given the same list, with the same buttons.
- **A run that can find nothing waits**, and the reason is under **Run**. One case is a band that holds
  none of a spectrum's points; the reason gives where the spectrum's points are. The other is a
  **Template redshift** of a spectrum the templates cannot reach at any redshift tried, such as a radio
  line. The templates run from the ultraviolet to the near-infrared, stretched up to the **Largest
  redshift**. An assistant is told the same, before anything is sent.
- **A run needs a project.** Each run is kept in the project that is open, so **Run** waits until one
  is: choose **New Project…** or **Open Project** from the project menu. A run never makes a project by
  itself. An assistant is told the same, with the projects that already hold the spectrum.
- **Run** stays in sight at the bottom of the pane. While a run goes, it says each step and how long it
  has taken: putting Verbinal's analysis code in your storage, checking the compute image, sending the
  spectra, starting your compute session when it is not up, running, and reading the result. A run that
  fails says why and what to do; **Details** gives the rest.

### Reading a result

- **Result** says first what may be wrong with it — each warning with its buttons, such as "Widen to
  400 km/s and run again" — then each value with its σ and unit, written to the figures its σ allows,
  then what it ran on: the spectra, the band, every value and what you said of the spectra.
- While **Analyses** is showing, in any of its parts, the plot shows the result over the spectrum it ran on:
  the model fitted, the continuum, the stack, and the band. Its key is there while some of the result is
  in view. With **Source** chosen, the plot is the source's alone.
- **Change and Run Again** puts the run's spectra, band and values back in the form, to change and run.
- **Show Code** shows the code that ran, and a Python script that gives this run's numbers again from
  its own spectrum, values and seed. **Open in Remote Compute** puts that script in
  [Remote Compute](10-remote-compute.md)'s editor, to change and run yourself.
- **Copy Values** and **Export…** take the values, the series and the figure.
- A product that holds spectra — Stack epochs' stack, Normalize continuum's normalized spectrum — has
  **Open in Spec Viewer**: it opens as a source, the spectrum the run made shown first, then the
  others it holds (each epoch; the spectrum as read and its continuum), to measure as any source.
  While a project is open you are asked first, as for any file; the project refers to the product
  where the run kept it. Its **Source** pane says **Made by**: the analysis, the run and its sources.

### Runs

Each run is kept in the project, in `runs/<id>/`: its request, the spectra it ran on, its result and
`run.json`, its record. **Runs** lists them, a failed one too, each with what it found, such as a
line's centre. Choose one to read it in **Result**; **Delete Run…** deletes it and its products;
**Export All Runs…** writes every finished run of an analysis as one table, a row each. **Run** always runs:
an earlier run of the same spectra and values stays in **Runs**, beside the new one.

### What the file does not say

The **Source** pane says, for each spectrum, what an analysis takes from its file, and you can say what
the file does not, or says wrongly: **Wavelengths** (air or vacuum), **Axis unit** (when Verbinal took
it), **Frame** (as observed, heliocentric or barycentric) and, for photometry, **Magnitudes** (AB).
Each says where it comes from: from the file, taken (Verbinal's assumption), **You said**, or **You said;
the file says otherwise**. What you say is kept with the spectrum in the project and never changes the
file; a run says it used it, and a run with another fact is a new run.

A photometry table whose magnitudes do not say their system is not opened: its message has **These
Magnitudes Are AB**, which opens it with that said by you. Vega magnitudes are not taken, as each band's
zero point would have to be guessed.

### The analyses

<!-- analyses: generated from AnalysisCatalog; edit the descriptors, not this table -->
| Analysis | Where it runs | What it does | How | Tool |
|---|---|---|---|---|
| **Fit line profile** | On CANFAR | Fits one to three Gaussian or Voigt components and their continuum to a line in a band, each value with its σ. | astropy.modeling Gaussian1D or Voigt1D components on a constant or linear continuum, fitted by trust-region least squares on scaled data; each σ from refits of Monte Carlo draws of the per-channel errors, widened by √χ²ᵣ when χ²ᵣ is beyond three times its spread above 1, unless asked otherwise | `spec_fit_line_profile` |
| **Line moments** | On CANFAR | Measures an emission line's integrated intensity, centroid and dispersion over a window, on a zero baseline, without assuming its shape. | Over the band's channels, each as wide as half the distance between its neighbours, of a line on a zero baseline: moment 0 the sum of flux times width, moment 1 the flux-weighted centroid and moment 2 the flux-weighted dispersion, these two optionally over the channels above a clip in σ; each σ propagated to first order from the channels' errors or the rms given, the channels' noise taken as independent — not the baseline's uncertainty unless the baseline's channels are given, never the calibration's | `spec_line_moments` |
| **Normalize continuum** | On CANFAR | Fits the continuum under a spectrum, leaving its lines out, and divides the spectrum by it. | scipy least-squares cubic spline on fixed knots (LSQUnivariateSpline) or running median through the continuum points, found against a running median and then by iterative asymmetric σ-clipping; σ the larger of each point's error and the continuum points' scatter; the S/N from that scatter's robust measure, 1.4826 × the median absolute deviation, widened for the tails the clipping cut | `spec_normalize_continuum` |
| **Baseline** | On CANFAR | Fits a polynomial to a spectrum's line-free channels and takes it off, saying the rms of what is left. | numpy.polynomial.Polynomial.fit of the chosen order, by least squares, to the channels outside the line windows — or, without windows, to those that iterative clipping keeps: a channel whose residual, over its σ when the file has errors, is more than 3 × their robust rms (1.4826 × the median absolute deviation) from their median is left out with one channel each side — each weighted by 1/σ when the file has errors; the subtracted spectrum keeps each channel's σ, else the rms | `spec_baseline` |
| **Stack epochs** | On CANFAR | Puts several spectra of one source on one grid and combines them. | Spectra put in the first's units (astropy), air in vacuum when both are there, each not yet in a frame in the barycentric one (astropy) unless asked otherwise, resampled conserving flux onto the coarsest one's points over the stretch all share, optionally scaled to the first by the median ratio, then combined by the inverse-variance weighted mean or the median | `spec_stack_epochs` |
| **Radial velocity** | On CANFAR | Measures each spectrum's velocity against the first, to see whether a star's velocity changes. | Spectra on one logarithmic grid, telluric bands left out and the continuum taken off, cross-correlated with the first, each channel weighted by its σ; astropy's barycentric correction for those not already in a frame; each σ from Monte Carlo draws of the per-channel errors on each spectrum's own pixels, lightly smoothed, each draw prepared and measured as the data, or from the scatter between stretches of the spectrum when that is well beyond them | `spec_radial_velocity` |
| **Template redshift** | On CANFAR | Finds a spectrum's redshift from the quasar, galaxy or star in CADC's archive that it looks most like. | The spectrum and a small library of real spectra from CADC on one logarithmic grid, continua taken off and strong lines softened; each template's best amplitude fitted at every redshift, weighted by the spectrum's σ; σ from the fit's curvature, or from the scatter between stretches of the spectrum when that is well beyond it, with the library's own 250 km/s added | `spec_template_redshift` |
<!-- analyses: end -->

**Line moments** measures an emission line on a zero baseline: on a line over a continuum, or a normalized
spectrum, moment 0 would be the continuum's. Run **Baseline** first, then **Line moments** on its
**Subtracted** spectrum; the result says when the window's ends are not at zero, and a normalized spectrum
is said before the run. Its σ is from the channels' noise, taken as independent; with **Baseline's
channels**, σ of the integrated intensity holds the baseline's own error too — the result's **What σ
covers** says which. Neither holds the calibration's, often 10 % or more, nor the correlation between the
channels of a smoothed or regridded spectrum. **Baseline** without windows finds the line by clipping, and
says what clipping cannot do: a curved baseline (order 3 or more) that can follow a broad line, and clipping
that has not settled. A window that holds none of the spectrum's channels is said, and windows that all hold
none are refused.
