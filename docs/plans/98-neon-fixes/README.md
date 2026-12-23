# Plan 98 — the review's findings, fixed

The review (`docs/plans/98-neon-review`, 2026-12-20) read every source file and wrote down 2,918
findings in 98 batches, changing nothing. This folder is what became of each one: a JSON file a batch,
with every finding's outcome, the reason, and the tests that hold it. Branch `neon-fixes`, 2026-12-22
and 23.

## How it was done

- **Verified first.** A finding was read against the code before anything changed. Some were wrong, or
  asked for the opposite of a decision already recorded; those say so.
- **One batch, one owner.** Each batch's files were changed by one agent, reviewed as a diff by the lead,
  then built and tested together with what it depended on, and committed with its outcomes.
- **Code fixed, not tests.** A test changed only when it was proven wrong. Those are listed below.
- **Oracles.** No law, limit, generator or tolerance changed (`docs/oracles.md`, rule 4). One model did, asked
  first (plan 95 D29): the sync's notes which choices each Mac may have heard of. Two cases were added (G29, G30),
  three race orders follow a new storage call, and `scripts/oracle-gaps` owns the files that were split off.
  Where a finding asked for another law or model to change, it is open below, for the person.

- **Checked by a second reader.** On 2026-12-23 an audit that changed nothing compared every outcome with the code
  (`docs/plans/98-neon-review/phase-10-fixes-verification-report.md`). It found none missing and none claimed that
  is not there. Four findings closed as already right or as decided could still fail a later caller; they are fixed
  since (NR-P1-007, NR-P1-031, NR-P2-002, NR-P2-006).

## Tests that were wrong

| Test | What was wrong |
|---|---|
| `BlinkAlignerTests` | took the difference of the two north angles as the turn, as the code did, which put different sky under the same point; it now checks that the same sky falls at the same place |
| `MarkTests`, a DS9 region | expected coordinates rounded to fewer figures than the mark has |
| `AssistantConnectionsTests` | expected Close for an older bridge without a session, where Close could do nothing |
| `FindImagesWithPackagesShapingTests` | its stub called two images probed that had no package list, and asked for no package |
| `RemoteComputeScreenTests` | set the language aside by hand after "BASH", because only lower case was understood |
| `ResearchFileTransferTests` | signed out, expected a proposal that could only fail once approved |
| `ReplayTests` | one wrong assertion had been hidden behind an expected failure: another history is as small |
| `SyncOracleTests`, three race orders | written for one storage call fewer: a sync now also asks whether the collection's folder is public |
| `EventLogEntriesTests` | removed with the unused buffer it tested |
| `EventSubscriptionsTests`, a stream that cannot be written | cancelled the stream itself, so it passed whether or not the stream stopped |
| `SpecProjectConcurrencyTests`, two saves at once | asked for the second before the first had begun to write, so both went as one; it holds the write open now |

## What a person or an assistant will notice

For the change log of the release that carries it.

**Viewers and marks**
- North Up puts north up; linked tabs and iPhone follow. The blink overlay is aligned to image A's view, with
  B's own shape, on tab A only. Readouts, crosshair and Go To were half a pixel off.
- A flat image is drawn, black, instead of nothing. A new FITS file forgets the crosshair, flip and area of the
  one before. A dropped cube opens in a new tab. A sideways swipe pans.
- DS9 regions keep ten figures; spectral marks are comments in them. Positions out of range are refused.
- Closing a tab keeps the shown tab and the blinking pair. Blink keys leave typing and shortcuts alone.
- SPECSYS is read by every FITS reader. Files with a `segment` column open as separate orders. A cube region
  sent again shows its new spectrum. Every file dropped on Spec Viewer opens.

**Search and Research**
- The form refuses numbers it cannot read; dates take whole years, months and days. Unread cells sort last.
- Delete in the Research list, Clear of recent searches and of saved queries ask first. A partial delete keeps
  the record with what is left.
- Exports leave out bookmarks and include every kept file. An export no longer writes over what cannot be read.
- Each download in the detail view says its own outcome.
- Downloads that end at the same moment under one name are all kept. One could replace another, with no error.

**Storage and the sync**
- An item a store refuses, or fails to remove, keeps its place in the sync: no removal and no older copy is
  sent to the other devices. A listing failure after sending keeps what went. Retries wait at most 30 minutes.
- "Brought to this Mac at the last sync" counts an item once, and none that was refused.
- A collection whose folder is public is not synced, and says so. A clear is asked about once.
- Move To never removes the storage copy of a file missing on this Mac. The home folder cannot be deleted by a
  tool. Empty files are refused by upload. Upload progress is in bytes and never steps back.

**Portal, jobs and sign-in**
- Sign-out cancels a sign-in under way, and signing in from a free screen goes on to the screen asked for. An
  expired session asks to sign in, once.
- Portal cards keep their state when the window is resized. The stars of the launch form follow a default
  changed in Settings, by an assistant or by the sync. A registry's secret is cleared when the registry changes.
- Clear History of batch jobs asks first. A job that is terminated, or no longer listed, has ended. Long logs
  show their end; Copy takes all.

**Remote Analysis, Remote Compute and images**
- Stacking refuses a mixture of units. Failed runs cannot be exported. A result over 1 MB is said as done, and cut.
- Runs are kept per account. A failed compute session is cleared before a launch; two askers share one launch.
- A probe that failed is a failed row, with its reason; conda environments are listed. The inspector installs
  one release of syft, checked against its checksum.
- Copy to Storage takes what is done in the project while its files go, and the files a run writes meanwhile. Both
  were left out, and the edits lost.
- The analysis package is 1.7.0. Redeploying it removes its folder first.

**Assistants**
- A write applied at once that then fails is withdrawn from Pending. Another session's proposal cannot be
  withdrawn. Unreadable stored permissions ask for everything.
- Tools refuse at the asking what could only fail once approved: signed out, no such file, a title taken, a
  position out of range. Downloads and exports have time limits (10 minutes and an hour).
- `search_observations` refuses ADQL together with a cone; a `cursor` that is no `next` is refused;
  `delete_sessions_bulk` fails when none was deleted; `get_data_links` can answer empty after 20 s;
  `launch_headless_job` refuses bad environment names; `set_vospace_acl` refuses blank group names.
- The bridge looks again at once when it is told Verbinal is back. When Verbinal goes as its streams are asked for
  again, the bridge goes on looking, and closes the link that failed.
- Two controls with one name keep their ids (`…#2`) when the window moves.
- An `mcpServers` in Claude Desktop's configuration that is not a JSON object is refused, not replaced.

**iPhone and iPad**
- Reminders follow a change made in Settings. An expired session is not shown as failed. Empty load and storage
  rings say why. A deletion says how many it removes at most.

## For the person to decide

Each was left as it is. The finding's own record says more.

**Laws and models of the oracles**
- **NR-P8-035**, the screens: the check of Home's tiles never bounds the last line. Proposed: bound it too.
- **NR-P8-466**, the sync's S5 (never a clock) has no hand-made cases. Proposed: replay the others' with the
  clock ten years off.
- **O3**, saving a project: its histories have no copy to storage. The edits lost during one were found by reading,
  and a unit test holds the fix. Proposed: a step for it.
- **NR-P8-349**: simplify one walk of the sync oracle's model.

**Security**
- **NR-P1-036**, add-ons: check the code signature of an add-on. It needs a signed Verbinal Pi to try against.
- **NR-P1-016**, and sign-in: whether the token may also go to a host that only a service's own registry entry
  names, outside CADC's and CANFAR's; and whether the password may go only to those. Today the first gets no
  token, and the password goes where the registry, or an override, puts the sign-in.
- **NR-P7-026**: hashes for the Python packages in Verbinal Pi's bundle. Making the list needs the network.
- **NR-P7-022**: a signed release from GitHub needs secrets there.

**Science**
- **NR-P4-005**: the unit of `position_resolution` in `caom2.Plane`, so the IQ column can offer its units.
- **NR-P4-007**: a frequency or energy bound on Spectral Sampling and Bandpass Width is converted as a position,
  as CADC's own web page does.
- **NR-P1-112**: warn that a linear axis is approximate? Cutouts of CAR and ZPN images would then be refused.
- **NR-P5-127**: a blank voxel dims its neighbours in the volume. The fix doubles the volume's memory.

**Add-ons**
- **NR-P1-004**: a file handed to an add-on would lose the permission to read it. Nothing hands one over yet.
- **NR-P1-270**: an add-on's minimum version of Verbinal, and its need of a sign-in, are not enforced. Doing so
  needs words on its tile. The one add-on there is asks for a version older than this one.

**Behaviour**
- **NR-P2-145**: match a registry's login to the image pasted. **NR-P4-145**: allow uploads of empty files.
- **NR-P4-154**: "the same name and size is the same file" when Research files go to storage.
- **NR-P2-264**: which screen each of about 60 more tools should show when it proposes something.
- **NR-P5-072**: spectra taken from one cube share one set of spectral marks, the cube file's. Should each have
  its own? It changes what is stored.
- **NR-P3-197**: a look at one storage item lists its whole folder. Asking for the item is cheaper, but the gate's
  oracle has a storage that only answers lists: its model would have to learn the question.
- **NR-P7-126**: what iPhone and iPad take from the Mac's folders is a list of exclusions. Its own plan.

## Checked at the end

On 2026-12-23, on macOS 27.2.1, on the last code of this branch:

| Tests | Passed | Skipped | Failed |
|---|---:|---:|---:|
| Kit (three targets) | 1,056 | 1 | 0 |
| Mac app, screen locked | 3,461 | 96 | 0 |
| iPhone and iPad | 79 | 0 | 0 |
| Recipes, Python | 64 | 156 | 0 |

- 95 of the Mac app's skipped tests need a window on an unlocked screen. They last passed with the screen unlocked
  before the audit's fixes, in a complete run of 3,537, and are still to run on the last code.
- In the Mac app's complete run one test failed: compiled Python files, left in this folder by a check of this work,
  had gone into the app. They are deleted; the test passes, and the Release build has none.
- `testS3NoFalseConflict` passes since D29 (a), with all seven laws of the sync.
- The Release build works for Apple silicon and Intel, unsigned, with Xcode 27.3 and no warnings. CI builds with 16.4:
  it has not run on this branch, which is not pushed.
- Errors older than this plan were fixed on the way, each with a test that failed before: Copy to Storage, Claude
  Desktop's configuration, the order of what an assistant reads, downloads of one name, an item counted twice by a
  sync, and a failed link left open by the bridge (above). The gap check found the last three.

## The gap check

`scripts/oracle-gaps` puts one fault at a time into code an oracle holds and sees whether a test notices. It was run
on every line of that code this branch had changed: 328 faults. Four of its thirteen lists (o2, o6e, o6w, o7) pointed
at code this work had moved, and could not start; they are right since the audit.

- **It found four errors**, fixed above: downloads of one name written over each other, a link to Verbinal the bridge
  left open, a sync's count of what arrived, which could be -1, and an item it counted twice. The -1 was this
  branch's own.
- **It found code no test held**, right as it was, and tested since: Verbinal lost again while its streams are asked
  for, streams ended together, the frame decoder's large messages, an item a store refuses, a cleared note, overlapping
  saves of a project, one opened while another still is, hours and degrees told apart, right ascension within one turn,
  a download that is gone told from a name taken.
- **What still gets through cannot matter**: a boundary no value meets exactly, an order nothing depends on, memory or
  time, a line of the log. Those of a whole line are written in the lists' `except`, with why. The rest: a stream
  already ended told so once more (`EventSubscriptions` 209 and 218), the fifth try of a download's name, a revision
  taken from itself (`SpecProjectStore` 436), a folder listed though nothing was sent (`StorageSync` 353), and the
  limits in `Doppler`, `SIPDistortion`, `FITSWCSTransform` and `FrameCodec`.
- The tool itself left a test running when its time was up, and one filled the memory. It ends all it started now, and
  stops a test that takes over 4 GB.

## Not checked here

- **scipy and specutils** are not on this Mac: 156 of the 220 recipe tests skipped. Run them on the compute image
  before a release (package 1.7.0). The changed probe and inspector scripts have not run on CANFAR.
- **A signed build**: one sign-in and sign-out (the Keychain), saving Search results over a file, Verbinal Pi in its
  sandbox, "Open With" in Finder.
- **To look at**: the volume at rest (one jitter pattern, NR-P5-108), the export sheet, the Workflows editor,
  Settings ▸ Storage, renaming in Search's side panel, the Spec overview, the setup wizard, iPhone plot gestures.

## In numbers

