# Plan 57: Research keeps every file of an observation, and opens each

**Status: A and B built 2026-11-05 on branch `1_4_3`; C decided by the person: "main file should not be
spectra" — Download keeps CADC's `#this` as the main file, and Open opens it; Open In reaches every file
(the `_x1d` in Spec Viewer).** Planned the same day, after the person's review of Research.

The person asked:
- "why we have two files and spectra but open in fits only";
- "research shows that they are not downloaded … is it for already downloaded and new ones will have
  that info?"

## What the records show

Read through Verbinal (`list_downloaded_observations`, HST, 2026-11-05):

| Record | Main file (`localPath`) | Its other files (`files`) | Research says |
|---|---|---|---|
| TOI-1235 · ofhjnq010 (STIS G140L) | `ofhjnq010_flt.fits`, 10.5 MB | `ofhjnq010_x1d.fits`, on the Mac and in storage | downloaded; Open → FITS Viewer (the `_flt`) |
| TDE2025AARM · ofpe01020 | — | `ofpe01020_x1d.fits`, on the Mac and in storage | **not downloaded**, places `none` |
| WDFS0458-56 · ofsb27010 | — | `ofsb27010_x1d.fits`, both | **not downloaded** |
| TOI-133 · ofhjay010 | — | `ofhjay010_x1d.fits`, both | **not downloaded** |
| HD-189733 · ib1cb5zlq | — | `ib1cb5zlq_flt.fits`, both | **not downloaded** |
| M31-B01-F06-WFC · jbf319ebq | — | `jbf319ebq_flc.fits`, 168 MB, on the Mac | **not downloaded** |
| M-57 ×2, K58, M31-BH5 and others | — | — | not downloaded: kept to read about, rightly |

## Why

1. **A record has a main file and other files, and everything reads only the main one.**
   - The main file is what Download fetches: DataLink `#this` for the plane, else its CAOM-2 science
     artifact.
   - The other files are fetched one by one by name. Assistants do this with `download_observation`
     `file` (the tool's description itself names "the STIS `_x1d.fits` spectrum rather than the `_flt`
     image"); the person would from a file list.
   - These all read the main file only:
     - `isDownloaded` (`!localPath.isEmpty`);
     - the list's badge (`mainKeptFile`, else "Not downloaded");
     - `fileExists`, the size and **File Info**;
     - the record's **Open** and **Open In**, Reveal in Finder, and the row's **Open File**;
     - `list_downloaded_observations`'s `downloaded` and `places`.
   - So a record whose only file is its `_x1d` says *not downloaded*, though the spectrum is on the Mac
     and in storage.
   - **It is not old data.** It is how a file fetched by name is kept today, so new ones will look the same
     until this is fixed.
2. **For an HST spectroscopic plane, CADC's `#this` is the 2D `_flt`, not the spectrum.**
   - TOI-1235's main file is the `_flt` (an exposure, 2D), and its `_x1d` (the extracted spectrum) is an
     other file.
   - Research's **Open** and **Open In** act on the main file only. The Files list names each file but
     offers nothing to do with one: plan 46 made its badges state only, and the record's buttons act.
   - So the spectrum cannot be opened from Research. **Open** opens the `_flt` in the FITS Viewer, correctly
     for that file.

## The design

### A. A record's status is all its files

- `DownloadedObservation` gains what its whole is:
  - `places` across all files: on the Mac if any is, in storage if any is;
  - `hasFiles`;
  - the file count and total size.
- `isDownloaded` keeps meaning *its main file is here* and is renamed `hasMainFile`, so no reader confuses
  the two.
- The list's badge, its size, and "Not downloaded" read the whole: "2 files", with the places of the whole.
- **File Info** lists each file kept (name, path, size, whether it is there), not the main one alone.
- `list_downloaded_observations`:
  - `downloaded` is true when the record keeps any file on this Mac;
  - `places` is the whole's;
  - a new `mainFile` says whether the main one is kept;
  - `files` is unchanged.
  - The tool's description says it.

### B. Every file can be opened, and Open opens what the observation is about

- **The file Open uses** (as the person decided): its main file, CADC's pick, when it is on this Mac;
  else its first other file there. The button names the viewer; its help names the file.
- **Open In lists each file the record has on this Mac,** with the viewers each can be read in: an `_x1d` in
  Spec Viewer or as a table in the FITS Viewer; an `_flt` in the FITS Viewer.
- **The row's right-click Open File** uses the same choice.
- **The Files list stays state only** (plan 46). Opening a file is the record's buttons' job, now for any of
  its files.
- **Reveal in Finder** reveals every file kept.

### C. Which file a Download keeps first (the person's decision, D1)

- **D1. A spectroscopic plane whose `#this` is an image (`_flt`, `_crj`, `_raw`) but which has an `_x1d` or
  `_sx1`.**
  - **Recommended:** Download keeps the spectrum as the main file, and the image stays one click away in
    the plane's files. A spectroscopist downloads the plane for its spectrum.
  - *Alternative:* keep `#this` as the main file, as now. With A and B the spectrum is still found and
    opened; it is just not the main file.

## Steps

1. Tests that fail today: a record with only an `_x1d` among its files is kept, on the Mac and in storage;
   the list's badge, `downloaded`, `places` and Open all see it.
2. A: the record's whole (`places`, `hasFiles`, count, size), `hasMainFile`; the badge, the size, File
   Info and the tool's answer read it.
3. B: `ResearchModel.openableFiles` and `bestFile` (by content, header-only); **Open** and **Open In** over
   every file; the right-click; Reveal in Finder. UI targets; manual (en/fr); parity row.
4. C, by D1.
5. Live check after the person rebuilds: TOI-1235 → Open → its `_x1d` in Spec Viewer; Open In → its
   `_flt` in the FITS Viewer; TDE2025AARM, WDFS0458-56 and TOI-133 show their file and open.

## Principles held

- **One truth for a record's files.** The whole is derived from the files, never stored beside them.
- **The person's earlier word (plan 46):** badges show state, and the record's buttons act.
- **Plan 56's router** decides the viewer; Research only chooses the file.
