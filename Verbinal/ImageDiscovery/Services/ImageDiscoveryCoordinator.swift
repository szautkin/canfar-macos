// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log
import VerbinalKit

// MARK: - Narrow protocol facades

/// Just the slice of `HeadlessService` the coordinator needs.
/// Allows mocking in tests without depending on the full
/// HeadlessService surface (which itself depends on NetworkClient
/// and the Skaha endpoints).
protocol HeadlessProbeLauncher: Sendable {
    func launchHeadlessJob(_ params: HeadlessLaunchParams) async throws -> [String]
    func getHeadlessJobs() async throws -> [HeadlessJob]
    func getLogs(id: String) async throws -> String
    func getEvents(id: String) async throws -> String
}

/// Just the VOSpace operations the coordinator needs:
/// upload (for the probe script), download (for the manifest), and
/// idempotent folder create (because VOSpace doesn't auto-create
/// parents on upload — `.verbinal/` has to exist BEFORE we PUT
/// `.verbinal/probe-<hash>.sh` or the server returns HTTP 404
/// "parent container not found").
protocol VOSpaceFileTransfer: Sendable {
    func uploadFile(username: String, remotePath: String, fileURL: URL) async throws
    func downloadFile(username: String, path: String) async throws -> (tempURL: URL, filename: String)
    func createFolder(username: String, parentPath: String, folderName: String) async throws
}

// HeadlessService and VOSpaceBrowserService get these conformances
// in the AppState wiring file (Phase 3 / 4) — they already implement
// these methods, so the conformance is a one-liner there.

// MARK: - Coordinator

