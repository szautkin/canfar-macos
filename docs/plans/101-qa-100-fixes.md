# Plan 101 — Fixes from QA 100, part 1

**Date:** 2026-12-27. **Branch:** `release/1.4.4`, build 21, not archived yet.
**From:** `100-qa/reports/` of 2026-12-24, 12-26 and 12-27: 12 cases pass, T8 partial, T13 fails.
**Status:** fixes 1, 3 and 4 are built; 2 needed none. What was found on the way is at the end.

Fixes only: nothing new on the screen, no new setting, no new tool.

## What is wrong, and what will be done

### 1. Two Storage files of one name cannot be told apart (T13, 100-2)

**Today:** a file opened from Storage is a copy in a temporary folder, `verbinal-download-0BE5E726-…`. The
tab takes its folder and its tooltip from that copy (`TabNames`, `ViewerTabBar`). Where the file is in Storage
is known before the tab opens (`FileOrigins`), but the tabs do not ask.

**Then:** a tab says where the *person's* file is.

| The file | The tab, when two share a name | The tooltip |
|---|---|---|
| In a Storage folder | `image.fits — night1` | `Storage/night1/image.fits` |
| At the top of Storage | `image.fits — Storage` | `Storage/image.fits` |
| On the Mac | `image.fits — night1`, as now | its path, as now |

- `FileOrigins` gives a file's place; `TabNames` and the tooltip both use it. One answer, one place in the code.
- The FITS and Cube Viewers share the tab bar, so both are fixed at once. **Storage** is **Stockage** in French.
- A temporary folder's name is never shown in a tab or its tooltip.

### 2. No path when the pointer rests on a tab (T8, 100-1)

**Today:** the path is set as every tooltip in the app is, and an assistant can read it, but the agent never
saw it. The cause is not known. It may be the tab, or the way the agent moved the pointer.

**First, a check by the person, ten seconds:** rest the pointer on a tab, then on the **+** beside the tabs.

| Seen | Then |
|---|---|
| Both show a tooltip | Not a bug. T8 is run again, nothing is changed. |
| **+** shows one, the tab does not | The tab's fault: the tooltip moves from the whole tab to its name and its ×, and is checked by eye in the new build. |
| Neither | It is not about tabs. I look for the cause and come back before changing anything. |

### 3. "Bookmarks" is cut to "Book…" (100-3)

**Today:** four buttons in one line, in a side panel of 220 to 320 points. They do not fit, so the longest is cut.
**Then:** they keep their full size, and the last goes on to a second line when there is no room, as in Research
(`FlowLayout`). In a panel wide enough, nothing changes.

### 4. The cut values lose their last digits, or show 0 (100-4)

**Today:** the Min and Max fields hold about 11 characters; `6,046.472168` has 12. While measuring this I found a
worse case: the fields write six decimals at most, so a very small value is written **0**. For an image in
physical flux units, around 1e-18, both would read 0. This is from the number format; it was not seen in a report.

**Then:**
- Seven significant digits, which is all an image's pixel value has: `6,046.472`.
- Very small and very large values in scientific form: `1.5E-18`.
- The field is wide enough for the longest of these, in English and in French; the slider gives the room.
- Going through a field without typing never changes the cut: the exact value is kept, not the rounded one.

## Left for the next release

- Opening the same Storage file twice makes two tabs, as each opening downloads a new copy.
- **Show in Finder** on such a tab shows the temporary copy.
- Spec Viewer's list shows only a file's name when the pointer rests on it, not its folder.
- The agent's idea: open a file in Storage with a double-click.

## Steps

1. **Tests first.** Each fails on today's code:
   - names and tooltips: two Storage folders, the top of Storage, one in Storage and one on the Mac, French;
   - the toolbar in a real window, at the panel's least width and at 720 points, in both languages: no button is
     narrower than its words;
   - the cut fields: values from 1e-18 to 1e7 and negative ones; each is readable, fits its field, and is
     unchanged after going through the field.
2. **The four fixes**, 2 only as the table there says.
3. **Words:** the manual's chapter 4 (English and French) says "their folder, on the Mac or in Storage"; two lines in
   the change log. The store texts stay as they are.
4. **Checks:** the whole Mac suite, unsigned, the on-screen tests alone; the manual's check; a universal Release
   build. The iPhone and iPad code is not touched, except that it must still build.
5. **QA 100:** the build it asks for becomes the new commit; the case V11 is added: the cut values of an image
   with very small pixel values.
6. **Two commits:** the fixes; then the QA plan with its three text reports. The picture stays out: the
   repository is public, and it shows the person's name.
7. **Push** to `release/1.4.4`; CI takes about 40 minutes. No pull request and no tag.

Before step 1, `Localizable.xcstrings` is put back: Xcode has rewritten it, and no translation in it differs.

## Then

1. The person makes a new build from the new commit.
2. The agent runs T8 and T13 again, then parts 2 and 3.
3. With no problem that stops the release, the person archives and submits.

**Until step 4 is done, no QA session runs:** the tests open windows and a second Verbinal on this Mac.

## Found while building (2026-12-27)

- **Fix 2: nothing to fix in the tab.** Asked which tooltip belongs to a point, macOS answers the file's path over a
  tab's name and over its ×, as it answers "New tab (⌘T)" over the **+**: they are set up the same way. So what the
  agent saw is about how the pointer was moved, or about every tooltip on that Mac. T8 is run again, a tab beside the
  **+**, with a hand on the pointer. The person's check was not needed to decide this.
- **Fix 3: the four buttons never fitted.** They need 340 points and the panel is 320 at its widest, so "Bookmarks"
  was cut at every width, in the narrow window only more. **Marks** is on a second line now, at every width.
- **Fix 4: the longest value is now 13 characters**, so the fields are 96 points wide, not 80.
- In French, a decimal typed with a point, `1.5`, is read as 1: it is how macOS's own number reader reads it, which
  these fields used before and use still. Left as it is.

## Risk

Small. Fix 1 changes what a tab says, not what it opens. Fix 3 is a layout already used in Research. Fix 4 is the one
to watch, as it is where a person types: hence the test that going through the field changes nothing.
