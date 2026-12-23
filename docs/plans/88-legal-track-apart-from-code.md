# Plan 88 — The legal track, apart from the code

**Date:** 2026-11-28. **From:** "I do not want to combine legal changes with the code … let's split legal
clarification and polishing from the code changes please; plan first, and explain; also, fetch latest
Apple guidance … and review our code base within this framework" (the person, 2026-11-28).

## 1.4.4 carries fixes instead, 2026-12-23

"just cut a release branch, we are going to submit to the store our fixes and improvements" (the person), with
the store's folder named for 1.4.4. So 1.4.4 (21) is the review's fixes and the assistants' events (plans 95
to 98), and what this plan calls 1.4.4 waits for a release of its own after it. Its rules stand: the Terms'
text and their version are unchanged in 1.4.4, nothing legal rides with the code, and the draft stays parked.

## Decided, 2026-11-28

"1.4.3 heading out to the store; 1.4.4 legal polish, updated terms to the store, and 1.4.4 published to
github as release as well" — and, for the privacy page, "A, features first" (the person).

| | 1.4.3 — the features | 1.4.4 — the legal polish |
|---|---|---|
| What | Spec Viewer, Remote Analysis, projects, catalogue mirrors, the fixes | the Terms of Use, licence notices; nothing else |
| Terms of Use | **unchanged**: text and version 1, as in 1.4.0–1.4.2 | the clarified §5–§6, version 2 (to confirm), after counsel reads both languages |
| Privacy page | **with 1.4.3**: chapter 15 (en, fr) and `PRIVACY.md` say what 1.4.3 does — the mirrors, Sesame, other archives, Remote Analysis's storage, no AI service. Already committed (8905d58e, 85c1db6b) | — |
| Privacy manifest | **with 1.4.3**: `C617.1` declares what the binary does | — |
| Where | `1_4_3` → `release/1.4.3`, CI, Archive, store; `main` fast-forwarded, tag `v1.4.3` | a branch from `main` after `v1.4.3`, so 1.4.4 is 1.4.3 and the legal commits alone; store and tag `v1.4.4` |

**Why the privacy page rides with 1.4.3:** docs.verbinal.com is built by `manual-site.yml` on every push to
`main` that touches `docs/manual/**`. Kept in 1.4.3, the page goes live by itself when `main` is
fast-forwarded at the release, with the chapters on 1.4.3's features, and is never wrong about the services
1.4.3 reaches. Merged to `main` ahead of the release, it would stop `main` fast-forwarding to
`release/1.4.3`. `PRIVACY.md` is at the repository's root, so it shows on GitHub, not on the site. Apple's
reviewer of 1.4.3 reads the page as it is for 1.4.2.

The Terms draft of 2026-11-27 is parked in `dev_info/legal-drafts/terms-v2-draft-2026-11-27.patch` (local);
`LegalText.swift` is as committed.

## What Apple asks now, and where Verbinal stands

Sources: the App Review Guidelines (last updated 16 October 2026), Apple Developer News (May–November 2026),
App Privacy Details, and the required-reason API reference.