/// Orchestrates per-image discovery: upload probe.sh once → launch
/// probe job → poll until terminal → fetch manifest from VOSpace →
/// parse → store. Coalesces concurrent callers via `inFlight`. Runs
/// the actual probe as a `Task.detached` so caller cancellation
/// (UI dismissal) doesn't kill the probe other joiners depend on.
///
/// Concurrency contract:
///   * The actor serializes mutations to `inFlight` and
///     `probeScriptUploaded`.
///   * The detached probe task does its own polling outside the
///     actor (it makes async calls back via the protocol facades);
///     it returns a value the actor stores when it completes.
///   * Cleanup of `inFlight[imageID]` happens in a *separate* task
///     that awaits the detached task, so per-caller cancellation
///     never strands an in-flight entry.
actor ImageDiscoveryCoordinator {

    static let logger = Logger(
        subsystem: "com.codebg.Verbinal",
        category: "ImageDiscovery.coordinator"
    )

    let store: any ManifestStore
    let headless: any HeadlessProbeLauncher
    let vospace: any VOSpaceFileTransfer
    let username: String

    /// Optional lookup so the coordinator can ask "what types does
    /// image X support?" at probe time. The answer drives strategy:
    /// types-include-headless → in-target probe (current path);
    /// otherwise → inspector probe (a known headless image
    /// introspects the target via static layer scan). Nil lookup
    /// or nil result falls back to in-target (matches the prior
    /// single-strategy world).
    private let imageTypesLookup: (@Sendable (String) async -> [String]?)?

    /// Optional builder for the `x-skaha-registry-auth` header. The
    /// closure reads the current Settings ▸ Image Discovery state
    /// (username + Keychain secret) and returns the
    /// `base64(username:secret)` value, or `nil` when credentials
    /// aren't configured. Probes pass the result through to
    /// `HeadlessLaunchParams.registryAuthHeader` so Skaha can pull
    /// from private namespaces. Nil closure ⇒ no header ⇒ matches
    /// the historic behaviour (works only for public images).
    let registryAuthProvider: (@Sendable () async -> String?)?

    /// Optional resolver for the inspector-mode host image. When
    /// nil, falls back to `InspectorScript.resolvedInspectorImageID()`
    /// (UserDefaults override → builtin). Settings ▸ Image
    /// Discovery installs a closure reading the user-configured
    /// override so power users can swap in a custom inspector
    /// image without touching the Swift code.
    let inspectorImageResolver: (@Sendable () async -> String)?

    /// Strategy choice per image — pure function of types.
    enum ProbeStrategy: Sendable, Equatable {
        case inTarget    // run probe.sh inside the target image
        case inspector   // launch a known-good headless image to inspect target
    }

    /// Inspector (syft) job size. syft unpacks the whole target image:
    /// Ubuntu 1.4.x measured cgroup OOM kills at `ram: 1` on a 12 GB target
    /// (often with no logs and no stub manifest). 2 CPU / 8 GB is the same
    /// "normal small job" as a session launch. Trade-off: bigger asks
    /// schedule slower under cluster pressure (4 GB sat Pending 15+ min on
    /// 2026-05-19), but a Pending probe times out visibly while an
    /// OOM-killed one fails silently.
    static let inspectorProbeCores = 2
    static let inspectorProbeRamGB = 8
    /// In-target probe job size: the smallest schedulable shape. The probe
    /// is bash + python3 over package databases already on disk (Ubuntu
    /// measured 0 OOMs at 1 GB), so anything bigger only slows placement.
    static let inTargetProbeCores = 1
    static let inTargetProbeRamGB = 1

    /// Foreground timeout for a single probe job. Default 10
    /// minutes — bumped from the prior 5 min after the
    /// 2026-05-21 observation that inspector-mode probes against
    /// multi-GB CANUCS images sit Pending up to 8 min while
    /// `syft registry:<target>` pulls every layer's manifest
    /// through our `x-skaha-registry-auth` header. Tests
    /// override much lower.
    let probeJobTimeout: TimeInterval

    /// Background grace polling budget after the foreground
    /// `probeJobTimeout` elapses. Within this window, a
    /// detached task continues to check VOSpace for the
    /// manifest at a coarser interval — if the probe job runs
    /// past the foreground budget but writes its manifest
    /// while the grace task is still watching, the cache picks
    /// it up automatically. Default 10 min.
    let graceJobTimeout: TimeInterval

    /// How often the grace task re-checks VOSpace for a late-
    /// landing manifest. Default 30s — coarse enough not to
    /// thrash, tight enough that the cache reflects success
    /// within a single user attention span.
    let graceCheckInterval: TimeInterval

    /// How often to re-list jobs while polling.
    let pollInterval: TimeInterval
    /// The delays between launches that hit Skaha's job-not-found race.
    let skahaRaceBackoffsSec: [UInt64]


    /// Coalescing map: image id → in-flight discovery task.
    var inFlight: [String: Task<ImageManifest, Error>] = [:]

    /// Who hears `inFlight.count` change, each image whose list is kept
    /// (plan 40), and that the cache changed at all.
    nonisolated let inFlightBroadcast = DiscoveryBroadcast<Int>(current: 0)
    nonisolated let manifestBroadcast = DiscoveryBroadcast<String>()
    nonisolated let cacheBroadcast = DiscoveryBroadcast<Void>(current: ())
    var lastBroadcastCount: Int = 0

    /// The script uploads of this session, by filename: each runs once,
    /// and probes that start together wait for the same one.
    var scriptUploads: [String: Task<Void, Error>] = [:]

    /// The late-manifest watch of each image that timed out.
    var gracePolls: [String: Task<Void, Never>] = [:]

    /// The launch slots taken, and who waits for one.
    var inFlightLaunches: Int = 0
    var launchWaiters: [CheckedContinuation<Void, Never>] = []

    /// Where each probe shows on the activity bar, with the stage it has reached.
    private let tasks: TaskRegistry
    /// Where each inspection, and each cache cleared, is recorded (plan 23 C).
    let changes: ChangeLog
    /// Remembers each probe job once it ends — the platform forgets it,
    /// and this coordinator deletes it.
    let recordJob: (@Sendable (JobRecord) async -> Void)?

    init(
        store: any ManifestStore,
        headless: any HeadlessProbeLauncher,
        vospace: any VOSpaceFileTransfer,
        username: String,
        probeJobTimeout: TimeInterval = 600,
        graceJobTimeout: TimeInterval = 600,
        graceCheckInterval: TimeInterval = 30,
        pollInterval: TimeInterval = 3,
        imageTypesLookup: (@Sendable (String) async -> [String]?)? = nil,
        registryAuthProvider: (@Sendable () async -> String?)? = nil,
        inspectorImageResolver: (@Sendable () async -> String)? = nil,
        skahaRaceBackoffsSec: [UInt64] = ImageDiscoveryCoordinator.defaultSkahaRaceBackoffsSec,
        tasks: TaskRegistry = .shared,
        changes: ChangeLog = .shared,
        recordJob: (@Sendable (JobRecord) async -> Void)? = nil
    ) {
        self.tasks = tasks
        self.changes = changes
        self.recordJob = recordJob
        self.store = store
        self.headless = headless
        self.vospace = vospace
        self.username = username
        self.probeJobTimeout = probeJobTimeout
        self.graceJobTimeout = graceJobTimeout
        self.graceCheckInterval = graceCheckInterval
        self.pollInterval = pollInterval
        self.imageTypesLookup = imageTypesLookup
        self.registryAuthProvider = registryAuthProvider
        self.inspectorImageResolver = inspectorImageResolver
        self.skahaRaceBackoffsSec = skahaRaceBackoffsSec
    }

    // MARK: - Single-image discovery

    /// Discover packages for one image. Returns the cached manifest
    /// if one exists and `force` is false; otherwise launches a
    /// probe job, polls until terminal, fetches and parses the
    /// manifest, persists it, returns it.
    func discover(_ imageID: String, force: Bool = false) async throws -> ImageManifest {
        try await discoverReportingCache(imageID, force: force).manifest
    }

    /// `discover`, saying whether the answer came from the cache — a
    /// cached probe answered "applied" at once, with nothing to say it
    /// had not just run (plan 19 K1, QA N4).
    func discoverReportingCache(_ imageID: String, force: Bool = false) async throws -> (manifest: ImageManifest, cached: Bool) {
        if !force, let manifest = await currentManifest(imageID) { return (manifest, true) }
        return (try await probe(imageID, force: force), false)
    }

    /// The cached manifest, unless an older probe made it: the in-image
    /// probe before schema 4 asked only the python3 on PATH, and missed
    /// apt's packages when that was a separate build (QA N4).
    func currentManifest(_ imageID: String) async -> ImageManifest? {
        guard case .success(let manifest) = await store.outcome(for: imageID), Self.isCurrent(manifest) else { return nil }
        return manifest
    }

    nonisolated static func isCurrent(_ manifest: ImageManifest) -> Bool {
        manifest.contentHash == InspectorScript.contentHash || manifest.schemaVersion >= ProbeScript.schemaVersion
    }

    private func probe(_ imageID: String, force: Bool) async throws -> ImageManifest {
        // Already in flight? Coalesce with the existing task.
        if let existing = inFlight[imageID] {
            return try await existing.value
        }

        // Launch the probe in a detached task so caller cancellation
        // doesn't kill it. Other joiners wait on the same Task. A detached
        // task drops who and why, so they are carried in: an assistant's
        // probe read "You" on the bar (plan 19 T2, QA N19), and the job it
        // launched had no reason (plan 23 K).
        let tasks = self.tasks
        let context = WorkContext.current
        let changes = self.changes
        let task = Task.detached { [weak self] () async throws -> ImageManifest in
            guard let self else { throw ImageDiscoveryError.cancelled }
            let result: Result<ImageManifest, Error>
            do {
                result = .success(try await context.run {
                    try await tasks.track(.discovery, String(localized: "Inspect \(imageID)")) { handle in
                        try await changes.run("discover_image_packages", "the packages of image \(imageID)") {
                            try await self.runDiscovery(for: imageID, force: force, task: handle)
                        }
                    }
                })
            } catch {
                result = .failure(error)
            }
            // Before anyone hears the answer: a retry must not join this task.
            await self.clearInFlight(imageID)
            return try result.get()
        }
        inFlight[imageID] = task
        broadcastInFlightChange()

        return try await task.value
    }

    /// Force-rediscover an image (Phase 5 wires this to the per-row
    /// "Rediscover" button). Drops any cached entry first, then runs
    /// the same path as `discover(force: true)`.
    func rediscover(_ imageID: String) async throws -> ImageManifest {
        try await store.invalidate(imageID: imageID)
        cacheChanged()
        return try await discover(imageID, force: true)
    }

    // MARK: - Discovery pipeline

    private func runDiscovery(for imageID: String, force: Bool = false, task: TaskHandle? = nil) async throws -> ImageManifest {
        // A list already in storage — another device's probe, or one that
        // finished after the wait gave up — is read before anything is
        // written: no script, no job (plan 40); not an older probe's (plan 19 K1).
        // Read for a forced probe too: a probe that fails must not hand the
        // list it was to replace back as its own.
        if !force { await task?.stage(String(localized: "Looking for its list in your storage")) }
        let stored = try? await fetchManifestIfPresent(for: imageID)
        if !force, let stored, Self.isCurrent(stored) {
            try await keep(stored)
            return stored
        }

        let strategy = await strategy(for: imageID)
        await task?.stage(String(localized: "Preparing the probe"))

        // Upload whichever script the strategy requires, once a session.
        do {
            switch strategy {
            case .inTarget:  try await ensureScript(ProbeScript.body, filename: ProbeScript.uploadFilename)
            case .inspector: try await ensureScript(InspectorScript.body, filename: InspectorScript.uploadFilename)
            }
        } catch {
            try? await persistFailure(
                imageID: imageID,
                error: .jobSubmitFailed(message: "script upload: \(error.localizedDescription)"),
                jobID: nil
            )
            throw ImageDiscoveryError.jobSubmitFailed(message: error.localizedDescription)
        }

        // This probe's own list is the one the watch is for now.
        gracePolls.removeValue(forKey: imageID)?.cancel()

        await task?.stage(String(localized: "Submitting the probe job"))
        let jobID: String
        do {
            switch strategy {
            case .inTarget:
                jobID = try await launchProbeJobWithRetry(for: imageID)
            case .inspector:
                jobID = try await launchInspectorJobWithRetry(for: imageID)
            }
        } catch let HeadlessLaunchError.partialReplicaFailure(_, _, msg) {
            let err = ImageDiscoveryError.jobSubmitFailed(message: msg)
            try? await persistFailure(imageID: imageID, error: err, jobID: nil)
            throw err
        } catch let typed as ImageDiscoveryError {
            // The retry helper already produces `ImageDiscoveryError`
            // for known patterns (e.g. the friendly Skaha-refused
            // message after both attempts hit the race). Pass it
            // through untouched — wrapping it again would erase
            // the typed message and surface Cocoa's "error 0"
            // fallback in its place.
            try? await persistFailure(imageID: imageID, error: typed, jobID: nil)
            throw typed
        } catch {
            let err = ImageDiscoveryError.jobSubmitFailed(message: error.localizedDescription)
            try? await persistFailure(imageID: imageID, error: err, jobID: nil)
            throw err
        }

        await task?.stage(String(localized: "Waiting for job \(jobID)"))
        do {
            try await pollUntilTerminal(jobID: jobID)
        } catch {
            let err: ImageDiscoveryError
            if let typed = error as? ImageDiscoveryError {
                err = typed
            } else if error is CancellationError {
                err = .cancelled
            } else {
                err = .unknown(message: error.localizedDescription)
            }
            // Only a wait that gave up may have a finished job behind it: a
            // failed or cancelled one wrote nothing to take as its answer.
            let gaveUp: Bool
            switch err {
            case .jobTimedOut, .unknown: gaveUp = true
            default: gaveUp = false
            }
            if gaveUp,
               let manifest = try? await fetchManifestIfPresent(for: imageID),
               Self.isNew(manifest, after: stored?.capturedAt) {
                try await keep(manifest)
                await recordProbe(jobID: jobID, imageID: imageID, failure: nil)
                return manifest
            }
            try? await persistFailure(imageID: imageID, error: err, jobID: jobID)
            // 2026-05-21: when the foreground budget runs out
            // but the probe is still alive on Skaha, the
            // manifest commonly lands at VOSpace 1–3 minutes
            // later. Spawn a detached grace task that polls the
            // VOSpace path at `graceCheckInterval` for
            // `graceJobTimeout`; if it finds the manifest, the
            // store updates and the next sheet open (or
            // recoverFromVOSpaceIfPresent call) picks up the
            // success silently. Only run this for jobTimedOut
            // — other failure modes (submit failed, parse
            // failed) won't change with more waiting.
            if case .jobTimedOut = err {
                spawnGracePoll(for: imageID, newerThan: stored?.capturedAt)
            }
            throw err
        }

        await task?.stage(String(localized: "Reading the manifest"))
        let data: Data
        do {
            data = try await fetchManifestData(for: imageID)
        } catch {
            let err = ImageDiscoveryError.manifestFetchFailed(message: error.localizedDescription)
            try? await persistFailure(imageID: imageID, error: err, jobID: jobID)
            throw err
        }

        let manifest: ImageManifest
        do {
            manifest = try ManifestParser.parse(data)
        } catch let pe as ManifestParser.ParseError {
            let detail: String
            switch pe {
            case .empty: detail = "empty"
            case .malformed(let s): detail = s
            case .unknownSchema(let v): detail = "unknownSchema(\(v))"
            }
            let err = ImageDiscoveryError.manifestParseFailed(detail: detail)
            try? await persistFailure(imageID: imageID, error: err, jobID: jobID)
            throw err
        } catch {
            let err = ImageDiscoveryError.manifestParseFailed(detail: error.localizedDescription)
            try? await persistFailure(imageID: imageID, error: err, jobID: jobID)
            throw err
        }

        // The scripts report their own failures as a list with no packages,
        // and end well: that is not the image's content.
        guard manifest.imageID == imageID, !Self.isStubManifest(manifest) else {
            let why = manifest.imageID == imageID ? manifest.probeNotes ?? "" : "it describes \(manifest.imageID)"
            let err = ImageDiscoveryError.unknown(message: "The probe could not list the image's packages: \(why)")
            try? await persistFailure(imageID: imageID, error: err, jobID: jobID)
            throw err
        }

        try await keep(manifest)
        await recordProbe(jobID: jobID, imageID: imageID, failure: nil)
        return manifest
    }

    /// A list this probe wrote: a current probe's, and later than the one
    /// that was there before it.
    static func isNew(_ manifest: ImageManifest, after stored: Date?) -> Bool {
        guard isCurrent(manifest) else { return false }
        guard let stored else { return true }
        return manifest.capturedAt > stored
    }

    /// Try to read the manifest from VOSpace and parse it. Returns
    /// `nil` (not throws) when the file is missing OR can't be
    /// parsed — both are valid "no usable manifest yet" states the
    /// caller wants to treat as recoverable. A caller fetching
    /// explicitly after a successful probe goes through
    /// `fetchManifestData` instead and gets typed errors.
    ///
    /// **Stub-manifest guard**: prior versions of the inspector
    /// script left structured-but-empty manifests in VOSpace when
    /// syft / python / pipeline plumbing failed (e.g. `probeNotes:
    /// "syft output unreadable"`, all package arrays empty). Those
    /// JSON blobs parse cleanly but carry no usable data — caching
    /// them would mean every Discover click silently re-uses the
    /// failure. We detect that shape and report cache-miss, which
    /// forces a fresh probe with the current (fixed) script.
    func fetchManifestIfPresent(for imageID: String) async throws -> ImageManifest? {
        let data: Data
        do {
            data = try await fetchManifestData(for: imageID)
        } catch {
            return nil
        }
        let manifest: ImageManifest
        do {
            manifest = try ManifestParser.parse(data)
        } catch {
            return nil
        }
        // Sanity: the manifest at the expected path must be FOR
        // this image. Defends against probe-collision where two
        // launches with mismatched IMAGE_ID env vars wrote to the
        // same path (pathological, but cheap to verify).
        guard manifest.imageID == imageID else { return nil }
        if Self.isStubManifest(manifest) {
            Self.logger.notice("ignoring stub manifest in VOSpace for \(imageID, privacy: .public); will re-probe")
            return nil
        }
        return manifest
    }

    /// Fetch the container stdout/stderr for a probe's Skaha session.
    /// Used by the discovery sheet's "View logs" action on a failed
    /// row so the user can read the underlying error.
    func fetchLogs(jobID: String) async throws -> String {
        try await headless.getLogs(id: jobID)
    }

    /// Fetch the Kubernetes-level events for a probe's Skaha session
    /// (scheduling, image pulls, OOM kills). Often the only signal
    /// for a job stuck in Pending or one that ImagePullBackOff'd.
    func fetchEvents(jobID: String) async throws -> String {
        try await headless.getEvents(id: jobID)
    }

    /// Pure decision: which strategy applies to this image's types.
    /// Headless-capable → in-target probe (probe.sh runs inside the
    /// target image itself). Anything else → inspector (probe a known-
    /// good public image and have syft introspect the target via
    /// registry metadata).
    ///
    /// **Unknown types fall back to `.inspector`**, not `.inTarget`.
    /// 2026-05-19 finding: when `imageTypesLookup` returns nil
    /// (catalogue miss, fetch failure, or the user is probing an
    /// image they discovered out-of-band), the prior `.inTarget`
    /// fallback asked Skaha to pull the unknown target as the probe
    /// host — which fails immediately with HTTP 400 "No
    /// authentication provided for unknown or private image" when
    /// the target lives in a private project namespace (CANUCS, any
    /// per-project images.canfar.net path, etc.). The inspector path
    /// is strictly safer for unknown images because:
    ///   * Skaha only pulls the public `terminal:1.1.2` host, which
    ///     never requires registry auth.
    ///   * If the target itself is unreachable from inside the
    ///     container, syft surfaces a structured `probeNotes`
    ///     manifest (the inspector script catches non-zero rc and
    ///     writes a minimal one) — failure becomes cached state, not
    ///     a recurring 400.
    /// The opposite default penalised every non-public namespace
    /// the catalogue didn't enumerate.
    static func strategy(forTypes types: [String]?) -> ProbeStrategy {
        guard let types else { return .inspector }   // unknown: safe default
        return types.contains("headless") ? .inTarget : .inspector
    }

    /// Resolves strategy by consulting the injected types lookup;
    /// inFlight + recovery paths use this so the choice is consistent
    /// across retries.
    private func strategy(for imageID: String) async -> ProbeStrategy {
        let types = await imageTypesLookup?(imageID)
        return Self.strategy(forTypes: types)
    }

    private func clearInFlight(_ imageID: String) {
        inFlight[imageID] = nil
        broadcastInFlightChange()
    }
}
