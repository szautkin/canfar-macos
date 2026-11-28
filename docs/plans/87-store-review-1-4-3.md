# Plan 87 — 1.4.3 before the Mac App Store: the pre-publish review

**Date:** 2026-11-27. **Branch:** `1_4_3` at `3897b484`, 187 commits after `v1.4.2`. **From:** "while I am
qaing it, run a full pre-publish in the store review" (the person, 2026-11-27, QA 84 running).

## Status, 2026-11-27

- **Reviewed:** the App Review Guidelines (as of 16 October 2026) and Apple's upcoming requirements, item
  by item, against the code, `project.yml`, the entitlements, `Info.plist`, the privacy manifest, the
  privacy page, and a universal Release build. No test was run: QA 84 has the app open.
- **Fixed with this plan:** the privacy manifest's missing reason, one French line, and the privacy page
  (the manual's chapter 15 in English and French, and `PRIVACY.md`).
- **Left:** the version number, QA 84's end, the release words, the archive.
- **Legal apart (plan 88, 2026-11-28):** 1.4.3 keeps the Terms of Use as they are (text and version 1); the
  clarified Terms and licence notices are 1.4.4's, on their own. The privacy page stays with 1.4.3: it says
  what 1.4.3 does, and the site shows it when `main` is fast-forwarded at the release.
- **2026-11-28, QA over:** "set the version to 1.4.3, we are done with QA" (the person). U1 and U2 are
  done: 1.4.3 (20), and `Info-iOS.plist` left out of the Mac app, generated with xcodegen. The day's fixes
  from the person's own QA are committed and tested (2,900 tests): the Platform Companion tagline,
  ⌃⇥ in the launch form, Show in Storage, a project opening, its saves on the activity bar, and the
  Activity popover. The store's words are in `~/Documents/submission_1_4_3/`. Left: the CHANGELOG and
  README, CI, and the archive.
- **Corrected, the same day:** "this app does not have AI services" (the person). The privacy page had
  been made to say an assistant's app can send what it reads to its AI service, naming Anthropic; it says
  again, as before this plan, that Verbinal has no AI service and sends nothing to one, and that what an
  assistant (its own program) sends to its own service is between the person and that service. The two
  in-app sentences proposed for 5.1.2(i) are dropped.

## Verdict

Nothing in the code stands in the way of review. Two things stand in the way of the upload: the version
is still 1.4.2 (19), and QA 84 has not ended. The rest is words and the order of the steps.

## Before the upload

| # | What | Why | How |
|---|---|---|---|
| U1 | The version is 1.4.2 (19), the one on the store | App Store Connect refuses a build of a version it has; the Release build made here says 1.4.2 (19) | `MARKETING_VERSION` 1.4.3, `CURRENT_PROJECT_VERSION` 20 in `project.yml`, then `xcodegen generate`. After QA 84: it rewrites the project the person's Xcode has open |
| U2 | QA 84 is in its fourth session; plan 86's fixes are not seen on screen yet | 2.1: the app reviewed is the app that ships | QA 84 to its end, its findings fixed |
| U3 | The archive's stamp would read `3897b484+` | Xcode rewrote `Localizable.xcstrings` (559 lines) again; the Release build here was stamped with "+" | before Product ▸ Archive: a JSON check, `git checkout` the catalog, a clean tree |
| U4 | App Store Connect's Privacy Policy URL | 5.1.1(i): a link in the metadata and in the app. verbinal.com links none; the manual's page is `https://docs.verbinal.com/en/15-privacy/`, and Help opens the manual | the person checks the field holds that address |
| U5 | App Store Connect's new questions and terms | Age rating: Shared Location and Dating and Relationships, asked since 16 Nov 2026, "completed by January 12, 2027". The Developer Program License Agreement, updated 13 Oct 2026 | both No; the account holder accepts the agreement if not yet |

## Fixed with this plan

| Finding | Guideline | What was wrong | What was done |
|---|---|---|---|
| The privacy manifest's file dates | Privacy manifest, required-reason APIs | `contentModificationDateKey` is read of files in Verbinal's own container and app group (the bridge's sidecar, old run folders, unpacked gzip copies, saved workflows), and the manifest gave only 3B52.1 and DDA9.1. iOS's has C617.1 | `C617.1` added, the sources listed; the rest checked again: UserDefaults only `.standard` (CA92.1); no boot time, disk space or keyboard APIs |
| The privacy page | 5.1.1(i) | `PRIVACY.md` (March 2026) said Verbinal talks only to CANFAR and integrates no third party. The manual's page left out the catalogue mirrors (VizieR, Sesame), other archives (sdss.org, MAST) and what Remote Analysis keeps in CANFAR storage | chapter 15, en and fr, says each, and that Verbinal has no AI service and sends nothing to one; `PRIVACY.md` matches it and points to it. The site shows it when `main` gets it |
| One line in English in French | 2.4.5(ix) | Get Ready's "The analyses on this Mac need none of this." had no French (the other 22 keys without French are Xcode's `%@` copies of translated `%lld` keys) | translated |

## Should do, before the release

- **CI on Xcode 16.4.** None of the 187 commits has met it; `1_4_3` is not pushed. The store's archive is
  built here on Xcode 27.2, but the GitHub release is built there: push `release/1.4.3` and open the PR
  before the tag, as each of 1.4.0–1.4.2 needed (each failed CI first on 16.4 alone). It can run while
  Apple reviews.
- **The release words.** The CHANGELOG has no 1.4.3 entry, the README names neither Spec Viewer nor Remote
  Analysis, and What's New (en, fr) is not written (`~/Documents/submission_1_4_3/`, as for 1.4.2).
- **Screenshots (2.3.3).** Home has gained Spec Viewer and Remote Analysis since the store's pictures
  (1.4.0, 1.4.1). Not a rejection; a picture of Spec Viewer would show what 1.4.3 is.
- **GRDB's licence.** GRDB (MIT, since 1.3) asks its notice to go with the app; the app does not show it.
  A line in About, or the manual. Not a review item.
- **`Info-iOS.plist` in the Mac app's Resources.** The Mac target excludes `iOS/**` but not
  `Verbinal/Info-iOS.plist`, so it is copied in. Harmless; one exclude in `project.yml`, with U1's
  `xcodegen generate`.
- **The repository.** `dev_info/audit-2026-04-06.md` is tracked, and on `origin/main`, against the rule
  that `dev_info/` stays local (since `c93b89bc`, April). `git rm --cached` is the person's call: it is
  public already. `docs/plans/73-qa-handout-72.md` is still untracked.

## Accepted, as in 1.4.0, 1.4.1 and 1.4.2

These passed review three times on the Mac (and iOS 1.4.1) unchanged. A new reviewer may still read them
otherwise; each has a way out.

- **2.4.5(vi), "They may not present a license screen at launch".** The Terms of Use gate blocks the first
  launch until accepted. Its text is version 1, unchanged since 1.4.0, so no one who accepted sees it
  again. If a reviewer cites it: the Terms move to About and the Welcome card, Apple's standard EULA in
  App Store Connect — the person's decision, and a legal one.
- **2.5.2 and 2.4.5(iv), code.** The bundle holds Python: `verbinal_analysis`, its seven recipes and 17
  spectral templates (credited, from CADC's HST and ESPaDOnS spectra and SDSS). Remote Analysis copies it
  to the person's CANFAR storage and runs it in their CANFAR session; Image Discovery's probe fetches
  `syft` there. Nothing downloaded runs on the Mac. The review notes say so.
- **2.4.5(iii), processes.** Diagnostics' self-test starts the app's own binary with `mcp` and reads one
  line; an assistant's bridge is started by the assistant's app, not by Verbinal, and ends with it.
- **2.5.2, files outside the container.** Claude Desktop's configuration is written only in the folder the
  person grants with an open panel (a security-scoped bookmark); the other assistants' settings are
  copied, not written.
- **2.1, an account.** Portal, Remote Compute, Storage and Remote Analysis need a CADC account. The
  review notes say what works without one, and give a demo account if earlier versions did.

## Checked, and clear

- **Build.** Release, universal: `x86_64 arm64`, no warning in the code (one AppIntents metadata note),
  123 MB. It links only the system's frameworks and libraries: no third-party or private framework.
  Xcode 27.2 meets the Xcode 26 SDK rule (since 28 April 2026). The project equals what `project.yml`
  generates.
- **The bundle.** No `.DS_Store`, `__pycache__`, tests, READMEs or scripts with an executable bit; only
  the app's own Mach-O; Workflows and the analysis package as made. No `qa-person`, `localhost` or home
  path in the binary. Its `XCTest` strings are the test-host check, not a link.
- **Sandbox (2.4.5(i)).** Unchanged since 1.4.2: app sandbox, network client, user-selected files,
  Downloads, app-scope bookmarks, the app group, the keychain groups; no temporary exception. Hardened
  runtime in Release.
- **2.5.1, public APIs.** No `dlopen`, `dlsym` or private selector; `NSClassFromString` only for
  `XCTestCase`. No Apple Events, no Accessibility permission (Verbinal reads its own windows), no Screen
  Recording prompt (ScreenCaptureKit, its own windows, macOS 14.4).
- **2.4.5(ii), (iii), (vii).** No installer, login item, launch agent or update mechanism. No WebKit or
  JavaScript.
- **3.1, payments.** None; no donation link.
- **5.1.1(v), accounts.** No account is made in the app, so no deletion is owed.
- **Export compliance.** `ITSAppUsesNonExemptEncryption` NO stands: TLS by URLSession, and CryptoKit only
  for SHA-256 (12 uses: fingerprints, integrity).
- **5.1.2(i), third-party AI.** Verbinal has no AI service and shares nothing with one. An assistant is
  the person's own program on this Mac, which they install and connect; Verbinal answers its tools only
  after the switch (off by default) and the person's Allow in each session's window. What the assistant
  sends to its own service is between the person and that service, as the manual and the Terms (§6) say.
- **Tracking.** None; `NSPrivacyTracking` false, no tracking domains. The manifest's collected types
  (User ID, Credentials: linked, app functionality, not tracking) are as App Store Connect's labels should
  stay: 1.4.3 adds nothing the developer receives.
- **2.1 and 2.3, completeness.** No placeholder, "beta", TODO or "coming soon" in the interface. `try!` only
  on literal patterns and an in-memory fallback; `preconditionFailure` only on tool schemas, which the
  tests read.
- **The icon.** The ten Mac sizes and 1024.
- **2.4.5(ix), languages.** English and French in the one bundle; 3,555 keys, every one shown in French
  now.
- **Age rating.** App Store Connect has asked the new questions since 31 January 2026, so 1.4.2 answered
  them; 1.4.3 adds no user content, chat or browsing that would change the answers.

## For App Store Connect

**Review notes**, a draft:

> Verbinal is a client for the Canadian Astronomy Data Centre (CADC) and its CANFAR science platform.
> Without an account, Search (the CADC archive), Research and the FITS, Cube and Spec viewers work in full:
> for example, Search ▸ Target "M31" ▸ Search, then a result's preview, Download, and Open in Research.
> Portal, Remote Compute, Storage and Remote Analysis use a CADC account [the demo account above].
>
> New in 1.4.3 (Guideline 2.3.1(a)): **Spec Viewer** (Home ▸ Spec Viewer) opens 1D spectra from the
> archive or a file, with line lists, measurements and exports. **Remote Analysis** (Home, with a CADC
> account) runs Verbinal's named analyses on the person's CANFAR session, kept in projects, in their CANFAR
> storage by default. **Catalogue mirrors** (Settings ▸ Endpoints ▸ Catalogues): VizieR and Sesame answer from CDS or
> the mirrors at CfA, IDIA and NAOJ, in the order the person sets.
>
> AI assistants are optional and off by default. Settings ▸ AI Agent ▸ Allow external AI agents starts a
> local MCP server that only programs on this Mac can reach (a socket in the app group container; no
> network port). An assistant's app, such as Claude Desktop, starts Verbinal's own binary with the
> argument `mcp` as its bridge, and the person allows each assistant's session in a window. Verbinal
> contains no AI model and no AI service, and sends nothing to one.
>
> Verbinal runs no downloaded code on the Mac. The Python files in Contents/Resources/verbinal_analysis are
> its analysis recipes: Remote Analysis copies them to the person's CANFAR storage and runs them in the
> person's CANFAR session, on CANFAR's servers. Remote Compute does the same with code the person writes.

**What's New:** to write, en and fr, in 1.4.2's form: Spec Viewer and Remote Analysis, projects, gzip
files, every screen at half a laptop's width, Export All, the catalogue mirrors, and the fixes.

## Order

1. QA 84 ends, its findings fixed (U2).
2. 1.4.3 (20) and the `Info-iOS.plist` exclude; `xcodegen generate`; the gates; a commit (U1).
3. The words: CHANGELOG, README, What's New.
4. Push `release/1.4.3`, open the PR; CI green on Xcode 16.4.
5. A clean tree (U3); Product ▸ Archive; Validate; Distribute; the privacy URL (U4) and the review notes;
   submit.
6. When Apple publishes: the release, as for 1.4.2 (CHANGELOG dated, `main` fast-forwarded, tag `v1.4.3`,
   notes), which also puts the privacy page on the site.