| Part of the review | Fixed | Partly fixed | Already right | Kept as decided | Open | All |
|---|---:|---:|---:|---:|---:|---:|
| Phase 1: shared kit | 397 | 21 | 14 | 14 | 3 | 449 |
| Phase 2: app shell and services | 297 | 13 | 29 | 22 | 0 | 361 |
| Phase 3: MCP, sessions, events | 222 | 14 | 8 | 2 | 1 | 247 |
| Phase 4: Search, Research, Storage | 358 | 46 | 19 | 9 | 0 | 432 |
| Phase 5: viewers and marks | 215 | 19 | 22 | 2 | 2 | 260 |
| Phase 6: Remote Analysis, Remote Compute, images | 318 | 15 | 7 | 7 | 0 | 347 |
| Phase 7: iPhone and iPad, add-on, scripts, CI | 192 | 16 | 6 | 9 | 2 | 225 |
| Phase 8: tests | 542 | 34 | 11 | 8 | 2 | 597 |
| **All** | **2541** | **178** | **116** | **73** | **10** | **2918** |

| Severity | Fixed | Partly fixed | Already right | Kept as decided | Open | All |
|---|---:|---:|---:|---:|---:|---:|
| S1 | 132 | 3 | 9 | 0 | 3 | 147 |
| S2 | 1060 | 53 | 48 | 13 | 2 | 1176 |
| S3 | 1035 | 102 | 48 | 48 | 5 | 1238 |
| S4 | 314 | 20 | 11 | 12 | 0 | 357 |

## Open (10)

