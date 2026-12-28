# QA 102 — The analysis recipes: five corrected, two new

**For:** an AI agent testing Remote Analysis on the person's Mac. **Date:** 2026-12-28.
**Reports:** `docs/plans/102-qa/reports/<date>-<time>.txt`, a new one each session.

This plan asks one thing: does an analysis give the right number, and say so when it cannot? Every case has the
number to expect. The recipes were run on these same files on a Mac, and most of the files were made with a known
answer inside.

| Part | Cases | Runs on CANFAR | Build |
|---|---|---|---|
| 1. The five corrected analyses | F1–F13 | 16 | `release/1.4.4`, commit `aad41657` or later |
| 2. What surrounds a run, assistants, French | L1–L9 | 4 | the same |
| 3. Equivalent width | E1–E13 | 13 | branch `recipes` |
| 4. Resample | R1–R8 | 9 | the same |

**Parts 1 and 2 are for 1.4.4**, and come first. Parts 3 and 4 are of two new analyses, for the release after it. Each
part is one session. Both builds say 1.4.4 (21): tell them apart by the version of the analysis code, **1.8.0** on
`release/1.4.4` and **1.9.0** on `recipes`.

**Where it stands (2026-12-28):** nothing has run yet.

## Before the first session (the person)

1. For parts 1 and 2, build `release/1.4.4` in Xcode as usual. The same build serves QA 100's last cases (V11, V13, V14
   and P6).
   For parts 3 and 4, open `~/Library/Caches/verbinal-recipes-worktree/Verbinal.xcodeproj` instead, and run it. **Never
   archive for the store from there.**
2. Quit every other Verbinal. Sign in to CADC. Settings ▸ AI Agent: **Allow external AI agents** on.
3. Leave these in Downloads, where they are already: `1525350i.fits` and `1573200i.fits` (Betelgeuse, February and
   September 2012), `1117542i.fits` (Vega), `1941103i.fits` (rox 39),
   `hst_12038_cos_3c273_g130m_lbgl_cspec.fits` (3C 273),
   `jcmth20260506_00030_01_reduced001_obs_000.fits` (CO in IRAS 16293-2422).

To start each session, open a **new chat** and paste:

> Read docs/plans/102-qa/recipes.md. Run the next part that has no verdicts and fits the build that is open. You may
> use my CANFAR allocation for the runs that part lists. Write each case to your own new report file as soon as it
> ends. Stop after about 40 minutes.

## How to work

- **Every session, first,** write down the build commit and the version of the analysis code. If they are not the ones
  the part needs, or another Verbinal is running too, stop and tell the person.
- **Which part:** analysis code 1.8.0 with seven analyses is right for parts 1 and 2; run those, and leave 3 and 4.
  Code 1.9.0 with nine analyses is for parts 3 and 4.
- **The test files** are in `docs/plans/102-qa/data`. Verbinal's tools can open files in Downloads, and not there. So
  if Downloads has no folder `qa102`, copy that folder there yourself, under that name. The person has nothing to copy.
- **Use the screen as a person would:** choose the analysis, fill its form, press **Run**, read **Result**. L6, L7,
  E12 and R8 do the same through your own tools.
- **Compare numbers.** *Right* means within the σ given beside the expected number, unless a case says otherwise. Copy
  the value, its σ and every warning into the report, and the run's id.
- **Write down what the form filled in by itself** before you press **Run**: line windows, a channel rms.
- **Order matters** where a case says "first": the first spectrum is the one the others are compared with.
- **Save as you go.** Append each verdict the moment the case ends. A new session starts at the first case without one,
  and never repeats a PASS.
- **Your things only.** Make one project, `qa102`, on this Mac, and use it throughout. For parts 3 and 4 make
  another, `qa102-new`. Delete nothing else.
- **If a run fails,** read **Details**, write it down, and go on with the next case. Do not send it again more than once.

## The files, and what is in them

