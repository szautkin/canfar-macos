# Verbinal for macOS

A native macOS companion for the [CANFAR Science Platform](https://www.canfar.net/), built with SwiftUI and XcodeGen
— and, since 1.4.1, on iPhone and iPad too.

Project home: **[verbinal.com](https://verbinal.com)**

[![CI](https://github.com/szautkin/canfar-macos/actions/workflows/ci.yml/badge.svg)](https://github.com/szautkin/canfar-macos/actions/workflows/ci.yml)
[![Release](https://github.com/szautkin/canfar-macos/actions/workflows/release.yml/badge.svg)](https://github.com/szautkin/canfar-macos/actions/workflows/release.yml)
[![License: MPL-2.0](https://img.shields.io/badge/license-MPL--2.0-blue)](LICENSE)
[![Mac App Store](https://img.shields.io/badge/Mac%20App%20Store-Verbinal-0D96F6?logo=apple&logoColor=white)](https://apps.apple.com/ca/app/verbinal/id6761290036)
[![App Store](https://img.shields.io/badge/App%20Store-iPhone%20%26%20iPad-0D96F6?logo=apple&logoColor=white)](https://apps.apple.com/ca/app/verbinal/id6761290036)
[![Website](https://img.shields.io/badge/web-verbinal.com-2ea44f)](https://verbinal.com)

Available on the **[Mac App Store](https://apps.apple.com/ca/app/verbinal/id6761290036)**,
and as an unsigned Mac build from [GitHub Releases](https://github.com/szautkin/canfar-macos/releases).
For iPhone and iPad, it is on the **[App Store](https://apps.apple.com/ca/app/verbinal/id6761290036)**.

**User manual:** [read it online](https://docs.verbinal.com/), or here in the repository:
[English](docs/manual/en/00-contents.md) · [Français](docs/manual/fr/00-contents.md). It covers every
screen, setting and shortcut of Verbinal 1.4.

## Features

- **On iPhone and iPad** (new in 1.4.1) — check, review and verify away from the Mac. The
  FITS and Cube viewers, Spec for 1D spectra (new in 1.4.3) and the files on the device need
  no account: open a file from Files, Mail, AirDrop or your storage, header first, check its
  CHECKSUM, WCS and spectral axis, read a spectrum at any redshift, and share it. With a
  CANFAR account, the Portal and Compute: your sessions, batch jobs and runs. It is not a
  port of the Mac app; everything below is the Mac's.
- **Sessions** — launch and manage Notebook, Desktop, CARTA, Contributed, and
  Firefly sessions on the CANFAR Skaha platform, no browser required. Auto-refreshing
  status, live platform load, CPU and RAM (and GPU, when there is one) on every session
  card, a GPU for a session or a batch job when CANFAR offers them, one-click re-launch
  from history, in-place event and container logs, and headless batch jobs that keep up
  with thousands of jobs — with a history kept after the platform drops them.
- **Remote Compute** (new in 1.4) — run Python or Bash on a session on your own CANFAR
  account, from the app or through your AI assistant. Every run and its output are kept,
  and a run survives signing out and quitting the app.
- **CADC archive search** — build queries against the CADC TAP service (with a radius for
  cone searches, and VizieR beside CADC, from CDS or its mirrors in the order you set), review results in a sortable, filterable table,
  switch units (RA/Dec HMS·DMS, 14-unit spectral conversion), and open rich CAOM2
  observation detail — with an ADQL editor that checks your query as you type. Every row
  of a query of products has its publisher ID, so previews, details and downloads work for
  your own ADQL too.
- **Research assistant** — a workspace that tracks your observations, with or without
  their files: download whole observations, choose individual files, or cut out just the
  region you need. Every file of an observation is kept, and opens in the viewer it is for. Keep each file on this Mac, in your CANFAR storage, or both, and move
  it with **Move To…**. Full-text search over notes and tags, and bundle export.
- **VOSpace storage** — a native file browser to browse, upload, organise, share and
  manage your VOSpace files, with quota and usage at a glance and a warning when a
  sensitive file is public.
- **Your work on every device** (new in 1.4.1) — choose, part by part, what Verbinal keeps
  in your CANFAR storage: Research, marks on images, workflows, saved queries, guides for
  assistants and more, the same on every Mac you sign in on. Changes are kept by
  revision, never by a clock, and a conflict waits for you to choose.
- **FITS viewer** — hardware-accelerated, Metal-based rendering with pan/zoom, scaling
  modes, WCS-aware pixel readout, and full zenithal projections (TAN/SIN/STG/ZEA). Compressed
  files open too (fpack, and gzip since 1.4.3).
  Marks on your images kept with the file and exported to DS9, plotted spectra (such as
  HST x1d), and figures of the whole image or a region.
- **Cube Viewer** — explore FITS spectral cubes in 3D: a GPU ray-marched volume mode and
  a quantitative slice mode with WCS sky coordinates, spectral readout, and click-to-probe
  spectra — plus publication-quality figure export to PNG/PDF. A pixel's spectrum, or a
  region's, goes to Spec Viewer.
- **Spec Viewer** (new in 1.4.3) — 1D spectra from HST and JWST, SDSS, CFHT ESPaDOnS and
  SPIRou, JCMT and your own CSV or ECSV tables, no account needed: every point at every zoom,
  any spectral or flux unit, a velocity axis for radio spectra, line lists at any redshift,
  marks, and figures as the plot shows them. It says what it read from each file, and asks
  for what the file leaves out.
- **Remote Analysis** (new in 1.4.3) — measure spectra on CANFAR, in your own session: Fit
  line profile, Line moments, Normalize continuum, Baseline, Stack epochs, Radial velocity
  and Template redshift, each value with its σ and what may be wrong with it said first.
  Every run is kept in a project in your CANFAR storage, with the Python that reproduces it.
- **Workflows** — step-by-step research protocols (imaging, photometry, spectroscopy,
  cube kinematics, proposal preparation) as checklists you can copy, edit and track.
- **Image content discovery** — find which CANFAR container image carries the Python,
  R, system, and OS-level packages your workflow needs, before you launch.
- **AI assistant integration (MCP)** — a built-in Model Context Protocol server lets
  Claude Desktop, Claude Code and any other MCP client work in the app with you, through
  nearly 280 tools — on your terms:
  - you allow each assistant session, and can give it instructions it must follow;
  - you choose, kind by kind, what an assistant may do without asking — deletes wait for
    you by default, and every change says why;
  - your assistant can see the window, point things out with numbered hints, and show
    its work on the activity bar, without ever pressing a button for you;
  - your assistant can hear what happens as it happens, such as a session starting or a run ending, instead of
    asking again and again: you see what it listens to, and can stop it (new in 1.4.4);
  - a session log explains every call, every change and every request to CADC and CANFAR.

  A guided setup wizard connects Claude in a few clicks; Settings ▸ MCP Clients gives Codex,
  Cursor, Gemini CLI, Windsurf and VS Code their settings, and a prompt for any assistant to
  connect itself. **Connected Assistants** shows each one connected now, with Close, and an
  assistant's bridge ends with its app. An AI Guide tunes what each tool tells the assistant. [The manual's chapter 12](docs/manual/en/12-ai-assistant.md) explains it
  for you, [AGENTS.md](AGENTS.md) shows how to connect any client, and
  [docs/MCP-Setup.md](docs/MCP-Setup.md) covers how it works inside.
- **Privacy first** — no analytics or telemetry; credentials live in the macOS Keychain;
  traffic goes directly to CANFAR/CADC over HTTPS, to each service where CADC's
  registry says it is (followed live, so a service that moves keeps working) — and to
  VizieR, Sesame and other archives only when you use them.
- **Localized and accessible** — full English and French interfaces, with VoiceOver
  support.

## Screenshots

The 3D **Cube Viewer** (new in 1.3) — explore FITS spectral cubes as an interactive, GPU ray-marched volume:

![Verbinal — Cube Viewer 3D volume](assets/screenshot-cube-volume.png)

| Home (1.4) | CADC archive search |
|------|---------------------|
| ![Verbinal — home](assets/screenshot-home.png) | ![Verbinal — CADC archive search](assets/screenshot-search.png) |

| Portal (1.4.1) — CPU, RAM and GPU load | Research (1.4.1) — each file on this Mac and in your storage |
|----------------------------------------|---------------------------------------------------------------|
| ![Verbinal — Portal](assets/screenshot-portal.png) | ![Verbinal — Research](assets/screenshot-research.png) |

| FITS viewer | AI assistant (MCP) driving Verbinal |
|-------------|-------------------------------------|
| ![Verbinal — FITS viewer](assets/screenshot-fits.png) | ![Verbinal — AI assistant via MCP](assets/screenshot-ai.png) |

## Installation

### Download

Download the latest `.dmg` from [GitHub Releases](https://github.com/szautkin/canfar-macos/releases).

1. Open `Verbinal-macOS.dmg`
2. Drag **Verbinal** to **Applications**
3. Open **Verbinal**. The first time, macOS stops it, because this build is unsigned: go to **System Settings ▸
   Privacy & Security**, and choose **Open Anyway** beside Verbinal's name

A `.zip` archive is also available if you prefer.

Verify your download with the `checksums-sha256.txt` file:

```bash
shasum -a 256 -c checksums-sha256.txt
```

### iPhone and iPad

Install Verbinal from the [App Store](https://apps.apple.com/ca/app/verbinal/id6761290036).

### Build from source

See [Building](#building) below.

## Requirements

### Runtime
- macOS 14.4 or newer, or iOS and iPadOS 17 or newer
- A CANFAR account (on iPhone and iPad, only for the Portal, Compute and your storage)

### Build
- Xcode 16 or newer
- XcodeGen 2.45 or newer

## Building

```bash
# Generate the Xcode project
xcodegen generate

# Debug build
xcodebuild build \
  -project Verbinal.xcodeproj \
  -scheme Verbinal \
  -destination 'platform=macOS' \
  -derivedDataPath .derivedData \
  CODE_SIGNING_ALLOWED=NO

# Run tests
xcodebuild test \
  -project Verbinal.xcodeproj \
  -scheme Verbinal \
  -destination 'platform=macOS' \
  -derivedDataPath .derivedData \
  CODE_SIGNING_ALLOWED=NO
```

For local development, you can also open the generated `Verbinal.xcodeproj` in Xcode and run the `Verbinal` scheme directly.

## Running Tests

```bash
xcodebuild test \
  -project Verbinal.xcodeproj \
  -scheme Verbinal \
  -destination 'platform=macOS' \
  -derivedDataPath .derivedData \
  CODE_SIGNING_ALLOWED=NO
```

## Code Quality

- All source files include MPL-2.0 license headers
- CI runs build and test on every push and pull request
- Unit tests cover URL construction, model mapping, networking, XML parsing, and image parsing
- Strict separation of concerns: views, view models, services, and models
- A single external dependency, pinned to an exact version: [GRDB](https://github.com/groue/GRDB.swift) 7.11.0 (in-app SQLite store); everything else is Apple frameworks

## Project Structure

```text
project.yml           # XcodeGen source of truth
Verbinal/             # Application code, models, services, views
VerbinalTests/        # Unit tests for parsing and other pure logic
```

## Architecture

- SwiftUI for the UI layer
- Observation-based app state and view models
- Async/await networking with `URLSession`
- Clear separation between models, services, view models, and views

## API Endpoints

Every request goes over HTTPS. CADC and CANFAR services are called where CADC's registry says they
are; these are the usual addresses. No telemetry or analytics.

| Service | Base URL | Purpose |
|---------|----------|---------|
| Registry | `cadc-west-01.canfar.net/reg` | Where each service is |
| Auth and user info | `cadc-west-01.canfar.net/ac` | Login, token validation, user profile |
| Sessions | `ws-uv.canfar.net/skaha` | Session CRUD, images, context, stats |
| Storage | `ws-uv.canfar.net/arc` | VOSpace files and quota |
| Catalogues | CDS, CfA, IDIA (Settings ▸ Endpoints ▸ Catalogues) | VizieR and Sesame, when you use them |
| Other archives | for example sdss.org, MAST | A file a CADC collection keeps there, when you download it |

## License

[Mozilla Public License 2.0](LICENSE)

Copyright (C) 2025-2026 Serhii Zautkin

## Privacy

See [PRIVACY.md](PRIVACY.md). In short: no data collection and no telemetry. Data stays on your Mac, or goes over
HTTPS to CADC and CANFAR — and to VizieR, Sesame and other archives only when you use them.

## Related projects

These open-source companions help you get the most out of Verbinal:

- **[verbinal-execution](https://github.com/szautkin/verbinal-execution)** — a
  CANFAR/Skaha contributed-session image that powers Verbinal's AI **remote compute**
  (`run_code`). It is a file-drop watcher that runs agent-supplied Python/bash snippets
  and writes JSON results back — no shell, no inbound network. Run it in a contributed
  session to let your AI assistant execute code on the platform on your behalf.
- **[inspector-image](https://github.com/szautkin/inspector-image)** — a minimal
  Alpine container image with [Anchore syft](https://github.com/anchore/syft) preinstalled,
  used as the Skaha/CANFAR inspector that powers Verbinal's **image content discovery**
  (probing container images for their Python, R, system, and OS-level packages).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).