| Finding | Severity | File | Outcome |
|---|---|---|---|
| NR-P1-004 | S1 | `AddonActivationContext.swift` | Real contract gap with no reachable path: the host only sends .launchEmpty (LandingView.swift:327). Doc corrected. Before a file is ever sent: open it with NSWorkspace.open([file], withApplicationAt: addon.bundleURL) or stage it in the App Group, in AddonRegistry.activate and VerbinalPiApp.handleActivation. |
| NR-P1-016 | S1 | `NetworkClient+TrustedHosts.swift` | Widens where the token goes, which this work may not do. Base URLs (hence registry-moved sign-in, Skaha, storage, archive) are already included; only a capability or serviceRoot on another host outside the CADC families would get no token. Owner decision; if wanted, add https hosts of capabilityURLs/serviceRoots to trustedHosts(from:). |
| NR-P7-022 | S1 | `release.yml` | README.md:124-130 documents the GitHub build as unsigned (the store is the signed channel). Signing needs the owner's Developer ID certificate, a Developer ID profile (restricted keychain/app-group entitlements) and a notary API key as repository secrets; then release.yml: import certificate, archive with entitlements, exportArchive method developer-id, notarytool submit --wait, stapler, verify. Ad-hoc signing is not a fix: the restricted entitlements would not be honoured. Also README's right-click Open no longer bypasses Gatekeeper on macOS 15+. |
| NR-P5-072 | S2 | `SpecViewerModel.swift` | Real: a cube's spaxel/region sources share the cube file's mark target (and match item(at:)). Proposal: decide whether spectral marks of a derived source are per source; if so add an optional qualifier to MarkStore.Target used only by sources made by SpecViewerModel.add (mark it on SpecSource), with a fallback read of the file's existing spectral marks so none is lost, and skip those sources in item(at:). Changes stored keys, so owner's call. |
| NR-P8-035 | S2 | `ScreenOracleTests.swift` | Real gap: checkTiles never bounds the last line (a single line of 6 full tiles at 1600 pt would pass). Adding it changes an oracle's law, which this batch may not. Proposal: in the loop require (1...columns).contains(line.count) for the last line, as checkFlow does, plus one calibration with a row of columns+1. |
| NR-P1-270 | S3 | `AddonRegistry.swift` | Neither field is enforced and doing so needs new UI ("update Verbinal" tile, sign-in prompt). Comments in AddonManifest now say so. Proposal: compatibility on InstalledAddon vs CFBundleShortVersionString, shown by LandingView; the only addon asks 1.2.0, below the host. |
| NR-P3-197 | S3 | `AppState+AssistantMade.swift` | files.node() would be cheaper and decide folders of 500+, but oracle O2 holds the listing behaviour (GateOracleTests storage model answers listings only; plan 95 P12). Owner decides: teach the oracle world node queries, then use node(username:path:) in AppState.node. |
| NR-P5-127 | S3 | `Cube.metal` | Real but dim-ward only: linear filtering blends the 0 sentinel into neighbours of blanks, lowering values (never above real data; MIP unaffected). Proper fix: an rg16Float texture of (value*validity, validity) sampled and divided in Cube.metal (CubeModel ingest, HalfFloat, renderer upload and pick), doubling volume memory and changing how edges look: owner's call. |
| NR-P7-126 | S3 | `project.yml` | Real structure debt, many files. Proposal: add a VerbinalIOSCore target to shared/VerbinalKit/Package.swift holding Verbinal/iOS/*/Models and the pure services the test target lists (ComputeRun, RunCodeContract first), import it in both targets; separately move sources into Shared/, macOS/, iOS/ roots. Its own plan. |
| NR-P8-466 | S3 | `SyncOracleTests.swift` | Real: S5 has no hand-made cases. Adding them changes what a law replays. Proposal: testS5NeverAClock passes cases: SyncCases.all, each copied with shift = .init(mac: 0, seconds: -315_360_000), then run the oracle. |

## Partly fixed: what is left and why (178)

| Finding | Severity | File | Outcome |
|---|---|---|---|
| NR-P1-036 | S1 | `AddonRegistry.swift` | manifest.addonID must equal the bundle id; urlScheme must be verbinal-[a-z0-9-]+; activation opens the addon bundle itself. Left: code-signature/Team ID check (lead/owner: SecStaticCode requirement covering both MAS and Developer ID signatures, verified against a signed Pi build, else the official addon could be refused). |
| NR-P4-005 | S1 | `CellFormatters.swift` | rest-frameenergy and provlastexecuted (a second typo) fixed. "iq" left: unit of caom2.Plane position_resolution unconfirmed here (formatter is degree-based; a wrong key would show 3600x values). Lead: read its unit with describe_tap_schema, then add "iq" to the matching set and kindOverrides. |
| NR-P7-026 | S1 | `bundle-python.sh` | A tarball sha256 is pinned (taken from the local cached copy; compare it with the release's SHA256SUMS), a hash is required for any other version, the .part is verified before being renamed, and every package including dependencies has an exact version. Left: pip --require-hashes needs a lockfile with wheel hashes, which needs network. |
| NR-P1-044 | S2 | `JSONRPC.swift` | Both decoders require jsonrpc 2.0; a response must have a result or an error and not both. Explicit `id: null` still reads as a notification: pinned by JSONRPCTests.testRequestWithExplicitNullIDDecodesToNull and MCP forbids null ids. |
| NR-P1-049 | S2 | `SocketSidecar.swift` | Sockets are removed only on ECONNREFUSED/ENOENT/ENOTSOCK, never when the probe could not be made. Left: on Darwin a full backlog also answers ECONNREFUSED and cannot be told apart; blocking connect on AF_UNIX returns at once there, so no O_NONBLOCK. |
| NR-P1-068 | S2 | `JSONWriteTool.swift` | A cancelled call now enqueues nothing. No separate planning deadline: plan() requests have their own timeouts, the router answers at 45 s and lets work carry on by design (plan 30 L), and the write ceiling bounds it. |
| NR-P1-112 | S2 | `FITSWCSTransform.swift` | det.isFinite is now required (isValid and fromHeader). Missing CRPIX/CRVAL defaulting to 0 is the FITS default: by design. NOT changed: isApproximate for .linear projections, although the projection doc comment says it warns. Owner decision: setting it would make FITSCutter refuse CAR/ZPN images and show the 'legacy header keywords' warning text for them. |
| NR-P1-214 | S2 | `DiskPersistence.swift` | delete() now logs failures (write already logged a failed migration write). No lock or queue added: every owner of a store is main-actor or actor confined, one store per file. |
| NR-P1-215 | S2 | `AutoApplyPolicy.swift` | rule(for:appliedAtOnce:) no longer says 'waits' for something applied. The verb-class methods stay: toolSentence is PublishedManifest's fallback (get_current_view.autoApplyEnabled still exists) and rule/appliesAtOnce serve AutoApplyHook(shouldAutoApply:) and existing tests. |
| NR-P1-219 | S2 | `JSONRPC.swift` | The bridge no longer decodes every reply whole (see 220). The params/result round trip stays: `params` is raw bytes by contract (JSONRPC.swift doc comment) and Foundation gives no access to a raw sub-value; reordering JSONValue's probes would only move the cost between strings and numbers. |
| NR-P1-220 | S2 | `ResilientBridge.swift` | Replies are matched by the id already parsed; JSONRPCResponse is decoded only for the handshake, tools/list and events/list. Left: fromClient still decodes each request, and the small manifest file I/O stays on the actor (moving it adds reentrancy to oracle-held code). |
| NR-P1-233 | S2 | `NetworkClient+Range.swift` | A 206 is now read to its end before the cancel. Per-byte AsyncBytes iteration remains: replacing it means a delegate-based transport through RequestLedger.recordedBytes. |
| NR-P2-019 | S2 | `AgentImageEncoding.swift` | Downscaling is gated on the longer side. Left as is: maxSide is clamped to 256…2048 by ViewerImageArgs.side, the sRGB space is never nil, and transparency was not changed: the spectrum picture forces an opaque page, the FITS and cube canvases draw a background (not re-checked pixel by pixel). |
| NR-P2-097 | S2 | `HeadlessJobsDetailSheet.swift` | The doubled labels are removed and the comment corrected. .contain stays: .combine with hidden icons would take the row's buttons away from assistants and VoiceOver. |
| NR-P2-116 | S2 | `AppState+Endpoints.swift` | Trust updates are now chained, so an older host set can no longer land last. A request made in the one actor hop after a change could still go before the hosts are trusted; closing that needs NetworkClient to read LiveEndpoints (kit change). Default CADC/CANFAR hosts are always trusted. |
| NR-P2-145 | S2 | `SessionLaunchModel.swift` | The secret is cleared when the registry picker changes. Matching the credentials to a pasted image's host is an owner decision: the picker lists only CANFAR registries, so a refusal would break valid pulls. |
| NR-P3-015 | S2 | `GuideSync.swift` | keep/remove now log, and a refusal by the checks is recorded in ChangeLog for the person. Left as is by design: the local updatedAt (the record carries no date; the sync uses revisions, never a clock, S5) and the ChangeLog entry for a change from another device (CollectionKind.fromAnotherDevice records it on purpose). |
| NR-P3-033 | S2 | `SessionApprovalView.swift` | init refreshes and the window is laid out before centring, once. No deinit close: AppState keeps the object for the app's life. activate(ignoringOtherApps:) kept: the prompt must come forward over the assistant's app. |
| NR-P3-041 | S2 | `GetServiceHealthTool.swift` | seen() is read before the probe. The probe's /availability answers still enter RequestLedger and can clear a failing streak: excluding them is a ledger change (kit) and a product call. |
| NR-P3-085 | S2 | `WorkflowStore.swift` | Templates are parsed once. The second read of a small local file and sidecar per mutation is left: it is per click, not per redraw. |
| NR-P4-050 | S2 | `DownloadedObservation.swift` | the duplicate main branch is gone (grantedURL). The URL is returned unstarted by contract: its readers start their own scope (FITSViewerModel, ExportService) |
| NR-P4-057 | S2 | `ObservationNoteStore.swift` | Tags are cleaned before the emptiness check; the unused noteTag table stays, since removing it needs a migration. |
| NR-P4-058 | S2 | `ObservationSpotlightIndexer.swift` | contentURL and the comments are fixed; routing a Spotlight click would be a new feature and signing out keeps Research, so no de-index. |
| NR-P4-060 | S2 | `ObservationStore.swift` | No fallback to the shared database any more; the per-name cache is test-only by design. |
| NR-P4-078 | S2 | `ResearchRootView.swift` | Finished and failed downloads and the success message show; the list width clamp was not changed (the minimum is decided). |
| NR-P4-125 | S2 | `TargetResolverService.swift` | Sesame is now asked for each spelling (stopping when no mirror answers). Asking SNV for simbad/vizier stays: the recorded choice (plan 58 C, comment in resolve), and the answer names the resolver. |
| NR-P4-145 | S2 | `UploadFileToVOSpaceTool.swift` | The empty-file refusal stays (pinned by testStageCopyForUploadPreservesBytesAndRejectsEmpty) but its message now says so, and the size is read under security scope. Allowing empty uploads is the owner's call. |
| NR-P4-154 | S2 | `VOSpaceResearchStorage.swift` | Folders are refused. 'Same size is the same file' is ResearchStorage's recorded contract (Research/Services/ResearchFileTransfer.swift); comparing bytes by downloading first is an owner decision, since a different same-size file could be lost if the Mac copy is then removed. |
| NR-P4-165 | S2 | `StorageSyncState.swift` | Load and save failures are logged and an unreadable state file is copied aside. The file name is unchanged: renaming it for the punctuation collision would be a data migration. |
| NR-P4-171 | S2 | `SyncItem.swift` | A new revision no longer inherits the earlier one's history fields. Renamed CodingKeys with Mirror left: no synced item renames a key that adding() reaches. |
| NR-P4-180 | S2 | `ResearchDataMenu.swift` | Left on the main actor: moving off it would let saves land between the backup and the verification. |
| NR-P4-184 | S2 | `AppState+SearchFormTools.swift` | Attribution passed as a parameter; run_saved_query now reports a refusal. wait:false still returns when the main-actor task is queued, and run_saved_query still does not await the CADC answer (same started semantics as before). |
| NR-P4-189 | S2 | `TAPClient.swift` | The LRU no longer holds a key twice. Requests are not coalesced: a duplicate is one extra request. |
| NR-P4-204 | S2 | `ResearchRecordRepair.swift` | Asks are deduplicated by observation, refilled and cancellable; batching the whole-file rewrite per record was not done. |
| NR-P4-211 | S2 | `UploadFileToVOSpaceTool.swift` | Upload now shows on the activity bar and leftover staged copies are swept. Staging stays synchronous (same-volume clone; a detached upload of the original sent empty bodies, per the comment) and is not cancelled on quit. |
| NR-P4-214 | S2 | `CollectionKind.swift` | One decoder for the bases and delete asks for the node instead of listing. Listing after a write is needed for stamps (plan 95 D9); ensureFolder per write and repeated hashing stay. |
| NR-P5-095 | S2 | `CubeVolumeRenderer.swift` | A discrete GPU now renders into a .managed texture and synchronizes it. .bgra8Unorm already matches both views' colorPixelFormat and there is no early return between saving and restoring viewportAspect. The snapshot stays synchronous: export and get_cube_image need the picture back at once. |
| NR-P5-106 | S2 | `SpecViewerModel.swift` | close() no longer restarts the plot when the selected source is unchanged, and resets the view when the fallback selection changes. A superseded SpecPlotData.make still runs to its end (it checks no cancellation, in the kit); its result is dropped by generation. |
| NR-P5-111 | S2 | `AppState+SpecTools.swift` | open_spectrum reads the file once; 'already open' uses item(at:); wording no longer says 'again'. add_to_project still reads twice (readRefusal, then addToProject): passing the read through means changing ProjectMemberTools and the session. |
| NR-P6-021 | S2 | `ImageManifest.swift` | Local cache: a name another image holds, or over 200 bytes, gets a hash suffix (plain names unchanged, so old files and old versions still read); hidden names are prefixed. The VOSpace manifest path still uses sanitize(), shared with both probe scripts and the storage sync: changing it changes the remote layout. |
| NR-P6-083 | S2 | `SpecProjectStore.swift` | Stale bookmarks are regenerated. Not pruned: knowing which are unreferenced means reading every project, offline storage ones included, and a moved file gets a new identity anyway. Proposal if wanted: prune on Delete only, for identities no cached project names. |
| NR-P6-127 | S2 | `CanfarChip.swift` | The sleep's cancellation now ends the loop. Polling stays the chip's: it only matters while the chip is shown, and tools refresh the model themselves. |
| NR-P6-145 | S2 | `SpecProject.swift` | Merge no longer encodes each side twice or re-encodes runs, and orders with a Set. The per-source JSON round trip stays: a hand decoder would be a second definition of the file format, for tens of sources. |
| NR-P6-153 | S2 | `inputs.py` | A ~ path must now be ~/... with no '..'. Symlinks are deliberately still followed: a person's /arc home commonly links into project space, realpath containment would refuse their own files, and whoever can plant a link or write the request already runs code in that home. |
| NR-P6-154 | S2 | `inputs.py` | Only http(s) is fetched; HTTPException/ValueError become InvalidInput and the partial is removed. Not done: restricting the certificate to CADC hosts or refusing cross-host redirects (CADC data URLs redirect to other hosts that need it, and DataLink may point off CADC); http stays allowed, with no certificate. No shipped recipe calls inputs.image yet. |
| NR-P7-044 | S2 | `DeviceFiles.swift` | unkeep now replaces atomically. Keep/Don't Keep leaving viewers open is recorded (plan 48, "Not as planned"); a streamed re-read by the old path (other HDU, Share) still fails: retargeting would need the three viewers and FileInspection. |
| NR-P7-052 | S2 | `iOSStorageFolderView.swift` | Storage problem and listing problem are shown apart and the former cleared on a fresh look; importer errors are said; a folder of the same name is refused instead of offering Replace. The username cannot change while the menu sheet lives: that takes a sign-out. |
| NR-P7-097 | S2 | `DeviceLibrary.swift` | An older listing that finishes late is dropped. A lower cap trimming without closing viewers is recorded (plan 48). |
| NR-P7-101 | S2 | `FileInspection.swift` | Progress only moves forward and only while the download runs. A replaced inspection's download still finishes into the cache (the person asked for it; screens reload the library when shown); the small lookup in init is left. |
| NR-P8-032 | S2 | `NewFilesOracleTests.swift` | The time is read again after the minute wait. No clock injected into the exporters and the 8 names left: an oracle, harness hygiene only. |
| NR-P8-075 | S2 | `EveryScreenNamedTests.swift` | Sheets are closed by defer too. The 700 ms settle stays (screens without hand tags have no condition to wait on; the other waits are already bounded) and the 250 ms best-of-five limit is a calibrated gate documented in the test; widening it would weaken it. |
| NR-P8-077 | S2 | `FileIdentitySyncTests.swift` | Stores get their own ChangeLog. FileOrigins.shared is in memory in a test host and keys are unique temp paths, so nothing is left to clear; no injection seam added. |
| NR-P8-078 | S2 | `GateOracleTests.swift` | Waits on AgentsService.registering and a bounded eventually; the world is retained. The 2 ms applier delay and serial mock handler stay: XCTest runs these serially. |
| NR-P8-086 | S2 | `MoveToToolsTests.swift` | DownloadsFolder.chosen is restored and tearDown no longer crashes on a failed set-up. The records and sync are the test run's own (AppSupport is isolated), so AppState was not given a second store. |
| NR-P8-166 | S2 | `ImageDiscoveryArrivalsTests.swift` | The on-screen tests poll for the words instead of sleeping 800/1800 ms; the 100 ms sleeps are gone (onAppear subscribes before returning). The debounce assertions still rest on the model's 1 s and 2 s timers: a clock seam would be an app change. |
| NR-P8-189 | S2 | `SessionApprovalTests.swift` | The file is read with try. The reviewer missed that 'relay-a' IS the fingerprint (SessionApprovals.swift:230, session(forRelay fingerprint:)), so it is kept by design; asserted as kept. |
| NR-P1-253 | S3 | `AgentAttribution.swift` | The phantom random id is gone (AgentAttribution.noProposal), and the badge no longer shows a From proposal row for it. NOT made optional: older versions could not decode a saved row without it. The origin stays the tool's name, as every live operation in the activity log has it. |
| NR-P1-266 | S3 | `RelayWatches.swift` | Opens with O_DIRECTORY\|O_CLOEXEC. Event mask unchanged: the watched App Group folder is not replaced while a relay runs, and the relay also polls. |
| NR-P1-304 | S3 | `FITSParser.swift` | A NUL-filled block is now recognised as padding. Errors from a later header still end the HDU list rather than propagate: the recorded choice ('Trailing padding or non-standard block — stop parsing, not an error'); propagating would stop files that open today. |
| NR-P1-305 | S3 | `FITSWCSTransform.swift` | CTYPE is uppercased and RA normalised at the reference point. The linear fallback for an out-of-domain plane point is documented as deliberate (comment in pixelToWorld, O5 W1 limits). |
| NR-P1-341 | S3 | `AddonRegistry.swift` | Stale comment removed. Scan stays synchronous: two LaunchServices lookups and two small plists; async would need AppState/LandingView changes and flash the tile. |
| NR-P1-350 | S3 | `AgentSession.swift` | ListSubscriptions, EventsWire and closeAll now share one JSONValue frame builder and EventsWire.complete. Left: AgentSession.notification stays on JSONSerialization (the relay identity is an Any object), HeldStreams encodes JSONRPCResponse values; these frames cannot fail to encode, and `as? Bool` accepting 1 only affects a client's own toolsListChanged flag. |
| NR-P1-371 | S3 | `MCPBridgeService.swift` | The id is read from the parsed frame instead of a second decode, and inline requests reuse the parse. A tools/call task still parses again, and the reply round-trips need JSONRPCResponse/MCPProtocol (MCPCore) to change shape. |
| NR-P1-373 | S3 | `PublishedManifest.swift` | The second verbClass lookup is gone. One rule hop per tool remains; an atomic snapshot needs AIToolRouter and AgentsService, and a torn list is corrected by ToolInputsWatch's next look. |
| NR-P2-146 | S3 | `ExportService.swift` | ChangeLog is injected. The action name stays export_research_bundle: it is the tool's name, which the session log records for this export. |
| NR-P2-159 | S3 | `AppState.swift` | prewarmTask is @ObservationIgnored; splitting AppState is structural work for the lead. |
| NR-P2-167 | S3 | `ViewerChoiceSheet.swift` | The sheet is item-bound to the pending URL, so it shows the file its buttons open; only the frame changed to sheetFrame. |
| NR-P2-185 | S3 | `Session.swift` | A blank name is refused (assistant and form). No character or byte rule added: what CANFAR accepts or rewrites is in no fixture or test, and guessing could refuse names that launch. |
| NR-P2-222 | S3 | `HeadlessLaunchTabView.swift` | The first project and image are chosen on first showing, and a catalogue change under the tab drops a gone image. A change while the tab is not mounted is not reconciled: it cannot be told from an image picked from another registry, which must not be swapped. |
| NR-P2-264 | S3 | `AgentsService+Navigation.swift` | The omitted aliases and newer tools the finding names now navigate like their twins. Not done: a per-tool target for every proposing tool with a completeness test, which means choosing where ~60 other tools take the window (a product choice). |
| NR-P2-295 | S3 | `SessionLaunchModel.swift` | Removed the first of the three groupings; the repeated cascade calls are harmless and left. |
| NR-P3-110 | S3 | `TaskRegistry.swift` | The bar entry now starts when the save began; the double forget is gone. Left: an overtaken run still ends as .cancelled (a new non-failure outcome would change the event vocabulary of oracle O6), the cause is read at show time (the Task inherits began's task locals), and no deinit (the waiting task holds self weakly and ends within a second). |
| NR-P3-120 | S3 | `JobHistoryStore.swift` | keep() now drops empty ids and applies this Mac's attribution. record() order left: its documented contract is latest sighting on top, and live records are dated when seen. |
| NR-P3-126 | S3 | `AppState+ProposalAppliers.swift` | export_cube_figure no longer moves the window with no cube. Rendering and writing stay on the main actor: FigureExport.toDownloads would have to be split, outside this batch. |
| NR-P3-127 | S3 | `AppState+SessionTools.swift` | 'flexible' with a size is now refused without the Portal model. Offered cores/RAM/GPUs are only known once that model loads the platform context; checking them earlier means moving that fetch off the view-owned model. |
| NR-P3-163 | S3 | `WorkflowStore.swift` | Force unwraps gone. keep/removeFile failures are not silent: recorded() logs them in the change log; telling the sync would need RecordCollection.keep/remove to throw, across every collection. Attribution keys come from the file names, so case does not differ in practice. |
| NR-P3-167 | S3 | `AppEventHub.swift` | The journal is listed before any await, and url(of:) reads only files named for the session. Left: applyRetention on close still decodes every file on the actor (it needs their dates and sizes). |
| NR-P3-187 | S3 | `AddonTools.swift` | AppState uses AddonTools.notebook; all is a let. The tool list stays in the app: the add-on manifest names no tools (plan 30 G). |
| NR-P3-193 | S3 | `SessionApprovals.swift` | warned is cleared when a session ends and endAll saves once. kept and relays stay: a relay keeps its session after an end or a decline by design (class comment), and they are bounded by the relays launched. |
| NR-P3-199 | S3 | `CaptureViewTool.swift` | Windows are pictured concurrently and composited off the main actor. patience/windowServer stay static test hooks, restored by their test. |
| NR-P4-220 | S3 | `FileBrowserPanel.swift` | Grant button disabled while granting and the plural uses inflection. The store is still injected in the panel's .task: it is the only first caller of loadDirectory. |
| NR-P4-224 | S3 | `ResearchFiles.swift` | Cleanup and bookmark failures are logged; ProposalApplyError stays because the appliers depend on it, and nothing was injected. |
| NR-P4-225 | S3 | `ResearchModel.swift` | File opening and re-granting moved to ResearchModel+Opening.swift; no injected opener service. |
| NR-P4-226 | S3 | `DownloadedFilesView.swift` | Not changed: an architecture point with no defect; the export wiring could move into a coordinator. |
| NR-P4-233 | S3 | `StorageBrowserModel.swift` | The duplicate size helper is gone. Transfer code stays macOS-only (iOS has its own files screen). |
| NR-P4-234 | S3 | `SyncConflictTools.swift` | The kind list in the tool description is complete. The MCP files still read two view statics for wording and there are three stateless service instances; moving the wording is a refactor across files outside the batch. |
| NR-P4-236 | S3 | `StorageSettingsTab.swift` | Titles, the paused line and conflict words moved to Models/SyncWords.swift; the raw kind id strings are left. |
| NR-P4-240 | S3 | `AppState+CutoutTools.swift` | noteLive used. self == nil is unreachable (AppState lives as long as the app), so the closures' signatures are left. |
| NR-P4-253 | S3 | `DownloadProgressView.swift` | No 'Zero KB' before bytes are counted; the unused cancelled state stays. |
| NR-P4-300 | S3 | `SearchSpectrumButton.swift` | A cancelled search of the files is not taken as "none", and the unreachable branch is gone. Telling an unreadable header from a non-spectrum needs a new FITSContent case in VerbinalKit, used by the viewers and routing; not done. |
| NR-P4-317 | S3 | `AppState+ResearchTools.swift` | The list's file checks now run off the main actor. No race: ISO8601DateFormatter is thread-safe. original(of:) scans only for a mistyped legacy ID, so no index added. |
| NR-P4-319 | S3 | `ObservationNoteStore.swift` | The @MainActor facade is by design (class doc); the coders are now reused. |
| NR-P4-328 | S3 | `CutoutTools.swift` | redundant apply forwarders removed; one shared timeout/error wrapper. Ack encoding left per applier |
| NR-P4-331 | S3 | `ADQLBuilder.swift` | The keys agree today and a test now holds every form field to its clause; typed keys were not introduced. |
| NR-P4-332 | S3 | `MiscBuilder.swift` | Clock is injectable; the formatter stays private (single user; SharedFormatters was being edited by another batch). |
| NR-P4-338 | S3 | `SearchFormSnapshot.swift` | The drift it caused (cutout boxes) is fixed and tested. Folding the 28 fields into one struct would change @Observable granularity and every binding and tool; left for a decision. |
| NR-P4-343 | S3 | `DataTrainView.swift` | The view now reads the model's own mapping (currentSelections) instead of a second switch. A column enum tying SearchConstants, the model and the form state is not made: the two mappings left sit side by side in DataTrainModel. |
| NR-P4-344 | S3 | `RecentSearchesView.swift` | Header, name/rename row and card box are shared (SidePanelParts.swift). The two list bodies (save button; filter field) stay apart. |
| NR-P4-358 | S3 | `MoveToPlan.swift` | active is read once in buttonTitle and warnings; rows are still computed per access |
| NR-P4-367 | S3 | `ArchiveObservationStore.swift` | Timestamp is made before the write. No pruning: plan 19 R1 keeps the archive's answers so a record is asked once; a retention limit is a new decision. |
| NR-P4-368 | S3 | `ClientExporter.swift` | Delimiter hoisted, cells read by column index, bytes appended directly. Not streamed: the rows are already in memory and bounded by MAXREC. |
| NR-P4-369 | S3 | `ColumnVisibilityStore.swift` | Comment no longer says atomically. One dictionary key per store would need a migration of the stored preferences. |
| NR-P4-375 | S3 | `ADQLTextEditor.swift` | macOS underlines only when text or problems change. The iOS branch is not reachable: the iOS target excludes Search/** (project.yml). |
| NR-P4-378 | S3 | `ObservationDetailSections.swift` | allSatisfy replaces the flatMap. The Double-String-Double pass to the formatters stays: it is lossless, costs a few conversions per card, and their API is String in. |
| NR-P4-379 | S3 | `RecentSearchesView.swift` | Filtered once per body. VStack kept: a lazy stack leaves entries below the fold out of the accessibility tree that list_ui_targets reads. |
| NR-P4-380 | S3 | `SearchResultsView.swift` | Cells get the computed columns, so the context menu no longer filters again. An Equatable row subview is left: LazyVStack builds only visible rows, and an Equatable row over an observable model and closures risks stale cells without a screen check. |
| NR-P4-389 | S3 | `GetDataLinksTool.swift` | Stale doc comments fixed. Tuple typealiases kept: tests build them; named structs would change no behaviour. |
| NR-P5-138 | S3 | `FITSViewerControlTools.swift` | zoom and lo<hi were already refused. Cuts are pixel values, not 0-1 (FITSRenderEngine), so the range was not enforced; the false 0-1 bounds and wording in set_fits_view/get_fits_view are corrected. An empty call stays a no-op. |
| NR-P5-159 | S3 | `Mark.swift` | Newline-only text and negative channels refused. An extent on a text mark is not refused (stored marks would stop accepting edits); changing a kind to text drops it. |
| NR-P5-162 | S3 | `MarkExport.swift` | Ten figures now (the DS9 test expected the rounded value and was made exact). Frame stays fk5: milliarcsecond difference, not worth changing the output. |
| NR-P5-164 | S3 | `MarkStore.swift` | keep/removeSet drop a dangling selection; add refuses a taken id (editor and undo give a new one). keep() does not filter synced marks: dropping them here would then be synced back and lose them. |
| NR-P5-182 | S3 | `SpecSourceFacts.swift` | A said value the menu does not list (a made unit from set_spectrum_facts) is now its own item, and the as-read facts are computed once. The try? stays: every menu value is one `changing` accepts, so it cannot throw from here. |
| NR-P5-195 | S3 | `ExportSpectrumTool.swift` | A data export's text is now made off the main actor. The atomic write and ChangeLog stay on main (toDownloads is MainActor); figures need the renderer on main; the second range() call is trivial. |
| NR-P5-202 | S3 | `FITSViewerParityTools.swift` | Same decoding and error words; the tools were not moved onto LiveViewTool (a refactor with no behaviour change). |
| NR-P5-210 | S3 | `Cube.metal` | The redundant loop bound is now steps+1. Opacity stays linear: Beer-Lambert would change how every existing volume looks. |
| NR-P5-212 | S3 | `CubeVolumeRenderer.swift` | Force unwraps gone (arrays passed directly). Textures are still made anew on change: replace() on one the GPU may still be sampling is a race; transfer points are validated finite; the two small vertex arrays per drawn frame are negligible, and frames are now drawn on demand. |
| NR-P5-213 | S3 | `CubeViewerModel.swift` | The orbit loop runs only in volume mode and sleeps out the idle wait; hidden tabs neither advance playback nor orbit (state kept). Still a sleep loop, not the display link. |
| NR-P5-217 | S3 | `FITSExportView.swift` | Opening the sheet draws the preview once; a style change still rebuilds the figure. |
| NR-P5-223 | S3 | `SpecLineOverlay.swift` | Duplicate lines are found by a Set. nearest(to:) stays linear: the lists hold about a hundred lines in all. |
| NR-P6-160 | S3 | `ImagePackageTools.swift` | describe_image leaves `os` out when unknown; search_packages before sign-in is authRequired. The argument stays `imageID`: tool arguments are not renamed. |
| NR-P6-162 | S3 | `ImageDiscoveryCoordinator.swift` | Split into +Cache, +Launch and DiscoveryBroadcast; main file 1194 → under 600 and off the guardrail list. VOSpaceBrowserService.discard kept: it removes the download's own folder. |
| NR-P6-165 | S3 | `AnalysisRunRemoval.swift` | Deletion now goes through projects.remote, not a VOSpaceBrowserService of its own. The place strings and per-node change-log entries stay: the strings are a Codable proposal payload, the entries are what storage removals record. |
| NR-P6-187 | S3 | `RegistryImageTools.swift` | try replaces the swallowed encode. .rejected left as backendError: authRequired carries no words and means the CADC sign-in, while the registry message says to use the Harbor CLI secret. An empty query is already refused as invalidArgument. |
| NR-P6-255 | S3 | `RemoteComputeView.swift` | sessionChanges now drives .task(id:). The button Tasks are one-shot actions the person asked for and are meant to finish if the view goes. |
| NR-P6-271 | S3 | `JSONManifestStore.swift` | allPackages() is memoised until the cache changes. prettyPrinted kept (the sheet reveals the file to the person) and hydration stays on the actor. |
| NR-P6-288 | S3 | `CanfarEngine+Session.swift` | The temp file is written off the main actor and an unreadable image size is refused. ECSV text is still built on the main actor. |
| NR-P6-298 | S3 | `ComputeImageHistory.swift` | Loaded history is normalised through record. The write of five entries stays on the main actor. |
| NR-P7-134 | S3 | `iOSChannelScrubber.swift` | Haptics are off while playing. The thumb stays centred on its channel, so at the ends it overhangs by up to 13 pt into the padding: insetting it would misalign it with the waveform and the drag. |
| NR-P7-149 | S3 | `iOSLockedPlace.swift` | The picture is kept per contrast and drawn with the resolved grey. systemGray does not differ between light and dark, and iOS has one screen scale. |
| NR-P7-167 | S3 | `ExportOptions.plist` | method is app-store-connect in both root plists (xcodebuild -help lists app-store as deprecated) and ExportOptions.plist says which flow uses which file. No plist deleted (the owner may export by hand); teamID must be literal there. scripts/mas-export-options.plist belongs to P7-B07. |
| NR-P7-171 | S3 | `iOSFITSCanvas.swift` | The iOS overlay now interpolates like the iOS picture. Sharing one FITSBlinkOverlay view with FITSImageView (Mac, outside this batch) is left: a new file in Verbinal/FITSViewer taking image, size, canvas, viewport, transform, opacity. |
| NR-P7-179 | S3 | `ComputeRunItems.swift` | parseDate replaced by SharedFormatters.isoDate (added to VerbinalIOSTests sources); dedup uses a Set. The regex is still compiled per call: the per-render call is memoised by NR-P7-180 in the view (P7-B02). |
| NR-P7-184 | S3 | `DeviceFiles.swift` | Sizes and dates are prefetched. has(_:) still lists Kept (a handful of files, at most 8 recent rows); an index is not worth state. |
| NR-P7-188 | S3 | `SessionTimes.swift` | Parsing goes through SharedFormatters.isoDate, trimmed. DateComponentsFormatter stays per call: cheap, and another style would change the words. |
| NR-P7-189 | S3 | `iOSSessionRow.swift` | The parsed end date is formatted directly. The status badge stays outside the minute timeline: it is redrawn at each poll. |
| NR-P7-200 | S3 | `ci.yml` | Simulator is now the newest runtime >=17 that is not newer than the selected Xcode's SDK (the image carries later runtimes), with pipefail; the iOS-shared kit classes missing from the list are added and the list is a bash array. Running the whole kit target on iOS by guarding Mac-only tests was not done (plan 47 keeps MCP/agents/cutouts out; ~90 files). |
| NR-P8-228 | S3 | `AnalysisCodeTests.swift` | Project creation and the fixture run are now one helper (Helpers/FixtureProject). The tool test keeps a real AppState: analysisCodeAnswer is its method, and a test run has its own Keychain service and folders. |
| NR-P8-252 | S3 | `SpecViewerToolsTests.swift` | The unnamed refusal now asserts it names the source. The FileOrigins entry stays: in a test host shared is in memory only and the key is a path under the test's own UUID folder; a removal API for tests only is not worth adding. |
| NR-P8-261 | S3 | `AgentConnectionRosterEventsTests.swift` | A matched frame is now taken, so it cannot be returned twice. The 5 ms bounded poll stays: it cannot hang and costs nothing measurable. |
| NR-P8-270 | S3 | `EndpointRegistryServiceTests.swift` | Each test now has defaults of its own. The global MockURLProtocol handler stays: tests run serially per process and tearDown clears it. |
| NR-P8-280 | S3 | `ObservationSourceTests.swift` | The FITS caption is read with origins of its own. CubeViewerModel.figureMetadata takes none; a random temporary file has no origin there. |
| NR-P8-302 | S3 | `AnalysisParityGuardrailTests.swift` | Temporary folders are XCTestCase.temporaryFolder and tool calls go through RoutedCall. The CSV writers differ in content test by test and stay where they are. |
| NR-P8-309 | S3 | `ImageManifestV3Tests.swift` | Renamed the stale V3 test; the encode-and-parse round trip is one helper (ManifestParserTests.encodedAndParsed) for two files. The literal version pins stay: they are a deliberate catch on a schema bump. |
| NR-P8-315 | S3 | `SearchFormSnapshotTests.swift` | searchRadius added and try! replaced. The other two round-trip tests are kept: tests are not deleted to tidy. |
| NR-P8-319 | S3 | `SpecProjectMembershipTests.swift` | Tool calls, the three-point file and the save polls are shared/bounded. The DownloadedObservation records stay where each test reads them: they differ in what they keep. |
| NR-P8-339 | S3 | `AppSourcesTests.swift` | The settle loop is the shared waitUntil and after stop() it waits only the 30 ms (it ran out 100 loops for a fifth move that never comes). The sync duration keeps its real 50 ms sleep: a lower bound a slow Mac cannot break, and no clock is injected for it. |
| NR-P8-342 | S3 | `FindabilityOracleTests.swift` | Parity table read and regex compiled once. The walker is the oracle's law and is not pruned. |
| NR-P8-343 | S3 | `HalfScreenLayoutTests.swift` | One accepted-Terms view per loop instead of two defaults suites a screen; views(_:in:) moved to LaidOut. The settle waits stay: LaidOut.window's comment gives why (a pane read while it scales in is cut). |
| NR-P8-344 | S3 | `AXReadable.swift` | The probe window drops its content view on close. The 150 ms stays: AXElementSource.readable answers true for an empty window list (unanswered([]) is false), so an early read before the probe registers would not skip on a locked screen. |
| NR-P8-347 | S3 | `ScreenOracleTests.swift` | Calibrations added for 'panes wider than their room' and 'past its pane'. The settle times stay: they wait out screen transitions and AX settling in an oracle harness shared with other tests. |
| NR-P8-349 | S3 | `SyncOracleTests.swift` | Each played history's folder is removed as soon as it has played. descendantsOrSelf is the oracle's model: needs-lead (invert replaced/mayHaveReplaced once and walk forward, proved by the calibrations). The cases replayed per law are by design. |
| NR-P8-355 | S3 | `SocketTransportTests.swift` | Stale comment replaced by a test that starting with no socket throws io(ENOENT). The EOF test that resembles the stdio one is kept: it covers the socket descriptor path. |
| NR-P8-377 | S3 | `AnalysisViewTwinsTests.swift` | The dead reset line is gone. The FileOrigins entry stays: a test host keeps it in memory only, keyed by a path no other test has, and there is no removal API to add only for this. |
| NR-P8-379 | S3 | `AppSourcesOracleTests.swift` | The oracle's model is left as it is (E5 names the catalogue as the list; changing a model is the person's). The words are pinned in AgentEventsGuardrailTests, so a dropped status now fails. |
| NR-P8-414 | S3 | `FindabilityOracleTests.swift` | Removed the print. A bare AppState in a test host uses the run's own Application Support, so the person's stores are not read; no factory added. |
| NR-P8-445 | S3 | `SearchResultsModelTests.swift` | The force unwrap is XCTUnwrap. A saved query's Load is an inline view closure (SearchRootView.swift:119), so there is no model action to call without a product change; the property test stays. |
| NR-P8-451 | S3 | `SettingsReadTests.swift` | The 30 ms sleep is a bounded wait until each section shows its own stable ids, alike in every round and unlike the others, so a section that never renders fails. The banner test keeps its inline copy: the production banners need a failing registry and compute run to show, and the test is about the shape that crashed accessibility. Built, but not run: the screen was locked and the test skipped. |
| NR-P8-465 | S3 | `SyncAttributionOracleTests.swift` | The world's SavedQueryStore now has its own ChangeLog and its file is removed with the world. F1/F2/F3 each playing its own seeded histories is how the oracle is made (a law, its seed): left. |
| NR-P1-408 | S4 | `MCPMessages.swift` | CallToolParams is Equatable. description stays required: the only lists decoded are Verbinal's own, and AIToolDefinition always has a description. |
| NR-P1-409 | S4 | `AgentSessionRecorder.swift` | Recorder comment no longer says 'four calls'. isOpen is not renamed: its use-counting is documented on the protocol beside the non-counting isAllowed (plan 96 E6), and a rename touches app code and oracle test worlds. |
| NR-P1-420 | S4 | `AliasedTool.swift` | The doubled sentence is gone (a description that starts 'Alias of ' is kept as given). The inner tool's description is not copied into the alias: it names the primary tool, and copying would grow tools/list (plan 91). |
| NR-P2-334 | S4 | `SessionLaunchModel+ExternalImages.swift` | Header comment corrected; the two four-line apply() setters stay apart (different models). isTerminalStatus was already removed. |
| NR-P2-358 | S4 | `LandingView.swift` | Stale comments fixed and the one-line wrapper removed. The iOS branches are left: the file is compiled out of iOS by project.yml:192, so they are inert; trustBadge stays private since only this file draws it. |
| NR-P3-214 | S4 | `WorkflowTools.swift` | try replaces try?, and the now-redundant apply wrapper is gone. The two keyed containers on one encoder are allowed by Codable (same keyed storage), so left. |
| NR-P4-390 | S4 | `ResearchReadTools.swift` | delete_downloaded_observation trims its id and documents a full UUID. No argument renamed (tool arguments are fixed) |
| NR-P4-393 | S4 | `VOSpaceBrowserService.swift` | The wrong comment is corrected; the service stays an actor (no gain in changing it). |
| NR-P5-231 | S4 | `FITSViewerModel+Coordinates.swift` | Crosshair methods moved to +Crosshair, headers corrected, imageSize reused; openWithPicker and scanPixelRange stay where they are. |
| NR-P5-243 | S4 | `SpecViewerTools.swift` | smooth enum built from SpectrumSmoothing.offered (same bytes). `more` keeps its trailing-comma convention, which its doc comment states: the only caller is one constant. |
| NR-P5-246 | S4 | `FindSpectrumFilesTool.swift` | Duplicate id no longer asked twice. Up to 8 main-actor hops left beside network reads; batching would change the tool's injected closure. |
| NR-P5-258 | S4 | `SpecItemViews.swift` | axisTitle and spectralName pass-throughs removed; $model used. The .map { $0 } stays: it makes the Array that `?? []` needs. |
| NR-P6-341 | S4 | `GetReadySheet.swift` | Get Ready uses analysisImageNow. The .failed arm stays: the switch over Phase must be exhaustive. |
| NR-P7-208 | S4 | `PortalAttention.swift` | The two failed checks are one function. SessionLife stays in Models/Session.swift, which the iOS test bundle does not compile; "terminating" is left out of stuck-pending on purpose. |
| NR-P7-209 | S4 | `ExpiryReminderScheduler.swift` | The notification title reads ExpiryReminderPlan.lead. The menu footer says "thirty minutes" in words and is left: rewording it is not worth a new string. |
| NR-P8-519 | S4 | `AnalysisPythonTests.swift` | Added nan, inf and -inf literals (backslash and newline were already covered in testNothingInARunsRecordRunsAsCode). The observation test stays: it is what an analysis is told, and moving it changes no coverage. |
| NR-P8-533 | S4 | `GetPreviewImageToolTests.swift` | Another batch added AIToolContext.test() (Helpers/TestContext.swift); it is used by the suites of this batch. RoutedCall keeps its own (client id "t"); two older private fake() copies and other batches' files are untouched. |
| NR-P8-565 | S4 | `SpectrumShapesNotReadTests.swift` | The stale doc comment is rewritten. The overlapping VRAD check and small builders are kept (no test deleted for tidiness); shapeNotRead on an unreadable pair is already tested by SeparateImagesAndCubeReaderTests.testAFibreWithNoBlazeOrNoWavelengthsIsAsItCanBe. |
| NR-P8-572 | S4 | `CodeQualityGuardrailTests.swift` | A last line without a newline is now counted. CoreGlyphs stays a failure rather than an XCTSkip: a skip would silently drop the release check. |
| NR-P8-580 | S4 | `FileBrowserModelTests.swift` | Size compared with the app formatter and into/up covered. The two clean-load tests are kept (no test deleted). |

## Kept as decided (73)

| Finding | Severity | File | Outcome |
|---|---|---|---|
| NR-P1-060 | S2 | `ApplierTimeout.swift` | The task group waits for work that ignores cancellation, and must: a non-joining deadline would report an apply failed while it still runs, and a retry would apply it twice (O2 G3). The call itself is bounded by the router's hard deadline. Said in the doc comment. The UInt64/Int trap is unreachable: every caller passes a positive constant. |
| NR-P1-097 | S2 | `FITSContent.swift` | FITSContent.of(source:) documents "Nothing when its headers cannot be read" (FITSContent.swift) and PlaneSpectra.find "nil when it cannot be read"; a throwing variant would need its callers to surface errors. |
| NR-P1-149 | S2 | `AnalysisParameter.swift` | The server takes null whatever the schema says, and the description says null leaves it out. A list of types would be the only one in the tool list, and some MCP clients refuse it, and with it every tool. |
| NR-P2-070 | S2 | `AuthLifecycleController.swift` | A renewal just made counts for the 401s that follow it (renew(from:) comment); the existing RenewalTests expects one sign-in for a service that refuses a fresh token. |
| NR-P2-076 | S2 | `SessionLaunchModel+GPU.swift` | 'One is what the Standard tab asks for, offered wherever any is' (SessionLaunchModel+GPU.swift, relaunchGPUs doc; plan 42: Standard one or none). A negative recorded count is not produced by any writer. |
| NR-P2-090 | S2 | `ContentView.swift` | docs/plans/56-figure-source-and-opening.md:11: CSV and ECSV files in the Storage and file browsers open in their apps; a text file is not taken for a spectrum by extension alone. |
| NR-P2-120 | S2 | `MCPDiagnosticsModel.swift` | sidecarCheck's comment records the time-boxed probe (group container I/O can stall); the read is non-blocking and unix connects return at once. An async runAll would change its many synchronous callers and tests. |
| NR-P2-141 | S2 | `PlatformHelpers.swift` | The return value is the contract ('a copy is never claimed that did not happen'); reading back what this app just wrote shows no paste prompt. |
| NR-P5-037 | S2 | `FITSTabHostModel.swift` | Windows parity (CanfarDesktop OnBlinkTick: 50/max(IntervalMs,100)) and a test pin the step; only the wrong comment is fixed. |
| NR-P5-110 | S2 | `FITSTableContentView.swift` | The plot view has no state of its own, so its body runs only when the spectrum or title changes; no cache added. |
| NR-P7-048 | S2 | `iOSDeviceFilesView.swift` | Plan 48: "Swipe: Delete. A swipe is itself the confirmation ... no second question for a single file." |
| NR-P7-050 | S2 | `iOSStorageFolderView.swift` | Plan 48 gives Open and Your Storage one folder list, differing only in row actions; the filter is visible in the toolbar. A separate default for Your Storage is the owner's choice. |
| NR-P8-165 | S2 | `HalfScreenLayoutTests.swift` | Plan 89 (the person's decision): each of these tests begins with expectOlderMacOSControls on macOS 14-15, to be removed by plan 89 step 5. Narrowing it needs macOS 15 to see which assertions fail there. |
| NR-P1-249 | S3 | `RelayWatches.swift` | RelayWatches doc: kept alive by its owner, stops when released. The only owner (MCPStdioBridge) holds them for the process lifetime and no closure captures the watch's owner. |
| NR-P1-250 | S3 | `OracleLaw.swift` | Same id and statement is the same law run again (ReplayTests.testTwoLawsInOneFileCannotShareAnId asserts nil); the replay line names the test method. Tests already inject their own OracleLawRegistry(). |
| NR-P1-251 | S3 | `Report.swift` | Only VerbinalTests and the kit tests import OracleKit (grep), which is the two commands emitted (docs/oracles.md "Running them", pinned by ReplayTests). No nested XCTestCase classes exist and an XCTestCase always has a module. |
| NR-P1-258 | S3 | `FITSContent.swift` | Routing wants a picture of two axes longer than one (FITSContent.image doc; QA N1 blank 38946x1 picture, FITSFile.isTable comment); isImage answers the other question, whether there are pixels. |
| NR-P1-265 | S3 | `RelayIdentity.swift` | Nothing in production compares identities, and the wire stays whole seconds because an older app's `.iso8601` decoder refuses a fraction and would drop the identity; said in a comment. |
| NR-P1-287 | S3 | `ToolListNotices.swift` | Oracle O6 E2 (EventsOracleTests, 'listening, the person allows a kind of change') owes a notice to a client that listened and never listed; skipping the introduction's baseline broke that law, so it was left. |
| NR-P1-399 | S3 | `APIEndpoints.swift` | acBaseURL is kept and resolved from ums by plan 53 B3; login/whoami/users are gms capabilities (B1). The override moves no request; dropping the field is the owner's call. |
| NR-P1-402 | S3 | `SocketSidecar.swift` | The /tmp path is a last resort unreachable in the app (the group container or sandbox tmp path fits), and the sandbox refuses a bind there (comment in suggestedSocketPath); stop and restart clear and write the sidecar in sequence on the main actor, and start() removes a leftover socket file. |
| NR-P1-405 | S3 | `MCPBridgeService+Services.swift` | `nil lets every call through` is the documented seam (MCPBridgeService+Services.swift, plan 25) used by the kit tests; the app's one constructor passes gate: (AgentsService.swift:618). Note for the lead: AgentsService.sessionGate is an optional var set by AppState+AgentSessions.swift:19, so requiring the argument would not close that. |
| NR-P2-150 | S3 | `FileOrigins.swift` | The two closures are set once where the app is composed (ResearchModel.init) and are what tests replace; the type reference inside one module is no cycle; storageIdentity is only ever given a file's path, never an empty one. |
| NR-P2-152 | S3 | `ResultDestination.swift` | The test-host check is the recorded seam (ResultDestination.swift: 'A test host keeps its own, in memory'); send and sent each have one owner (StorageSyncModel, ResearchModel), and tests build their own instance with persistence nil. |
| NR-P2-153 | S3 | `UnderTheGate.swift` | UnderTheGate's comment records it: applied only while gated, so the screens beneath are made anew once on accept (accessibilityHidden(false) changes how SwiftUI exposes the content). |
| NR-P2-161 | S3 | `DashboardModels.swift` | DashboardModels is the factory that wires the models together (its doc comment); moving the registration to two hosts changes nothing about which wins. |
| NR-P2-162 | S3 | `SessionLaunchModel+GPU.swift` | knowsTheOffer's comment: nothing is judged before the context has loaded, which is when core options exist. |
| NR-P2-164 | S3 | `HeadlessLaunchTabView.swift` | The offer matters only while the tab shows and can launch: onAppear sets it then, and assistants launch through HeadlessLaunches, not this model. |
| NR-P2-172 | S3 | `NetworkPathMonitor.swift` | The first report is a change from unknown; ContentView:231 -> networkPathDidChange uses it to resume a sign-in parked before the monitor had reported. |
| NR-P2-175 | S3 | `OpensAtTop.swift` | The anchor's purpose is to open the form at its top each time it comes into a window; a one-shot would stop that when a tab is shown again. |
| NR-P2-233 | S3 | `LandingView.swift` | A window never gives a non-finite width. Tiles flush within a few points above a boundary is flex-wrap of full-size tiles (plan 84 D4, columnCount's comment, LandingLayoutTests); a margin would move the breakpoints. |
| NR-P2-249 | S3 | `AIComputeSettingsService.swift` | The sibling service's header records the trade-off (Keychain on the main thread, sub-millisecond for these items). hasSecret and registryCredentials() are synchronous by contract (the run_code launch closure); changing that spans both services, iOS and AppState. |
| NR-P2-273 | S3 | `AppState+ViewerRouting.swift` | docs/plans/56 line 8: open_local_file routes FITS and cubes as before; open_spectrum opens Spec Viewer. |
| NR-P2-286 | S3 | `FileOrigins.swift` | identity() must answer at once, so the small map is read at init; it is pruned at each launch (documented on init) and DiskPersistence.write already logs its failures. A background writer would add ordering risk. |
| NR-P2-287 | S3 | `AgentActivityStore.swift` | AgentActivityStore.append's comment records synchronous persistence; 200 small entries, and a background or debounced write would risk order and loss at quit. |
| NR-P2-289 | S3 | `SessionService.swift` | Apps are stopped one by one before the desktop, each confirmed and recorded on its own (SessionDeleteTests asserts the order). The one extra listing on a click is for the app's name in the change log; passing it would change the SessionEnding protocol and its doubles. |
| NR-P3-174 | S3 | `UIPresentations.swift` | The panel waits for the person by design (runModal's doc, plan 30 T2); every async caller is the person's own button task, which nothing cancels. close_ui cancels it on purpose. |
| NR-P3-198 | S3 | `AssistantMade.swift` | The keys are ids never reused (session ids, record UUIDs), so a stale entry grants nothing; bulk removals are everythingAtOnce, never resolved from these keys (ChangeKindResolver guard). File is owned by oracle O2; unchanged. |
| NR-P4-260 | S3 | `ObservationBuilder.swift` | ADQL LIKE has no ESCAPE; pass-through only widens (comment added). |
| NR-P4-306 | S3 | `OpenVOSpaceFileTool.swift` | SpecEntryPointsTests.testAnAssistantsStorageOpenSaysWhichViewer requires a table without viewer to be refused. The tool and schema descriptions now say so. |
| NR-P4-321 | S3 | `RecentSearchStore.swift` | At most 100 small entries, written atomically on change like every DiskPersistence store (SavedQueryStore too); a background queue would add ordering and lost-write risks for sub-millisecond work. |
| NR-P4-324 | S3 | `SearchSpectrumButton.swift` | Pressing the button asks to keep the file and open it (SearchSpectrumButton doc comment, plan 55 tier 1.5); closing the sheet should not undo that. |
| NR-P4-382 | S3 | `VOSpaceBrowserService.swift` | Comment in upload(): files up to 32 MB are PUT from memory because upload(fromFile:) on a sandbox-invisible URL made 0-byte nodes, so there is no progress. |
| NR-P4-385 | S3 | `SyncItem.swift` | Only encoder setup cost; caching content would add state to a value type with no measured need. |
| NR-P6-166 | S3 | `AnalysisSetup.swift` | The person cannot reach it: Run is disabled with its own localized sentence when no project is open (AnalysisInspector+Suggestions.swift:184). The text is for the tool caller (AnalysisSetup.swift noProjectSaid doc comment, plan 67 D3). |
| NR-P6-167 | S3 | `AnalysisWarnings.swift` | The words must be String(localized:) in the app target, keyed by analysis and code (AnalysisWarnings.swift doc comment, plan 55); a table move is a refactor with no defect behind it. |
| NR-P6-192 | S3 | `AnalysisExportView.swift` | A run without series still has a figure worth saving: the plate carries what made it and every value found (plan 55 2.9.3b). 'Nothing to draw.' is for a render that fails. |
| NR-P6-249 | S3 | `AnalysisCode.swift` | AnalysisPackage: 'Made from the bundle each time, so it can never drift'; the package is a few dozen small files, read once per Show Code. |
| NR-P6-270 | S3 | `CanfarImagesView.swift` | Rows are eager so list_ui_targets and select_ui reach every entry (AGENTS.md: 'names everything on screen, and the entries of every list'; pointableItem is an accessibility element, which a LazyVStack does not make offscreen). |
| NR-P6-282 | S3 | `AnalysisFigure.swift` | The chart views take values only, so SwiftUI runs their bodies when a run or style changes, not per keystroke; decimating would change what is drawn. |
| NR-P6-291 | S3 | `SpecProjectSession+Membership.swift` | projectSnapshot is what gives a not-yet-saved source its id; its side effects are idempotent, and a second lookup path would duplicate it. Only the url lookup now uses openFiles. |
| NR-P7-121 | S3 | `.xcode-version` | CONTRIBUTING.md:33-35: .xcode-version names the development Xcode and CI uses the image default on purpose (older compiler check); project.yml's xcodeVersion is XcodeGen's project format/minimum (README: Xcode 16 or newer). 26.6 may be stale (27.3 is installed): the owner's call. |
| NR-P7-130 | S3 | `ComputeRunHistory.swift` | Each file is best-effort ("nil when it is missing or not whole yet"): one unreadable file must not fail the other 24; expired auth still fails at the folder listing, and a run page re-reads its own result. A decoder per file costs nothing measurable. |
| NR-P7-168 | S3 | `Verbinal.entitlements` | The literals match the code that uses the groups (SocketSidecar.swift:36-43 appGroupID, AppState.swift:278 keychain group). Changing only the entitlements would make them disagree on another team and changes nothing on this one. |
| NR-P7-173 | S3 | `FilesRules.swift` | Plan 48 F2: the New Folder name is checked for slash and dots; the storage client refuses the rest with a message naming why, which a disabled Create button could not give. |
| NR-P7-183 | S3 | `iOSFITSCanvas.swift` | Three projections of one point are microseconds; an image centred exactly on the pole has no North direction, so no compass is right there. |
| NR-P8-233 | S3 | `AnalysisCatalogTests.swift` | The write is an opt-in generator behind VERBINAL_WRITE_MANUAL=1, documented on the test (plan 59); without it the test is read-only and fails on any difference. A separate script or plugin target would be a new tool. |
| NR-P8-336 | S3 | `test_radial_velocity.py` | these five are plan 59 1.4's calibration and already run only where the science is (compute image); 80 trials is what the 20% tolerance rests on. An opt-in switch would skip them. |
| NR-P8-345 | S3 | `LaidOut.swift` | LaidOut.window's fixed spin is the settle for screen transitions its doc comment describes; polling for 'unchanged' could read before an animation starts. expectOlderMacOSControls is plan 89's decision. |
| NR-P8-346 | S3 | `ProjectSaveOracleTests.swift` | ProjectSaveOracleTests is oracle O3 (docs/oracles.md): the real debounce against real time is what its histories drive. A virtual clock needs a seam in SpecProjectSession, which the oracle owns, and would change the harness; not harness hygiene. |
| NR-P8-479 | S3 | `WorkflowFormatTests.swift` | AppState() is what composes the tool table the guardrail checks; a lighter source would be a second list of tools. |
| NR-P1-411 | S4 | `Observers.swift` | Observers.observe is documented to run until stopObserving; AppEventHub's observers live as long as the app. Dropping @discardableResult only adds `_ =` at app call sites. |
| NR-P1-412 | S4 | `AnalysisCaution.swift` | AnalysisCatalog.problems deliberately refuses a caution with no wording ('A caution it cannot say would reach the person as a code', plan 59 M2); a wording entry is data with French, not a switch. A generic fallback would ship untranslated sentences. |
| NR-P2-319 | S4 | `ContainerImage.swift` | Identity by id is what keeps a picker selection made from an id alone (types empty) matching the catalogue's entry; the reason is now written on ParsedImage. |
| NR-P2-331 | S4 | `EndpointRegistryService.swift` | A few KB written at most a few times a day, as the init's recorded choice to read it synchronously; moving it away adds a suspension between persist and publish. |
| NR-P2-337 | S4 | `FlowLayout.swift` | LayoutSubview already caches sizeThatFits per proposal and Apple advises a Layout cache only when profiling asks; a second cache risks stale sizes in oracle-held (O4) code. |
| NR-P4-405 | S4 | `CutoutIssueText.swift` | The kit's message is the English an assistant is told (its doc comment); the app's catalogue needs the literals in the app (String(localized:)). A locale-forced LocalizedStringResource would not give either. The compiler holds the two switches together. |
| NR-P4-406 | S4 | `ADQLValidator.swift` | Two audiences: English reason for agents, localized text for the person; the switch is compiler-exhaustive. " and " joins English only; quote marks are localization typography. |
| NR-P4-414 | S4 | `SavedQueriesView.swift` | list_ui_targets names the entries of every list (AGENTS.md); a LazyVStack would not have the off-screen ones in the accessibility tree. The eager cost is small cards. |
| NR-P7-204 | S4 | `iOSPortalView.swift` | project.yml: VerbinalIOSTests compiles iOS/Portal/Models without Models/Session.swift, so a Session extension there would not build in the tests. |
| NR-P7-221 | S4 | `iOSMenuSheet.swift` | iOSMenuSheet.label(_:) is the exhaustive table of every entry's name and symbol (its doc comment); Sign Out is a text-only destructive row on purpose. |
| NR-P8-522 | S4 | `FlowLayoutOracleTests.swift` | The +e makes the requirement stricter than the code and the law passes; dropping it would loosen an oracle. |
| NR-P8-561 | S4 | `CubeAccuracyTests.swift` | Real but harmless overlap; kept, since tests are not deleted to be tidy (it also holds the grayscale ends ColormapTests does not). |

## Already right (116)

| Finding | Severity | File | Outcome |
|---|---|---|---|
| NR-P2-012 | S1 | `StateMachine.swift` | until is an async method of Machine: self is held by the caller for the whole call, so the Machine cannot be released while a continuation waits. |
| NR-P3-004 | S1 | `SessionLogStore.swift` | JSONEncoder, JSONDecoder and DateFormatter are thread-safe and Sendable in the SDK (the static lets compile without nonisolated(unsafe)); none is mutated after set-up. |
| NR-P4-009 | S1 | `SearchResultsControlTools.swift` | The wiring already takes max(0,page), compares before multiplying and clamps maxRows (AppState+SearchResultsTools, tableRows); the router also refuses out-of-range integers. |
| NR-P4-012 | S1 | `VOSpaceReadTools.swift` | The schema's minimum of 1 is enforced before handle runs: AIToolRouter.swift:349, ToolInputSchema.outOfRange. |
| NR-P5-006 | S1 | `MarkStore.swift` | DiskPersistence.readStored sets keepsFile for .unsupported/.unreadable and write() refuses (DiskPersistence.swift), so MarkStore cannot overwrite a newer file. |
| NR-P5-008 | S1 | `FITSFigure.swift` | DownloadsFolder.timestampedURL now removes "/" and NUL (earlier batch); the save panel path is the person's choice. |
| NR-P7-005 | S1 | `FITSVerify.swift` | FITSChecksum.sum pads a short last word with zeros (FITSChecksum.swift), and FITSParser clamps axes, so dataLength is never negative. |
| NR-P8-001 | S1 | `AuthLifecycleControllerTests.swift` | The test host sets the Keychain service to com.codebg.Verbinal.unit-tests (AppState.init), so the person's credentials are not touched; tests run one at a time. |
| NR-P8-003 | S1 | `ResearchFileTransferTests.swift` | Not the person's store: in a test run AppState's ObservationStore uses the app database under AppSupport.directory, which is the run's own temporary folder (AppSupport.swift:21, AppDatabase.swift:40), and the three records are removed by the defer. |
| NR-P1-041 | S2 | `EventsWire.swift` | No occurrence carries `_meta` (EventSubscriptions.wire and HeldStreams.occurrence list their keys), and event data holds no computed non-finite number that EventsWire could be handed from the bridge or parsed frames; the encode cannot fail. |
| NR-P1-067 | S2 | `EventCatalogue.swift` | Cannot happen: types come from the one constant catalogue (AppEventCatalogue) and select() dedups named ones; AppEventsOracleTests' ListEventsToolTests asserts each name once. arguments[name]! iterates the dictionary's own keys. |
| NR-P1-071 | S2 | `ToolTimeout.swift` | Every caller of withToolTimeout/withApplierTimeout passes a positive constant; the router's .infinity ceiling never reaches them (P1-B03 judged NR-P1-060 the same way). |
| NR-P1-114 | S2 | `Gzip.swift` | No production caller passes a limit: mapped/inflated default to maxFileSize, so a cached copy was made under the same limit, the limit is never negative and the '4 GB' text is true. |
| NR-P1-120 | S2 | `APIEndpoints.swift` | nodes becomes storageBaseURL (EndpointRegistryService.swift:214, plan 53), and trailing slashes are dropped where values enter (EndpointSettings.swift:88, EndpointRegistryService.swift:205). |
| NR-P1-184 | S2 | `Spectrum1D+Smoothing.swift` | Gaussian and boxcar values are only ever made from `offered` or init?(id:) (which looks up `offered`): no caller builds another fwhm or width, and the type is not decoded. |
| NR-P1-190 | S2 | `UIHintLayout.swift` | Callers cannot send duplicates or a negative limit: AppState+UIPointerTools removes a repeated element id before showing, UIElementRules drops repeated tags, the store groups hints by window, and no caller passes maxBubbles. |
| NR-P1-199 | S2 | `AgentEventStream.swift` | Waits are bounded (ListEventsTool 0...40, heartbeats at most 120 s), and the actor does not suspend between spawning the deadline and storing the waiter (withCheckedContinuation keeps the isolation), so wake cannot run first; a cancelled entry resumes at once and is covered by testAWaitingReaderWhoseReadIsCancelledIsAnsweredAtOnce. |
| NR-P2-023 | S2 | `FITSDisplayGrid.swift` | index(ofDisplay:) is reached only after contains() (CubeSliceFrame:56) or with a bounds-checked result (FITSViewerModel.sample); clamped() is the continuous [0,w] that mark edges need (CubeMarks, FITSMarkProjection feed it to pixel(), not index()). Display points come from a viewport with zoom >= zoomMin, so finite. |
| NR-P2-026 | S2 | `FileOrigins.swift` | DiskPersistence.write refuses after an unsupported or unreadable read (keepsFile, DiskPersistence.swift readStored/write). |
| NR-P2-032 | S2 | `SharedFormatters.swift` | A literal HH stays 24-hour: en_US gives 19:18 (SharedFormattersTests.testMonthDayShortTimeIsInTheAppsLanguage, and a local script with hours=h12 and the force-12-hour override). The clockTime comment is about the locale's own pattern, not a literal one. The Mac app restarts on a language change. |
| NR-P2-039 | S2 | `SessionContext.swift` | No caller builds GPUOffer(counts:) unsorted: production uses init(options:) (SessionContext.swift, ResourceSelectorView.swift) and .none; the tests pass sorted ranges. |
| NR-P2-072 | S2 | `HeadlessLaunchModel.swift` | Types and negative sizes are stopped by the tool's schema (LaunchFormTools.swift:44-49, ToolInputSchema.outOfRange); unoffered counts by refusal and HeadlessLaunchModel.gpuOffer's didSet. |
| NR-P2-080 | S2 | `SessionListModel.swift` | NetworkClient's 401 interceptor renews (AuthLifecycleController.handleNetworkUnauthorized); the loop ends when the model is released (PollCadence.swift:95-99). |
| NR-P2-084 | S2 | `LaunchFormView.swift` | headlessModel is nil for no caller: only DashboardView makes this form, with DashboardModels.headless (non-optional), and the file is not in the iOS target (project.yml:194). |
| NR-P2-088 | S2 | `ContentView.swift` | Several .sheet modifiers on one view are supported on macOS 14.4: a second waits for the first, none is lost. Unifying would put URL and model payloads into ActiveSheet, whose rawValue and title name hint screens (AppState.swift, UIPointer/AppState+UIScreens.swift:32). |
| NR-P2-092 | S2 | `DashboardView.swift` | Two sheets on one view queue. Both discovery models exist whenever the dashboard does (AppState+SignIn.swift:140-170, DashboardView only when signed in), and the headless model is non-optional in DashboardModels, so neither the empty sheet nor the early return is reachable. |
| NR-P2-108 | S2 | `AgentConnectionRoster.swift` | At quit the reason is nil and process exit closes the sockets, which is what a relay waits on; with a reason the app keeps running. toolsWatch is armed once (AgentsService.toolInputs didSet) and must outlive a server restart; with no connections it does nothing. |
| NR-P2-122 | S2 | `AppState.swift` | No token is set before validateStoredToken, and the handler install is queued in init before ContentView's task. |
| NR-P2-124 | S2 | `SessionListModel.swift` | The loops hold their model weakly and end when it is released (PollCadence.swift:95-99); iOSShell.followSignIn drops the models at sign-out. |
| NR-P3-048 | S2 | `ProposalStripSheet.swift` | The iOS target excludes Verbinal/MCP/** (project.yml:153), so this file never compiles for iOS. |
| NR-P3-049 | S2 | `AXElementSource.swift` | Each later window costs one root read, which is what keeps it listed in the snapshot; `where reading.goesOn()` costs a Bool check per entry, no AX call. A budget below zero counts roots that really were read. |
| NR-P3-067 | S2 | `SessionLogExport.swift` | DateFormatter is thread-safe (macOS 10.9+, Sendable) and never mutated after set-up; name(for:) runs once per export. |
| NR-P3-073 | S2 | `AppState+AgentEvents.swift` | watchForAgentEvents has one caller, connectAgentSessions, run once at launch. |
| NR-P3-077 | S2 | `UIHintPresenter.swift` | The one presenter is AppState's lazy property (AppState.swift:557) and lives as long as the app; its timer and monitors stop when the last hint goes. Only tests make others, and isolated deinit needs Swift 6.2 (CI is 6.1). |
| NR-P4-079 | S2 | `ADQLBuilder.swift` | ObservationBuilder iterates ADQL.observationTextFields and DataTrainBuilder ADQL.dataTrainColumns, so the clause order is fixed whatever the dictionaries do. |
| NR-P4-095 | S2 | `SpatialBuilder.swift` | targetChanged, resolveTargetNow, setSearchCoordinates and loadFromSnapshot (SearchFormModel) set resolution idle when resolver is none: no stale coordinates. |
| NR-P4-110 | S2 | `SearchObservationsTool.swift` | The wired resolveTarget (AppState+SearchArchiveTools) maps every error to a ToolFailureReason via resolveFailure, which composeADQL rethrows: transport and cancellation come out as backendError, not targetNotResolved. The catch-all is reached only by a test closure. |
| NR-P4-120 | S2 | `SearchResult.swift` | No caller passes an alias to rawValue/toggle/set: agent ids are made canonical at SearchResultsControlTools.swift:206-208 (plan 36 1.6), and the views use the columns' own ids. |
| NR-P4-136 | S2 | `SearchResultsView.swift` | project.yml excludes Search/** from the iOS target, so the dead iOS branch never ran. The export was rewritten (232) and there removes the file where there is no save panel. |
| NR-P4-166 | S2 | `CollectionSync.swift` | set(nil,...) is only reached for a value that exists (CollectionKind.swift callers compare against the current value or guard the parent), so no empty parent is made; items come from JSON-persisted stores, which cannot hold what JSONEncoder refuses. |
| NR-P4-196 | S2 | `VOSpaceXMLParser.swift` | Apple documents NSDateFormatter and NSISO8601DateFormatter as thread-safe on the deployment systems, as the comment says; the formatters are never mutated after creation. |
| NR-P5-014 | S2 | `CubeVolumeRenderer.swift` | The only VolumeData is built by CubeModel.ingest with positive dimensions and data.count == nx*ny*nz; pick only samples between the ray's box entry and exit (truncating -1e-6 to 0 is the right voxel) and its camera is now always finite (NR-P5-010). |
| NR-P5-074 | S2 | `SpecItemViews.swift` | The only producer of points (PhotometryTable.swift:169-176) keeps finite flux, finite spectral > 0 and a sigma that is finite and > 0 or nil; a non-finite flux - sigma or negative sigma cannot arrive. A (flux+sigma).isFinite check was added with 076. |
| NR-P5-079 | S2 | `SpecSourceFacts.swift` | SpecSourceFacts.value already reads `Frame(rawValue:)?.said ?? value` (uncommitted change of an earlier batch). |
| NR-P5-085 | S2 | `OverviewBrush.swift` | model.show() clamps every brush range to the whole (SpectrumChartModel.show/clamped); .low/.high are only gripped on a window over 15 pt wide, wider than `least`; draw() guards span > 0 and a GeometryReader width is never negative; span 0 makes value() return the low end. |
| NR-P5-087 | S2 | `SpecPlotToolbar.swift` | SpecMenuChoices.swift (commit 4b3427d2): the file's item is ticked on `display.spectralUnit == nil`, the list's only when a unit was chosen, so one tick. |
| NR-P5-100 | S2 | `AppState+RecordFile.swift` | An earlier batch replaced the main-file path with mainFileURL, which leaves no access open; the named branch resolves a bookmark without starting access too, and readers open their own scope. |
| NR-P5-116 | S2 | `CubeExportView.swift` | DownloadsFolder.timestampedURL passes the whole name through fileName(), which replaces / and NUL, so the headless export cannot leave the folder; the sheet goes through NSSavePanel. |
| NR-P6-034 | S2 | `UserImageStore.swift` | Every add path already strips whitespace: AddRegistryImageTool.plan normalizes, and search results are built from a normalized host and Harbor's names; so no stored id can have it. |
| NR-P6-038 | S2 | `AnalysisExport.swift` | format and scale are refused in ExportAnalysisRunTool.plan (formats per what, 1...4), and the sheet only offers valid ones; no other source of a request. |
| NR-P6-039 | S2 | `AnalysisFigure.swift` | AnalysisEnvelope.problems(for:) refuses unequal x/y and non-finite series before a run is shown or kept (AnalysisRunner), and JSON decoding of run.json refuses NaN/Inf. |
| NR-P7-095 | S2 | `iOSCubeCanvas.swift` | CubeViewerModel.updateCursor, clearCursor and probe drop an older ask's answer (cursorAsk/probeAsk). |
| NR-P7-114 | S2 | `ComputeRunHistory.swift` | iOSShell.followSignIn drops computeHistory on sign-out or expiry and builds a new one at the next sign-in (iOSShell.swift:405-417); there is no account switch without signing out. |
| NR-P8-029 | S2 | `HeadlessLaunchProgressInlineTests.swift` | RecentLaunchStore persists under AppSupport.directory, which is the test run's own temporary folder (AppSupport.swift:21 isTestHost), not the person's. |
| NR-P8-054 | S2 | `ProposalStoreTests.swift` | DiskPersistence roots at AppSupport.directory, which in a test process is a per-run folder under tmp/VerbinalTestRuns that is removed after 6 h (AppSupport.swift, plan 40): nothing reaches Application Support. The ProposalExpiryTests-* folders there now date from Oct 15, before that; left alone. |
| NR-P8-073 | S2 | `ClientExporterTests.swift` | fixtureModel() injects InMemoryColumnVisibilityStore, so nothing is written to UserDefaults.standard and there is no setUp to mirror. |
| NR-P8-209 | S2 | `NotebookDependencyScanTests.swift` | The scan tests now run against a shell script as Python and cover installed, failing and name-normalised cases (an earlier batch). |
| NR-P1-259 | S3 | `RequestService.swift` | Registering only gives a host a name and overwrites by key: CatalogueMirror.swift:171 re-registers the same hosts, and a removed mirror is no longer requested, so its entry is never read. Tests register their own hosts. An unregister would have no production caller. |
| NR-P1-261 | S3 | `AppSupport.swift` | urls(for: .applicationSupportDirectory, in: .userDomainMask) always returns one URL on Apple platforms, so the temporary fallback is not reached; there are no Swift Testing suites (no `import Testing`); tests isolate with their own subdirectories. |
| NR-P1-277 | S3 | `DecisionLog.swift` | Unreachable: deadlineReached is called from withToolTimeout, withApplierTimeout and the router with finite positive constants; an infinite wait or ceiling never fires a deadline. |
| NR-P1-284 | S3 | `ProposalStore.swift` | The only enqueue caller (JSONWriteTool.swift:86) passes a new PendingProposal with a fresh UUID, so no id is enqueued or resolved twice. |
| NR-P1-346 | S3 | `FITSDisplayRaster.swift` | concurrentPerform runs on the calling thread plus at most core-count workers and waits on no pool work, so it cannot starve the cooperative pool; fan-out is now coarse (NR-P1-229). |
| NR-P2-155 | S3 | `AgentsService.swift` | A test run does not touch the person's disk: AppSupport.directory (kit Storage/AppSupport.swift) is a per-run temp folder under XCTest, and DiskPersistence uses it for the journal and agent_activity.json. ChangeLog.shared and TaskRegistry.shared are the app's one record, by design. |
| NR-P2-169 | S3 | `AppMotion.swift` | A view inserted or removed in an animated change fades by default (.opacity), so the branches already cross-fade. |
| NR-P2-173 | S3 | `ObservationSource.swift` | A caom: identity comes only from Research's own store (research hook), and the archive hook reads the same store (ResearchModel:102-107), so it cannot resolve to nil. |
| NR-P2-177 | S3 | `PollCadence.swift` | watchCeiling is only ever a positive constant of PollCadence, and seconds never exceed 45. |
| NR-P2-179 | S3 | `RuntimeInfo.swift` | Only hw.* strings are read; sysctl returns them NUL-terminated with the NUL counted in size, and a value that grew between the calls fails with ENOMEM and returns nil. |
| NR-P2-181 | S3 | `ScrollCaptureView.swift` | No caller ever passes area nil (FITSImageView, CubeSliceView, SpectrumPlotView), so apply() only swaps closures; AppKit delivers mouseUp to the view that took mouseDown, a removed view is discarded with its state, and areaMoved is reassigned at every areaStart. |
| NR-P2-187 | S3 | `AgentActivityStore.swift` | DiskPersistence.write refuses after a read found a newer schema (keepsFile, DiskPersistence.swift), so nothing is clobbered; the cap is a constant 200 and every write is trimmed to it. |
| NR-P2-244 | S3 | `ExportDialogView.swift` | Cancel/Done are disabled while exporting or uploading (ExportDialogView footer), and readCounts runs in .task, which SwiftUI cancels. Cancelling a half-written export on dismissal would be wrong. |
| NR-P2-248 | S3 | `SidecarKeeper.swift` | The sidecar read is O_NONBLOCK (SocketSidecar.readLineNonBlocking), a unix-socket connect returns at once (refused when the backlog is full), and the write is one short line, only when the named socket is dead. |
| NR-P2-250 | S3 | `CatalogueMirrorsSection.swift` | Check Now is disabled while checking; a probe finishing after the tab closes writes to discarded view state. onDisappear on a Form section can fire on scroll, which would cancel a check in sight. |
| NR-P2-253 | S3 | `MCPSetupWizard.swift` | Self test is bounded and its probe ends its own helper; it runs detached so cancelling the outer task would not reach it (MCPDiagnosticsModel.swift:254-297, 354-434). |
| NR-P2-294 | S3 | `HeadlessMonitorModel.swift` | Counts and jobs are set only when changed, so nothing redraws; what is left is a linear pass per poll over timestamps of one format. |
| NR-P2-304 | S3 | `AboutSheet.swift` | RuntimeInfo.facts() returns a static value read once; View init does no work after the first. |
| NR-P3-124 | S3 | `AppState+FileOpenTools.swift` | ChooseViewerTool.invoke refuses any other viewer before calling choose (ChooseViewerTool.swift:62-65), its only caller. |
| NR-P4-231 | S3 | `SearchCancelButton.swift` | Both callers put it inside an HStack (SearchFormView.swift:62-87, ADQLEditorView.swift:24-53), so the two views sit side by side. |
| NR-P4-270 | S3 | `SearchObservationsTool.swift` | ToolInputSchema.outOfRange refuses an integer outside the schema minimum/maximum before the tool decodes. |
| NR-P4-275 | S3 | `ResultIdentifier.swift` | The scan over knownColumns is deterministic: its four keys have four different suffixes (ResultIdentifier.swift:70-75), and CADC ADQL names tables with their schema; an unqualified name still resolves through that fallback. |
| NR-P4-296 | S3 | `ObservationDetailViewer.swift` | sheet(item: $selectedResult) (SearchResultsView.swift:103) replaces the content when the item's identity changes. @State is needed: the parent makes a new model on every render, and a let would drop the loaded record. |
| NR-P4-308 | S3 | `ResultUpload.swift` | The only caller (SearchResultsView.swift:551) always writes csv/tsv/vot names with an extension. |
| NR-P4-312 | S3 | `StorageBrowserModel.swift` | Open is offered only from FileListView's menu and onOpenFile is always set (ContentView.swift:609). |
| NR-P4-322 | S3 | `ResultExportService.swift` | Both production callers invalidate the session: AppState+SearchExport.swift (finishTasksAndInvalidate) and SearchResultsView.serverSideFile (invalidateAndCancel). |
| NR-P4-346 | S3 | `AppState+StorageTools.swift` | The two closures differ: one calls listNodes(path, limit) and maps a list, the other node(path) and maps an optional. |
| NR-P5-120 | S3 | `MarkStore.swift` | One shared resolver gives every caller the same identity for a file; under a test host FileOrigins.shared has no persistence (FileOrigins.swift:19). Added an explicit Target(file:hdu:before:) for tests. |
| NR-P5-128 | S3 | `CubeCamera.swift` | boxPoint is only reached with nx,ny,nz>0 (CubeMarks volumeGeometry guards them); elevation is always clamped to ±80° and distance to 0.5…8 (CubeViewerModel.clamped on every path), so lookAt is never singular. |
| NR-P5-129 | S3 | `CubeMarks.swift` | A mark's z comes from an Int channel checked to 0..<nz (AppState+MarkTools.swift:113) or the channel shown; JSON cannot hold NaN. A 1-voxel tangent on a 2048 cube is still ~1e-4 accurate in Float. |
| NR-P5-176 | S3 | `PhotometryProblemSaid.swift` | The messages say the shape was recognised but could not be read (PhotometryProblemSaid.swift); no 'does not read that shape yet' there. |
| NR-P5-177 | S3 | `SpecExport.swift` | resolving_power goes through SpecWords.resolvingPower (Int(exactly:)); .range comes only from exportRegion(), which checks isFinite. |
| NR-P5-184 | S3 | `SpecFigure.swift` | FigureStyle.scale only comes from the 0.75...1.5 slider or FigureStyle's stored value, which is clamped to it (FigureStyle.swift:86-91): the plot is at least 286 pt high. |
| NR-P5-186 | S3 | `SpecPlotToolbar.swift` | ScrollCaptureView.scrollWheel now reads scrollingDeltaX on a bare scroll (earlier batch) and SpectrumPlotView.onPan pans on it: 'Drag or swipe' is true. |
| NR-P5-193 | S3 | `MarkTools.swift` | SharedFormatters.iso8601 is lock-wrapped (OneAtATime). |
| NR-P5-209 | S3 | `SpecPlotToolbar.swift` | Menus are shared in SpecMenuChoices.swift (commit 4b3427d2): no prefix(2), one redshiftRange and speed of light. What is left is each screen's own field and toggles; the drifts named are gone (087, 185). |
| NR-P5-222 | S3 | `SpecDisplay.swift` | Sequence.map over zip of two arrays reserves underestimatedCount, so there is no growth; two passes over the data are the same work as one with two appends. |
| NR-P6-169 | S3 | `AnalysisExportTool.swift` | The strings are SpecProjectPlace raw values, taken from open.entry.place.rawValue (AnalysisExportTool.swift analysisRunPlace/analysisTablePlace), in a Codable proposal payload. |
| NR-P6-191 | S3 | `AnalysisExportView.swift` | AnalysisResultTable.values ends every row with a newline in all three formats, so the count test is exact. |
| NR-P6-246 | S3 | `CanfarImagesView.swift` | reload() guards on phase.isWorking, and a late cache read is now dropped (NR-P6-115). Cancelling a button's reload on disappear would lose the load; .task(id:) would also run on appear. |
| NR-P7-132 | S3 | `CodeEditor.swift` | The one caller binds $model.code of the app-lived RemoteComputeModel (iOSRunCodeSheet), so the binding never changes target; UITextView.text is never nil. |
| NR-P7-135 | S3 | `iOSCubeCanvas.swift` | lastScale is reset to 1 at .began and a UIPinchGestureRecognizer scale is a positive ratio of finger distances. |
| NR-P7-137 | S3 | `iOSFITSCanvas.swift` | The canvas transform is finite (zoom is clamped above 0), FITSWCSTransform requires an invertible CD matrix, the lengths table is a non-empty constant, and a bar below 60 pt only happens past 36000 arcsec, where it is still correct. |
| NR-P8-267 | S3 | `CopyTextTests.swift` | CopyTextTests.model() injects InMemoryColumnVisibilityStore; no global state is read. |
| NR-P8-269 | S3 | `DownloadedFileCheckTests.swift` | XCTest runs the classes of one process one at a time and every user clears the handler; parallel runs are separate processes. No shared-state defect to fix. |
| NR-P8-282 | S3 | `PlatformServiceTests.swift` | The handler cannot be overwritten concurrently: the scheme's TestableReference has parallelizable = NO, so app test classes run one at a time in one process, and each user clears the handler in tearDown/defer. |
| NR-P8-450 | S3 | `SessionLogManagingTests.swift` | A test run has its own Application Support (AppSupport.swift: directory is a per-run temporary folder), and DiskPersistence writes there: the person's agent_activity.json is never touched. |
| NR-P8-508 | S3 | `SimpleXMLParserTests.swift` | SimpleXMLParserTests now has testADocumentNotWellFormedGivesNothing (one behaviour for both platforms) and testSameNameNestingReturnsFullDescendantSet asserts the exact texts; the iOS test the finding quotes is gone. |
| NR-P1-441 | S4 | `ChangeLog.swift` | The forwarding method has a production caller the reviewer missed: AppEventHub.swift:83 `sources.changes.observe` (the same shape as RequestLedger.observe), and tests use it. |
| NR-P2-315 | S4 | `ContentView.swift` | @AppStorage reads the view's default store, which tests replace: .defaultAppStorage in VerbinalTests/Helpers/TermsForTests.swift:36 and LegalAgreementGateTests.swift:116. |
| NR-P2-316 | S4 | `FigurePlate.swift` | Both English and French put %@ last ('Exporté depuis Verbinal %@'), so trimming the end suffices; the bundle always has a version. |
| NR-P2-325 | S4 | `VerbinalApp.swift` | lastCanvasSize defaults to 800x600 and is only set from real geometry (FITSViewerModel.swift:124). |
| NR-P3-212 | S4 | `JobHistoryStore.swift` | The only production caller passes launchPersistence (AppState.swift:527); every other caller is a test passing persistence nil, and a production default would have tests read and write that file. |
| NR-P4-394 | S4 | `AppState+StorageFolder.swift` | The service is stateless and built this way app-wide; ChangeLog.shared is the default. |
| NR-P4-402 | S4 | `StorageName.swift` | Every caller guards these already: vospace_mkdir refuses empty, "/", ".", ".."; UploadCheck and checkNames pass split components and refuse "..", and "." is dropped by VOSpaceRelativePath. Refusing "." inside problem() would refuse "./x" paths that work today. |
| NR-P5-228 | S4 | `CubeMarks.swift` | iOS has no cube marks menu or Marks panel, so .export cannot be sent there. |
| NR-P5-229 | S4 | `CubeTabHostModel.swift` | No app code empties tabs (closeTab keeps one); tests assign tabs directly, so private(set) would break them for no reachable fault. |
| NR-P5-232 | S4 | `MarkExportPanel.swift` | Both callers only show the words; nothing branches on success or failure. |
| NR-P6-311 | S4 | `ManifestSections.swift` | 'system' is what the inspector probe itself writes for a python outside conda (InspectorScript.swift:263, `env or "system"`), so it must share the section with "". |