| File | What it holds |
|---|---|
| `qa102-star-1`, `-2` | One star twice, S/N 100. The second is moved by exactly **+3.000 km/s**. |
| `qa102-radio-1`, `-2`, `-3` | One line of **1 K** at 230.540 GHz on a zero baseline; its integrated intensity is **0.00501 K GHz**. Noise 0.1 K in 1, 0.02 K in 2 and 3. In 3, the channels over the middle of the line are missing. |
| `qa102-narrow` | 2000 channels, and one line at **6630.0 Å**, only 3 channels (0.3 Å) wide. |
| `qa102-faint` | 1000 channels, and one faint, broad line at **6640.0 Å**: 30 channels (3 Å) wide, and only 1.5 times as high as the noise. The strongest single channel, at 6673.3 Å, is noise. |
| `qa102-galaxy` | A red galaxy at **z = 0.100**. |
| `qa102-absorption` | An absorption line at **6563 Å** with an equivalent width of **2.256 Å**, and one cosmic ray at 6600 Å, which is no line. |
| `qa102-weak` | A line of **0.1 K** at 230.540 GHz, lost in noise of 0.1 K a channel; its integrated intensity is **0.00075 K GHz**. |

## Part 1. The five corrected analyses

"Before" is what 1.4.3, in the store, gives. If you see it, the correction is not in the build, or does not work.

| # | Do | Right | Before |
|---|---|---|---|
| F1 | **Get Ready…**, and let it finish. | The analysis code is 1.8.0. Every package and every analysis passes, seven analyses in all. None is blocked. | — |
| F2 | **Radial velocity** of `star-1` (first) and `star-2`, as the form stands. | 2.98 ± 0.03 km/s. **Correlation peak 0.985.** | Peak 0.957 |
| F3 | **Stack epochs** of `radio-1` (first) and `radio-2`, whole spectrum. Then the same two with `radio-2` first. | Both times the line in the stack is as high as in each epoch, about 1.03 K, and a warning says that one could not be scaled to the first. | 2.7 K, then 0.82 K, with nothing said |
| F4 | **Stack epochs** of `radio-2` (first) and `radio-3`. Zoom in on the line. | A smooth peak of 1.02 K. No notch where `radio-3` has its gap. | 0.78 K, with a notch |
| F5 | **Open as a Source** the first stack of F3. **Line moments** on it, band 230.531–230.549 GHz. | Integrated intensity 0.00503 ± 0.00002 K GHz. In km/s: 6.5 K km/s. | 0.0131 K GHz |
| F6 | **Fit line profile** on `narrow`, the band nearly the whole spectrum, **Voigt**. Then **Gaussian**. | Centre 6629.99 ± 0.01 Å both times. FWHM 0.27 ± 0.04, then 0.29 ± 0.03 Å. | Voigt: 307 Å wide, 90 Å away |
| F7 | **Template redshift** on `galaxy`, all templates. Then **Stars** alone. | z 0.1001 ± 0.0009, "Red galaxy (SDSS composite)". With stars alone: it says that none matches, or gives a value **with** the warning that it correlates weakly. | — |
| F8 | **Radial velocity** of Betelgeuse, `1525350i` first, then `1573200i`, both **Normalized**, band 505–535 nm. | 3.45 ± 0.05 km/s, with the warning that the velocity differs across the spectrum. | The same: it must not change |
| F9 | **Stack epochs** of the same two in the same order, band 655.0–657.5 nm. | One Hα line, no steps or holes in it. Median S/N about 569. | About 588 |
| F10 | **Fit line profile** on Vega, **Normalized**, band 447.6–448.8 nm, as the form stands. | Centre 448.1021 ± 0.0001 nm, FWHM 0.0547 nm, and the warning that the model does not describe the line (χ²ᵣ 4.19). | The same |
| F11 | **Fit line profile** on `faint`, the band nearly the whole spectrum, **Gaussian**, one component. Read the form before you run it. | **Starting centres** is empty, and its help says that the fit finds the lines itself. Centre 6640.15 ± 0.25 Å, FWHM 3.0 ± 0.6 Å. | The form fills in 6673.3, and the fit stays there: 6673.43 Å, 0.50 Å wide, with nothing said |
| F12 | **Template redshift** on 3C 273, band 1225–1470 Å, largest redshift 1, telluric bands **not** left out. | z 0.157 ± 0.001; the quasar is at 0.158. Two warnings: only redshifts from 0 to 0.181 were tried, and this is a short stretch of the ultraviolet. | The same number, with nothing said |
| F13 | The same over the whole spectrum. | z 0.019, which is **wrong, and known**. What counts is that the same two warnings, now with 0.13, stand with the number. Say whether a person who does not know the quasar would still trust it. | 0.019, with nothing said |

