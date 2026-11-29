# Plan 89 — macOS 14 and 15: what the on-screen tests found there

**Date:** 2026-11-29. **From:** Release 1.4.3's CI (PR #12, run 46289894684), the first run of 1.4.3's
on-screen tests on macOS 15 (the runner's, with Xcode 16.4), after the Mac App Store had published the
build. **Decided** (the person): tag the store's code, record these failures on macOS 14–15 as known,
and fix them in the next release with code changes, checked on macOS 15. 1.4.4 stays legal only (plan 88).

## What failed, and only there

Fourteen failures in six tests, all passing on macOS 27 with Xcode 27.2. Each test now begins with
`expectOlderMacOSControls(_:)` (`VerbinalTests/Helpers/LaidOut.swift`): on macOS 14–15 a failure is
reported as an expected one, with its reason; on macOS 26 and later the test is as strict as it was.

| Test | Failures on macOS 15 | Likely |
|---|---|---|
| `HalfScreenLayoutTests.testEveryScreenFitsHalfALaptop` | FITS, Cube, Spec, Remote Analysis, Remote Compute: neighbouring buttons and sliders over one another by 2–6 pt | the test: an `NSControl`'s frame is wider than what it draws by its alignment insets, which macOS 15 bezels have |
| | Search: the **Science and Calibration** pop-up 130 pt of the 176 it asks | the app: cut |
| | Research: a scroll view from 259 to 733 pt in a window of 720 | the app: 13 pt past the window's edge |
| `HalfScreenLayoutTests.testEveryScreenAsListedFitsHalfALaptop` | Research's **Research data** and Remote Analysis's **Project** menus, 31 pt wide, read as words cut | the test: both draw an icon; their names are accessibility labels |
| | Research: "/ F814W" in 28 pt, the word taking 33 | the app: cut |
| `HalfScreenLayoutTests.testTheThreePaneScreensFitHalfALaptop` | Spec Viewer and Remote Analysis: the plot bar's buttons over one another by 4 pt | the test, as above |
| `SpecTargetSizeTests.testNoControlOfSpecViewerIsUnderTwentyPoints`, `…OfRemoteAnalysis…` | small buttons, pop-ups and toggles 16–18 pt tall; the iterations stepper 13 × 20 | the app: macOS 15's small controls are under the 20 pt the test holds to (the HIG's least) |
| `WindowCaptureTests.testASheetIsTakenAsItIsNotAsACopyOfItsWindow` | the sheet's picture is the window's colour, not the sheet's | to find out: `capture_view` of a sheet on macOS 15 may take the wrong window |

**On macOS 27 too, 2026-11-29.** Run here the same day, `testEveryScreenFitsHalfALaptop` fails three times
in three: Research's scroll view from 260.5 to 722.5 pt of 720. Nothing in the app changed since it passed
in the full run of 2026-11-28 (2,900 tests): only Markdown and the six tests' first line. Something
outside the code (the date, the time, this Mac's state) changes the width Research's detail asks for.
Scroll bars here are overlay ones. It is left failing here, not marked: on macOS 26 and later the test
stays strict. **The same evening (about 16:25), it passed** in a run of the 32 Spec Viewer and Remote Analysis
classes on `ios_1_4_3`, whose Research code is unchanged from `main`. Whatever moves the width is outside the
code: the time of day, the date written in Research's detail, or the Mac's state.

## To do

1. **See it on macOS 15.** Nothing here runs macOS 15. Have CI keep the test run's pictures (the
   xcresult, or a capture of each screen at 720 pt) as an artifact, or look on a Mac with macOS 14 or 15.
2. **The tests' measure.** Compare controls by their alignment rects (`alignmentRect(forFrame:)`), not
   their frames, and leave out menus that draw only an icon from the words check. Each change shown
   wrong first, on macOS 15 (fix code, not tests).
3. **The layout at 720 pt on macOS 14–15:** Research's scroll view, Search's pop-up, the filter's name,
   and the small controls' height. Research's scroll view on macOS 27 too: find what in its detail asks
   for more than its room, and why it changed with no change to the code.
4. **The sheet's picture** on macOS 15: find why, and fix `capture_view` if it is the app.
5. Remove `expectOlderMacOSControls` from the six tests, and the helper with them. CI green on macOS 15
   with them strict.