| Apple | Verbinal 1.4.3 | Where |
|---|---|---|
| **5.1.2(i)**, since 13 Nov 2025, unchanged on 16 Oct 2026: "clearly disclose where personal data will be shared with third parties, including with third-party AI, and obtain explicit permission before doing so." Apple does not define "third-party AI" | Verbinal has no AI model or service and shares nothing with one. The MCP server is off by default, local only (a Unix socket in its container, no port), and every session waits for the person's Allow; the window says Verbinal cannot stop an assistant's own connections. 1.4.2 passed on 31 Oct 2026 under this rule, with the same design. **No change** | — |
| **5.1.1(i)**: a privacy policy, linked in App Store Connect and in the app, that says what is collected and with whom it is shared | 1.4.3 reaches outside hosts that 1.4.2's page does not list: three VizieR mirrors (CfA, IDIA, NAOJ, plan 58), Sesame at CDS when CADC's resolver can't place a name, and DataLink files at other archives (sdss.org, MAST) — a catalogue query, a target's name, a file request; nothing the developer or a partner keeps | 1.4.3 (the page, committed) |
| **App Privacy Details**: "collect" = sent off the device so that "you and/or your third-party partners" (code you added) keep it longer than the request needs | No SDK, no analytics; CADC, VizieR and the archives are not the developer's partners. The labels as answered for 1.4.2 stay | — |
| **2.4.5(vi)**: "They may not present a license screen at launch" | The Terms gate, unchanged in 1.4.3 (`UnderTheGate.swift` only keeps VoiceOver and the keyboard off the screens beneath). Version 2 in 1.4.4 shows the gate once to everyone who updates, in an update about the Terms: a reviewer may look at it harder. Way out if cited: the Terms in About and on the Welcome card, Apple's standard EULA in App Store Connect | 1.4.4 |
| **2.5.19 (new, 16 Oct 2026)**: hidden, dormant or undocumented features | The only launch mode is `Verbinal mcp`, the assistant's bridge; the review notes name it. Nothing else reads launch arguments; the test-host checks need XCTest's environment; one `#if DEBUG` (RuntimeInfo). **Clear** | 1.4.3 (notes) |
| **2.3.1(a)**: new features "described with specificity in the Notes for Review" | The notes gain Spec Viewer, Remote Analysis and the catalogue mirrors (plan 87) | 1.4.3 (notes) |
| **Required-reason APIs**: C617.1 = "timestamps, size, or other metadata of files inside the app container, app group container …" | `Gzip.swift`'s file dates are new in 1.4.3; the sidecar's, AppSupport's and WorkflowStore's were in 1.4.2 already | 1.4.3 (committed) |
| **Age rating**: Shared Location and Dating and Relationships questions since 16 Nov 2026, "completed by January 12, 2027" | Both No, answered at 1.4.3's submission | 1.4.3 |
| **Developer Program License Agreement**, updated 13 Oct 2026 | Accepted in the developer account before submitting, if not yet | 1.4.3 |
| **macOS 27.3**, Full Disk Access and Device Control (16 Nov 2026), "As AI agents become increasingly capable…" | Verbinal asks for neither: it reads its own windows, in its own process | — |
| **MCP at Apple**: Xcode 27 takes MCP tools (June 2026); Siri AI through App Intents is in developer preview, App Store submission "in the spring" | For later thought | — |

1.4.3 adds no AI, nothing the developer collects, and no new kind of access for assistants: 47 new tools
behind the same gate and kinds of change, and one new kind (the catalogue mirrors' settings), which asks.

## 1.4.4 — the legal polish

1. After `v1.4.3` is tagged and `main` fast-forwarded: `release/1.4.4` from `main`.
2. **The Terms:** the parked patch applied — §5's services (no Anthropic; the catalogue services, other
   archives, a connected assistant as a third party), §6 "Third-Party AI Assistants (MCP)": any MCP assistant
   or program on the Mac can ask to connect, only once the person turns it on and allows its session, with
   the controls as the code has them. "Last updated" its date. Counsel reads English and French first.
3. **The version:** `LegalText.version` 2, so everyone who updates accepts the new Terms once (§8 promises
   material changes are presented for acceptance). The person confirms. iOS shares the text: the iPhone and
   iPad app shows it at its next release.
4. **Licence notices:** GRDB's MIT notice in About and the manual.
5. 1.4.4 (21); a What's New of one line; App Store Connect can open 1.4.4 once 1.4.3 is approved.
6. The store, then GitHub as for every release: CHANGELOG, `main` fast-forwarded, tag `v1.4.4` (which runs
   `release.yml`), notes.

Nothing else rides in 1.4.4: a fix found after 1.4.3 waits for 1.4.5.