## Part 2. What surrounds a run, assistants, French

On the same build as part 1, and on its runs.

| # | Do | Right |
|---|---|---|
| L1 | On F11's run: **Show Code**, then, with the person's yes, **Open in Remote Compute** and run it there. | A script that can be read. It prints the run's own numbers. |
| L2 | On F5's run: **Copy Values**, **Export…** as a table and as a figure. Then **Export All Runs…** of Fit line profile. | Every value with its σ and unit. The figure shows the line and its window. One line a run, and no failed ones. |
| L3 | On F11's run: **Change and Run Again**. Type 6673.3 in **Starting centres** and run it. | The form holds F11's values, and **Starting centres** is empty. A centre you type is used: the new run ends at 6673.32 ± 0.05 Å, 0.12 Å wide, with the warning that it may be unresolved. It stands beside the old one. |
| L4 | Read **Runs**. | Each run names its analysis and what it found: a line's centre, a redshift, a velocity. A refused one can be told from a crash. |
| L5 | Open a project with runs from an earlier version, only to read. | Its runs open with the numbers they had, and those that had starting centres still show them. |
| L6 | Through your own tools: set up F11 in the form, read what it would send, and run it. | No starting centre in what it would send. The same number as F11. |
| L7 | Through your own tools: F13. Then Fit line profile on `faint` with the band 5000–5010 Å. | F13 comes with both warnings. The second is refused, and says that the band holds none of the spectrum's points and where they are. Never a crash, a lost connection or "1 failed" in the activity bar. |
| L8 | ✋ Settings ▸ General ▸ Language ▸ **Français**, **Restart Now**. Open the forms of Fit line profile and Template redshift, and read F3's and F13's results. | French everywhere, warnings and help too. Nothing cut, at the window's least width as well. Then back to English. |
| L9 | Delete the project `qa102`, close its files, delete what was exported. | Only what you made is gone. The files in Downloads are still there. |

## Part 3. Equivalent width

On branch `recipes`. First **Get Ready…**: analysis code 1.9.0, nine analyses, none blocked.

New. It says how much of its continuum a line takes away: above 0 in absorption, below 0 in emission.

| # | Do | Right |
|---|---|---|
| E1 | Find it in the list of analyses, on a spectrum with no band selected. | It is there, with a sentence that says what it is for. The form asks for a band, and it is clear how to give one. |
| E2 | `absorption`, band the whole spectrum, **Line windows** empty. | 2.27 ± 0.02 Å, from about 6556 to 6570 Å, centre 6562.95 ± 0.03. The cosmic ray at 6600 is not taken for the line. The continuum is drawn over the spectrum. |
| E3 | The same with the line window 6553–6573. | 2.24 ± 0.02 Å. |
| E4 | The same with the window 6561–6565. | 1.85 Å, and a warning that the line goes on beside the window. |
| E5 | Band 6503–6540, where there is no line, no window. Then with the window 6515–6525. | First: no number. It says that no line stands out, and what to do. Then: 0.01 ± 0.02 Å, "no line is detected at 3σ", and no centre. |
| E6 | Band 6555–6571, no window. | No number: the line fills the band, widen it. |
| E7 | Band 6553–6623, window 6553–6573. | About 2.30 ± 0.04 Å, and a warning that the continuum is seen on one side only. |
| E8 | `radio-2`, a wide band, window 230.532–230.548 GHz. | No number: there is no continuum here, and it points to **Line moments**. |
| E9 | Hα of Betelgeuse, **Normalized**, band 655.0–657.5 nm, no window: `1525350i`, then `1573200i`. | 0.1387, then 0.1293 nm, each ± 0.0001. The line is found at 656.34 nm. |
| E10 | Hα of rox 39, **Normalized**, band 650–663 nm: with no window, then with 654.5–658. | First: no number, and it asks for a wider band or a window, as this star is full of lines. Then: **−0.297 ± 0.003 nm**, below 0 as it is emission. |
| E11 | Put a band mark over the line of `absorption`, then open the form. Remove the mark. | **Line windows** is filled from the mark, and says so. Without the mark it is empty again. |
| E12 | Through your own tools: find the analysis, check E3 before running it, run it, read the result. Then E6. | The tools explain themselves. The same number as E3. E6 is refused, naming the value that is wrong; no crash, no lost connection. |
| E13 | On E4's run: **Change and Run Again**, with the window 6553–6573; **Show Code**; **Export…** as a table and as a figure. ✋ Then the form and E4's and E5's results in **Français**, at the window's least width too, and back to English. | The form holds E4's values, and the new run gives E3's number. A script that can be read. Every value with its σ and unit; the figure shows the continuum. French everywhere, nothing cut. |

## Part 4. Resample

On branch `recipes`, as part 3.

New. It puts a spectrum on wider channels, to bring a weak line out of the noise, and keeps its flux.

| # | Do | Right |
|---|---|---|
| R1 | `weak`, whole spectrum, with **Channel width** empty. | **Run** waits or refuses, and says that it needs a width above 0 in km/s. |
| R2 | Width 2 km/s. Look at the plot before and after. | 78 channels, 19 old ones in each, its own channels 0.104 km/s, correlation 0.01, no warning. The line can now be seen, about 0.09 K high. |
| R3 | **Open as a Source**. Read its **Source** pane, show it in km/s, then **Line moments** on it and on `weak` itself, band 230.531–230.549 GHz. | It opens as "Resampled", says what made it, and keeps GHz, K and its rest frequency. Both runs agree: 0.00071 and 0.00070, each ± 0.00012 K GHz. |
| R4 | `weak` at 0.15 km/s. | A warning that neighbouring channels are alike, correlation 0.15. |
| R5 | `weak` at 0.05, then at 200 km/s. | Both refused, with a reason a person understands: narrower than was measured; too wide to leave a spectrum. |
| R6 | `radio-3` at 1 km/s. | 96 channels, and a warning that 8% of them are over gaps. The gap is still a gap: say how the plot draws it. |
| R7 | The CO spectrum at 0.5 km/s, whole. | 614 channels, 12.6 old ones in each. The line keeps its two peaks and the dip between them, only coarser. The higher peak goes from 20.3 to about 18.5 K, as it is narrow. |
| R8 | Through your own tools: R2, then R5. ✋ Then the form and R4's and R5's results in **Français**, and back to English. Last, delete the project `qa102-new` and what you exported. | The same number as R2. Both of R5 are refused, naming the width. French everywhere, nothing cut. Only what you made is gone. |

## The report

Begin with the date, the build commit, the version of the analysis code, the compute image and who you are. Then a
line a case:

> `F3  PASS | FAIL | PARTIAL | SKIPPED  value ± σ, the warnings, the run's id`

For each problem, numbered `102-1`, `102-2`…: the case, what you expected, what came, the steps, and how bad it is:

- **Wrong number:** outside its σ, or with a "Before" number, and nothing on the screen says so. This is what the plan
  is for. Run it once more before you write it down.
- **Wrong words:** the number is right, but a person would misread it, or a refusal does not say what to do.
- **Polish:** spacing, wording, a translation.

End with **Ideas**, up to five; then the runs you made; then `Stopped at <case>` or `Part done`.

## Known: do not report

- **Template redshift cannot find 3C 273 from its whole far-ultraviolet spectrum** (F13). At its true redshift the
  library covers just under half of it, so that one is never tried, and our own Galaxy's hydrogen, at 1216 Å, is
  matched instead. The result says so since 1.4.4. A better ultraviolet library is for a later release.
- Equivalent width's σ holds the noise, not the choice of the continuum. Betelgeuse's Hα goes from 0.136 to 0.142 nm
  as the order goes from 0 to 3.
- Radial velocity no longer leaves out cosmic rays three or more channels wide.
- The numbers may differ in their last digit between CANFAR and here: another scipy, another processor.
