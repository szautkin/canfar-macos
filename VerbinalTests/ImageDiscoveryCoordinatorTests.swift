// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

final class ImageDiscoveryCoordinatorTests: XCTestCase {

    private var tempDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CoordTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        try await super.tearDown()
    }

    // MARK: - Test doubles

    /// Mock launcher with scripted behaviour: each call to
    /// `launchHeadlessJob` returns an id from the queue; getHeadlessJobs
    /// returns the current job table. Tests poke job state to drive
    /// the coordinator's polling loop.
    final class MockHeadless: HeadlessProbeLauncher, @unchecked Sendable {
        private let lock = NSLock()
        private var nextID: Int = 0
        private(set) var launchCalls: [HeadlessLaunchParams] = []
        private(set) var jobs: [HeadlessJob] = []
        var launchError: Error?
        /// Errors to throw on consecutive launch calls — first call
        /// dequeues errorSequence[0], second call errorSequence[1],
        /// etc. Empty queue falls back to launchError or success.
        /// Lets retry-path tests assert the exact pattern (e.g.
        /// "first launch fails with race error, second succeeds").
        var launchErrorSequence: [Error] = []

        /// Auto-complete launched jobs after this many polls.
        /// Default 0 = complete immediately.
        var completeAfterPolls: Int = 0
        private var pollCounts: [String: Int] = [:]

        /// If true, every launched job ends in Failed instead of Completed.
        var failJobs: Bool = false

        /// Called inside `launchHeadlessJob` after a successful
        /// launch — lets a test mirror real probe behaviour by
        /// simulating the manifest-write side-effect (the actual
        /// Skaha probe writes a JSON manifest to VOSpace as its
        /// last step). Without this, tests that pre-seed the
        /// VOSpace mock would now hit the coordinator's recovery
        /// short-circuit and skip launching at all.
        var onLaunchSimulate: (@Sendable (HeadlessLaunchParams) -> Void)?

        func launchHeadlessJob(_ params: HeadlessLaunchParams) async throws -> [String] {
            return try lock.withLock {
                launchCalls.append(params)
                if !launchErrorSequence.isEmpty {
                    let err = launchErrorSequence.removeFirst()
                    throw err
                }
                if let err = launchError { throw err }
                nextID += 1
                let id = "job-\(nextID)"
                let job = makeJob(id: id, status: completeAfterPolls > 0 ? "Pending" : (failJobs ? "Failed" : "Completed"))
                jobs.append(job)
                pollCounts[id] = 0
                // Side-effect: simulate the probe writing its manifest.
                // Tests can populate VOSpace via this hook so the
                // coordinator's post-poll fetch finds something.
                onLaunchSimulate?(params)
                return [id]
            }
        }

        func getHeadlessJobs() async throws -> [HeadlessJob] {
            return lock.withLock {
                // Advance state machine: each poll bumps the count and may
                // flip the job to terminal once threshold is reached.
                var updated: [HeadlessJob] = []
                for var job in jobs {
                    let count = (pollCounts[job.id] ?? 0) + 1
                    pollCounts[job.id] = count
                    if !job.isTerminal && count >= completeAfterPolls && completeAfterPolls > 0 {
                        job.status = failJobs ? "Failed" : "Completed"
                    }
                    updated.append(job)
                }
                jobs = updated
                return jobs
            }
        }

        var stubbedLogs: [String: String] = [:]
        var stubbedEvents: [String: String] = [:]

        func getLogs(id: String) async throws -> String {
            return lock.withLock {
                return stubbedLogs[id] ?? ""
            }
        }

        func getEvents(id: String) async throws -> String {
            return lock.withLock {
                return stubbedEvents[id] ?? ""
            }
        }

        private func makeJob(id: String, status: String) -> HeadlessJob {
            let raw = SkahaHeadlessResponse(
                id: id, userid: "test", image: "x", type: "headless",
                status: status, name: "verbinal-probe-\(id)",
                startTime: nil, expiryTime: nil, connectURL: nil,
                requestedRAM: nil, requestedCPUCores: nil, requestedGPUCores: nil,
                ramInUse: nil, cpuCoresInUse: nil, isFixedResources: false
            )
            return HeadlessJob(from: raw)
        }
    }

    /// Mock VOSpace transfer. Holds a path → Data dictionary; uploads
    /// write to a "remote" tempdir, downloads return content from the
    /// dictionary or an injectable error.
    final class MockVOSpace: VOSpaceFileTransfer, @unchecked Sendable {
        private let lock = NSLock()
        private(set) var uploads: [(remotePath: String, content: Data)] = []
        private(set) var foldersCreated: [(parentPath: String, folderName: String)] = []
        var fileContents: [String: Data] = [:]
        var downloadError: Error?
        var uploadError: Error?
        var createFolderError: Error?

        func uploadFile(username: String, remotePath: String, fileURL: URL) async throws {
            try lock.withLock {
                if let err = uploadError { throw err }
                let content = (try? Data(contentsOf: fileURL)) ?? Data()
                uploads.append((remotePath: remotePath, content: content))
            }
        }

        func downloadFile(username: String, path: String) async throws -> (tempURL: URL, filename: String) {
            return try lock.withLock {
                if let err = downloadError { throw err }
                guard let data = fileContents[path] else {
                    throw NSError(domain: "MockVOSpace", code: 404,
                                  userInfo: [NSLocalizedDescriptionKey: "no file at \(path)"])
                }
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("mock-download-\(UUID().uuidString)")
                try data.write(to: tempURL)
                return (tempURL, (path as NSString).lastPathComponent)
            }
        }

        func createFolder(username: String, parentPath: String, folderName: String) async throws {
            try lock.withLock {
                if let err = createFolderError { throw err }
                foldersCreated.append((parentPath: parentPath, folderName: folderName))
            }
        }
    }

    // MARK: - Helpers

    private func makeStore() -> JSONManifestStore {
        JSONManifestStore(directory: tempDir)
    }

    private func makeCoord(
        store: JSONManifestStore,
        headless: MockHeadless,
        vospace: MockVOSpace,
        timeout: TimeInterval = 5.0,
        imageTypesLookup: (@Sendable (String) async -> [String]?)? = { _ in ["headless"] },
        recordJob: (@Sendable (JobRecord) async -> Void)? = nil,
        tasks: TaskRegistry = TaskRegistry()
    ) -> ImageDiscoveryCoordinator {
        // Default `imageTypesLookup` returns `["headless"]` for any
        // image so the coordinator routes through `.inTarget` — the
        // strategy these test fixtures wire VOSpace mocks for. After
        // the 2026-05-19 fix flipped the nil-default from `.inTarget`
        // to `.inspector` (closing the private-namespace 400 bug),
        // tests that don't inject a lookup would silently route
        // through the inspector path and miss the in-target probe
        // assertions they were written for. Tests that want the
        // inspector path explicitly override this argument.
        ImageDiscoveryCoordinator(
            store: store,
            headless: headless,
            vospace: vospace,
            username: "testuser",
            probeJobTimeout: timeout,
            pollInterval: 0.01,         // fast polling for tests
            maxConcurrentProbes: 3,
            imageTypesLookup: imageTypesLookup,
            tasks: tasks,
            recordJob: recordJob
        )
    }

    /// Wire the mock pair so that any launch produces a manifest
    /// at the expected VOSpace path for the launched image — the
    /// realistic probe behaviour. Tests verifying the launch path
    /// call this once at setup; tests verifying the recovery path
    /// (manifest already in VOSpace) skip it and pre-seed
    /// `vospace.fileContents` directly instead.
    private func wireLaunchToWriteManifest(
        _ vospace: MockVOSpace,
        _ headless: MockHeadless,
        packages: [String] = ["astropy"]
    ) {
        let json: @Sendable (String) -> Data = { imageID in
            self.sampleManifestJSON(imageID: imageID, packages: packages)
        }
        headless.onLaunchSimulate = { [weak vospace] params in
            let safe = ImageManifest.sanitize(imageID: params.image)
            let path = "\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"
            vospace?.fileContents[path] = json(params.image)
        }
    }

    private func sampleManifestJSON(imageID: String, packages: [String] = ["astropy"]) -> Data {
        let body: [String: Any] = [
            "schemaVersion": ProbeScript.schemaVersion,
            "imageID": imageID,
            "contentHash": "sha256:test",
            "capturedAt": "2026-04-30T18:00:00Z",
            "osFamily": "ubuntu",
            "osVersion": "22.04",
            "kernel": "Linux",
            "dpkgPackages": [],
            "rpmPackages": [],
            "apkPackages": [],
            "pythonPackages": packages.map { ["name": $0, "version": "1.0", "source": "pip", "env": "base"] },
            "rPackages": [],
            "condaEnvs": []
        ]
        return try! JSONSerialization.data(withJSONObject: body)
    }

    // MARK: - Cache hit short-circuits

    func testDiscoverReturnsCachedManifestWithoutProbe() async throws {
        let store = makeStore()
        let cached = ImageManifest(
            schemaVersion: ProbeScript.schemaVersion,
            imageID: "test:1",
            contentHash: "sha256:cached",
            capturedAt: Date(),
            osFamily: "ubuntu",
            osVersion: "22.04",
            kernel: "Linux"
        )
        try await store.setManifest(cached)

        let h = MockHeadless()
        let v = MockVOSpace()
        let coord = makeCoord(store: store, headless: h, vospace: v)

        let got = try await coord.discover("test:1")
        XCTAssertEqual(got.imageID, "test:1")
        XCTAssertEqual(got.contentHash, "sha256:cached")
        XCTAssertTrue(h.launchCalls.isEmpty, "must not probe on cache hit")
        XCTAssertTrue(v.uploads.isEmpty)
    }

    /// Plan 19 K1 (QA N4): astroai/improc's cached manifest listed pip
    /// alone — the older probe asked only the python3 on PATH. A manifest
    /// that probe made is probed again; syft's stand; and the answer says
    /// when it came from the cache.
    func testAnOlderProbesManifestIsProbedAgainAndACacheHitSaysSo() async throws {
        let store = makeStore()
        func manifest(_ id: String, schema: Int, hash: String) -> ImageManifest {
            ImageManifest(schemaVersion: schema, imageID: id, contentHash: hash, capturedAt: Date(timeIntervalSince1970: 1_790_000_000),
                          osFamily: "debian", osVersion: "13", kernel: "Linux")
        }
        try await store.setManifest(manifest("old:1", schema: 3, hash: "sha256:075d"))
        try await store.setManifest(manifest("syft:1", schema: 3, hash: InspectorScript.contentHash))
        let h = MockHeadless()
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h, packages: ["astropy", "numpy"])
        let coord = makeCoord(store: store, headless: h, vospace: v)

        let old = try await coord.discoverReportingCache("old:1")
        XCTAssertFalse(old.cached)
        XCTAssertEqual(h.launchCalls.count, 1, "the older probe's manifest is probed again")
        XCTAssertEqual(Set(old.manifest.pythonPackages.map(\.name)), ["astropy", "numpy"])

        let syft = try await coord.discoverReportingCache("syft:1")
        XCTAssertTrue(syft.cached, "a syft manifest is not the older probe's")
        let again = try await coord.discoverReportingCache("old:1")
        XCTAssertTrue(again.cached)
        XCTAssertEqual(h.launchCalls.count, 1)

        let note = DiscoverImagePackagesApplier.note(syft.manifest, cached: true)
        XCTAssertTrue(note.hasPrefix("Answered from the cache: probed 2026-09-21"), note)
    }

    /// Plan 19 T2 (QA N19): the probe runs in a detached task, which drops
    /// the task-local initiator; an assistant's probe read "You" on the bar.
    func testAnAssistantsProbeIsTheAssistantsOnTheBar() async throws {
        let h = MockHeadless()
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)
        let registry = TaskRegistry()
        let coord = makeCoord(store: makeStore(), headless: h, vospace: v, tasks: registry)
        _ = try await Initiator.$current.withValue(.assistant) { try await coord.discover("assistant:1") }
        _ = try await coord.discover("person:1")
        let byLabel = await MainActor.run { Dictionary(uniqueKeysWithValues: registry.tasks.map { ($0.label, $0.startedBy) }) }
        XCTAssertEqual(byLabel["Inspect assistant:1"], .assistant)
        XCTAssertEqual(byLabel["Inspect person:1"], .person)
    }

    // MARK: - Full pipeline

    func testDiscoverRunsFullPipelineForUncachedImage() async throws {
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()

        // Probe job side-effect: writes the manifest to the
        // expected VOSpace path. Mirrors real Skaha behaviour.
        let imageID = "images.canfar.net/skaha/astroml:24.07"
        wireLaunchToWriteManifest(v, h, packages: ["astropy", "numpy"])

        let coord = makeCoord(store: store, headless: h, vospace: v)

        let manifest = try await coord.discover(imageID)
        XCTAssertEqual(manifest.imageID, imageID)
        XCTAssertEqual(Set(manifest.pythonPackages.map(\.name)), ["astropy", "numpy"])

        // Probe was launched once; image, cmd/args, env all set correctly.
        // The cmd is just "bash" and the script path lives in args
        // (Skaha hands cmd to OCI verbatim and would fail to find a
        // binary named "bash /path/script.sh" with the space).
        XCTAssertEqual(h.launchCalls.count, 1)
        let call = h.launchCalls[0]
        XCTAssertEqual(call.image, imageID)
        XCTAssertEqual(call.cmd, "bash")
        XCTAssertTrue(call.args?.contains(ProbeScript.uploadFilename) ?? false,
                      "script path must live in args, not cmd; got args: \(call.args ?? "nil")")
        XCTAssertEqual(call.env.first(where: { $0.key == "IMAGE_ID" })?.value, imageID)

        // Probe script was uploaded.
        XCTAssertEqual(v.uploads.count, 1)
        XCTAssertEqual(v.uploads[0].remotePath, "\(ProbeScript.homeSubdirectory)/\(ProbeScript.uploadFilename)")

        // Manifest persisted to cache.
        let outcome = await store.outcome(for: imageID)
        XCTAssertTrue(outcome?.isSuccess ?? false)
    }

    func testDiscoverPollsUntilTerminal() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.completeAfterPolls = 3   // 3 polls then flip to Completed
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)

        let imageID = "test:slow"
        let coord = makeCoord(store: store, headless: h, vospace: v, timeout: 5.0)

        let manifest = try await coord.discover(imageID)
        XCTAssertEqual(manifest.imageID, imageID)
    }

    // MARK: - VOSpace dir setup

    func testProbeScriptUploadCreatesParentDirFirst() async throws {
        // Real-world bug: VOSpace returns HTTP 404 on PUT to a path
        // whose parent doesn't exist. The coordinator must mkdir
        // .verbinal BEFORE uploading probe-<hash>.sh.
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)

        let coord = makeCoord(store: store, headless: h, vospace: v)
        _ = try await coord.discover("test:dir-setup")

        XCTAssertEqual(v.foldersCreated.count, 1, "must mkdir exactly once per session")
        XCTAssertEqual(v.foldersCreated[0].folderName, ProbeScript.homeSubdirectory)
        XCTAssertEqual(v.foldersCreated[0].parentPath, "")
    }

    func testProbeJobCmdAndArgsAreSplitCorrectly() async throws {
        // Skaha passes `cmd` to OCI as the binary name verbatim —
        // no shell parsing. Joining "bash" + path into one cmd
        // string makes containerd look for an executable literally
        // named "bash /path/script.sh" (including the space) and
        // fail with `exec: ... no such file or directory`. The
        // probe must split cmd ("bash") and args (the script path).
        // Pin the rule so this can't regress.
        //
        // Also: cmd must contain no `$` because Skaha runs cmd
        // through a Java regex replacer that treats `$X` as a
        // group backreference (the prior $HOME bug).
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)

        let imageID = "test:cmd-args-split"
        let coord = makeCoord(store: store, headless: h, vospace: v)
        _ = try await coord.discover(imageID)

        XCTAssertEqual(h.launchCalls.count, 1)
        let cmd = h.launchCalls[0].cmd ?? ""
        let args = h.launchCalls[0].args ?? ""

        XCTAssertEqual(cmd, "bash",
                       "cmd must be just the binary name; got: \(cmd)")
        XCTAssertFalse(cmd.contains(" "),
                       "cmd must not contain spaces (OCI parses it as a single binary path)")
        XCTAssertFalse(cmd.contains("$"),
                       "cmd must not contain `$` (Skaha regex-replacer treats it as a backreference)")

        XCTAssertTrue(args.hasPrefix("/arc/home/"),
                      "args must be the absolute script path; got: \(args)")
        XCTAssertTrue(args.contains(ProbeScript.uploadFilename))
        XCTAssertFalse(args.contains(" "),
                       "args must be a single space-free token (Skaha tokenises args by whitespace)")
        XCTAssertFalse(args.contains("$"))
    }

    func testProbeScriptUploadSwallowsAlreadyExistsMkdirError() async throws {
        // After the first session, .verbinal already exists. createFolder
        // returns an error (409 / "already exists"). The coordinator
        // must swallow it and proceed to the upload, otherwise every
        // post-first-launch discovery breaks.
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        v.createFolderError = NSError(domain: "VOSpace", code: 409,
                                       userInfo: [NSLocalizedDescriptionKey: "already exists"])
        wireLaunchToWriteManifest(v, h)

        let imageID = "test:second-session"
        let coord = makeCoord(store: store, headless: h, vospace: v)
        let manifest = try await coord.discover(imageID)
        XCTAssertEqual(manifest.imageID, imageID)
        XCTAssertEqual(v.uploads.count, 1, "upload must proceed after swallowed mkdir error")
    }

    // MARK: - Probe script upload-once

    func testProbeScriptUploadedOnceAcrossManyDiscoveries() async throws {
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)

        // Five different images all need probing.
        let ids = (1...5).map { "test:img\($0)" }
        let coord = makeCoord(store: store, headless: h, vospace: v)
        for id in ids {
            _ = try await coord.discover(id)
        }

        XCTAssertEqual(v.uploads.count, 1, "probe script must upload exactly once per session")
        XCTAssertEqual(h.launchCalls.count, 5, "each image still gets its own probe job")
    }

    // MARK: - Coalescing

    func testConcurrentDiscoverCallsForSameImageCoalesce() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.completeAfterPolls = 5   // give us time for coalescing to bite
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)

        let imageID = "test:coalesce"
        let coord = makeCoord(store: store, headless: h, vospace: v)

        // Five concurrent callers asking for the same image.
        async let a = coord.discover(imageID)
        async let b = coord.discover(imageID)
        async let c = coord.discover(imageID)
        async let d = coord.discover(imageID)
        async let e = coord.discover(imageID)

        let results = try await [a, b, c, d, e]
        XCTAssertEqual(results.count, 5)
        XCTAssertTrue(results.allSatisfy { $0.imageID == imageID })

        // Only ONE probe job launched despite five callers.
        XCTAssertEqual(h.launchCalls.count, 1, "five callers must collapse to one probe")
    }

    // MARK: - Streaming batch

    func testDiscoverAllStreamsCompletionEventsInOrderOfFinish() async throws {
        let store = makeStore()
        // Pre-cache two images so they yield .completed instantly.
        let cachedA = ImageManifest(schemaVersion: ProbeScript.schemaVersion, imageID: "a:1",
                                     contentHash: "x", capturedAt: Date(),
                                     osFamily: "ubuntu", osVersion: "22.04", kernel: "Linux")
        let cachedB = ImageManifest(schemaVersion: ProbeScript.schemaVersion, imageID: "b:1",
                                     contentHash: "x", capturedAt: Date(),
                                     osFamily: "ubuntu", osVersion: "22.04", kernel: "Linux")
        try await store.setManifest(cachedA)
        try await store.setManifest(cachedB)

        let h = MockHeadless()
        let v = MockVOSpace()
        // Probe writes the manifest for the uncached image c:1.
        wireLaunchToWriteManifest(v, h)

        let coord = makeCoord(store: store, headless: h, vospace: v)

        var events: [DiscoveryEvent] = []
        for await e in coord.discoverAll(["a:1", "b:1", "c:1"]) {
            events.append(e)
        }

        // Three .completed events; cache hits don't yield .started.
        let completedIDs = events.compactMap { e -> String? in
            if case .completed(let id, _) = e { return id } else { return nil }
        }
        XCTAssertEqual(Set(completedIDs), Set(["a:1", "b:1", "c:1"]))

        // c:1 should have a .started before its .completed (it's a miss).
        let cStart = events.firstIndex { e in
            if case .started("c:1") = e { return true } else { return false }
        }
        let cComplete = events.firstIndex { e in
            if case .completed(let id, _) = e { return id == "c:1" } else { return false }
        }
        XCTAssertNotNil(cStart)
        XCTAssertNotNil(cComplete)
        XCTAssertLessThan(cStart!, cComplete!)
    }

    // MARK: - Failures persist + propagate

    func testJobLaunchFailurePersistsCacheEntry() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.launchError = NSError(domain: "Skaha", code: 400,
                                userInfo: [NSLocalizedDescriptionKey: "private image"])
        let v = MockVOSpace()

        let coord = makeCoord(store: store, headless: h, vospace: v)

        do {
            _ = try await coord.discover("private:1")
            XCTFail("expected throw")
        } catch let err as ImageDiscoveryError {
            guard case .jobSubmitFailed = err else {
                return XCTFail("expected jobSubmitFailed, got \(err)")
            }
        }

        // Cache should now hold a .failure for this image.
        let outcome = await store.outcome(for: "private:1")
        guard case .failure(_, let cat, _, _, _) = outcome else {
            return XCTFail("expected .failure outcome")
        }
        XCTAssertEqual(cat, .jobSubmitFailed)
    }

    func testManifestFetchFailurePersistsCacheEntry() async throws {
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        // Leave fileContents empty so the download throws 404.

        let coord = makeCoord(store: store, headless: h, vospace: v)

        do {
            _ = try await coord.discover("missing:1")
            XCTFail("expected throw")
        } catch let err as ImageDiscoveryError {
            guard case .manifestFetchFailed = err else {
                return XCTFail("expected manifestFetchFailed, got \(err)")
            }
        }

        let outcome = await store.outcome(for: "missing:1")
        guard case .failure(_, let cat, _, _, _) = outcome else {
            return XCTFail("expected .failure outcome")
        }
        XCTAssertEqual(cat, .manifestFetchFailed)
    }

    // MARK: - Probe strategy router

    func testStrategyChoiceFromTypes() {
        // headless-capable image → in-target probe
        XCTAssertEqual(
            ImageDiscoveryCoordinator.strategy(forTypes: ["headless"]),
            .inTarget
        )
        XCTAssertEqual(
            ImageDiscoveryCoordinator.strategy(forTypes: ["notebook", "headless"]),
            .inTarget
        )
        // No headless type → inspector
        XCTAssertEqual(
            ImageDiscoveryCoordinator.strategy(forTypes: ["notebook"]),
            .inspector
        )
        XCTAssertEqual(
            ImageDiscoveryCoordinator.strategy(forTypes: ["carta"]),
            .inspector
        )
        XCTAssertEqual(
            ImageDiscoveryCoordinator.strategy(forTypes: []),
            .inspector
        )
        // Unknown types (catalogue miss / fetch failure) → inspector
        // fallback. 2026-05-19 finding: the prior `.inTarget` default
        // tried to pull the unknown image as the probe host, which
        // Skaha rejects with HTTP 400 for any image in a private
        // project namespace (e.g. `images.canfar.net/canucs/...`).
        // `.inspector` only launches the public terminal host —
        // never requires registry auth from Skaha — so unknown
        // images route through the safe path by default.
        XCTAssertEqual(
            ImageDiscoveryCoordinator.strategy(forTypes: nil),
            .inspector
        )
    }

    func testInspectorPathLaunchesKnownGoodImageWithTargetEnv() async throws {
        // Non-headless target → coordinator picks inspector strategy.
        // Pin the wire shape: cmd is "bash", args points at the
        // *inspector* script (not probe-*.sh), image is the
        // *inspector* image (not the target), env carries
        // TARGET_IMAGE=<the original target>.
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()

        // Inspector path writes the manifest at the path for the
        // TARGET image (carried via TARGET_IMAGE env), NOT the
        // inspector container image.
        h.onLaunchSimulate = { [weak v] params in
            guard let target = params.env.first(where: { $0.key == "TARGET_IMAGE" })?.value else { return }
            let safe = ImageManifest.sanitize(imageID: target)
            let path = "\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"
            v?.fileContents[path] = self.sampleManifestJSON(imageID: target)
        }

        let nonHeadlessImage = "images.canfar.net/skaha/notebook:24.07"
        // Inject the inspector-image resolver explicitly so the
        // test doesn't depend on UserDefaults (which the Settings
        // ▸ Image Discovery feature now writes to — leftover dev
        // overrides used to crash this test). Hermetic: closure
        // returns the canonical builtin regardless of the
        // developer's app state.
        let coord = ImageDiscoveryCoordinator(
            store: store,
            headless: h,
            vospace: v,
            username: "testuser",
            probeJobTimeout: 5.0,
            pollInterval: 0.01,
            maxConcurrentProbes: 3,
            imageTypesLookup: { id in
                id == nonHeadlessImage ? ["notebook"] : nil
            },
            inspectorImageResolver: { InspectorScript.builtinInspectorImageID }
        )

        _ = try await coord.discover(nonHeadlessImage)

        XCTAssertEqual(h.launchCalls.count, 1)
        let call = h.launchCalls[0]
        XCTAssertEqual(call.image, InspectorScript.builtinInspectorImageID,
                       "inspector path must launch the resolver-supplied image, NOT the target")
        XCTAssertEqual(call.cmd, "bash")
        XCTAssertTrue(call.args?.contains(InspectorScript.uploadFilename) ?? false,
                      "args must point at the inspector script; got \(call.args ?? "nil")")
        XCTAssertEqual(call.env.first(where: { $0.key == "TARGET_IMAGE" })?.value, nonHeadlessImage,
                       "target image id must be passed via TARGET_IMAGE env")
        // Sizing rationale lives on the constants; the values are
        // pinned in testInspectorScriptInvariants.
        XCTAssertEqual(call.cores, ImageDiscoveryCoordinator.inspectorProbeCores)
        XCTAssertEqual(call.ram, ImageDiscoveryCoordinator.inspectorProbeRamGB)
        XCTAssertEqual(call.gpus, 0, "inspector probe must not ask for GPUs")
    }

    func testHeadlessImageStillUsesInTargetPath() async throws {
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)

        let headlessImage = "images.canfar.net/skaha/terminal:1.1.2"
        let coord = ImageDiscoveryCoordinator(
            store: store, headless: h, vospace: v, username: "testuser",
            probeJobTimeout: 5.0, pollInterval: 0.01, maxConcurrentProbes: 3,
            imageTypesLookup: { _ in ["headless"] }
        )

        _ = try await coord.discover(headlessImage)

        XCTAssertEqual(h.launchCalls.count, 1)
        let call = h.launchCalls[0]
        XCTAssertEqual(call.image, headlessImage,
                       "in-target path launches the target image as the probe host")
        XCTAssertTrue(call.args?.contains(ProbeScript.uploadFilename) ?? false,
                      "in-target path uses probe.sh, not inspector.sh")
        // Sizing rationale lives on the constants; the values are
        // pinned in testInspectorScriptInvariants.
        XCTAssertEqual(call.cores, ImageDiscoveryCoordinator.inTargetProbeCores)
        XCTAssertEqual(call.ram, ImageDiscoveryCoordinator.inTargetProbeRamGB)
        XCTAssertEqual(call.gpus, 0, "in-target probe must not ask for GPUs")
    }

    func testInspectorScriptInvariants() {
        // Pin the contract: schemaVersion matches the parser's max,
        // body references the env var the coordinator sets, and the
        // upload filename is hash-derived (so bumping the body busts
        // the prior upload automatically).
        // The parser reads the newer of the two scripts' contracts; the
        // inspector's stayed at 3 when the probe's went to 4 (plan 19 K1),
        // its manifests told apart by their content hash.
        XCTAssertEqual(max(InspectorScript.schemaVersion, ProbeScript.schemaVersion), ManifestParser.maxSupportedSchemaVersion)
        XCTAssertTrue(InspectorScript.body.contains(InspectorScript.contentHash))
        XCTAssertTrue(InspectorScript.body.contains("TARGET_IMAGE"))
        XCTAssertTrue(InspectorScript.body.contains(".verbinal/manifests"))
        XCTAssertTrue(InspectorScript.body.contains("syft"))
        XCTAssertEqual(InspectorScript.uploadFilename, "inspector-\(InspectorScript.scriptHash).sh")
        XCTAssertEqual(InspectorScript.scriptHash.count, 12)
        XCTAssertFalse(InspectorScript.body.contains("mktemp --suffix"),
                       "GNU mktemp suffix flag breaks BusyBox on Alpine inspector images")
        XCTAssertTrue(InspectorScript.body.contains("XXXXXX"),
                      "POSIX mktemp TEMPLATE must end in XXXXXX")
        XCTAssertTrue(InspectorScript.body.contains("/scratch/verbinal-syft"),
                      "syft must unpack onto Skaha /scratch when the mount exists")
        XCTAssertGreaterThanOrEqual(ImageDiscoveryCoordinator.inspectorProbeRamGB, 4,
                                    "syft unpacks whole images; 1 GB is the Ubuntu OOM")
        XCTAssertEqual(ImageDiscoveryCoordinator.inTargetProbeRamGB, 1)
    }

    // MARK: - VOSpace manifest recovery

    func testDiscoverShortCircuitsIfManifestAlreadyInVOSpace() async throws {
        // Real-world bug surface: a previous probe completed and
        // wrote its manifest to VOSpace, but our poll loop timed
        // out before catching its terminal state. The cache holds
        // no record. On a subsequent discover() call we should
        // *not* re-launch a probe — the manifest is sitting at
        // the expected path, fetch it directly.
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()

        let imageID = "test:already-probed"
        let safe = ImageManifest.sanitize(imageID: imageID)
        v.fileContents["\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"] =
            sampleManifestJSON(imageID: imageID, packages: ["recovered"])

        let coord = makeCoord(store: store, headless: h, vospace: v)

        let manifest = try await coord.discover(imageID)

        XCTAssertEqual(manifest.imageID, imageID)
        XCTAssertEqual(manifest.pythonPackages.first?.name, "recovered")
        XCTAssertEqual(h.launchCalls.count, 0,
                       "must not launch a fresh probe when VOSpace already has the manifest")
        // Read before anything is written (plan 40): a list another device
        // probed costs this one no script in the person's storage.
        XCTAssertTrue(v.uploads.isEmpty, "no probe script uploaded")
    }

    func testRediscoverIgnoresPreExistingManifestAndForcesProbe() async throws {
        // Force-rediscover means the user explicitly wants a fresh
        // probe even if a manifest sits in VOSpace. Otherwise the
        // recovery short-circuit would defeat the user's intent.
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()

        let imageID = "test:force-rediscover"
        let safe = ImageManifest.sanitize(imageID: imageID)
        let path = "\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"
        // Pre-existing stale manifest from a previous probe:
        v.fileContents[path] = sampleManifestJSON(imageID: imageID, packages: ["stale"])

        let coord = makeCoord(store: store, headless: h, vospace: v)

        // First discover() picks up the pre-existing manifest (recovery
        // short-circuit; no probe launched).
        let m1 = try await coord.discover(imageID)
        XCTAssertEqual(m1.pythonPackages.first?.name, "stale")
        XCTAssertEqual(h.launchCalls.count, 0)

        // Now the probe will produce an updated manifest:
        v.fileContents[path] = sampleManifestJSON(imageID: imageID, packages: ["fresh"])

        // rediscover bypasses BOTH cache and VOSpace pre-check:
        let m2 = try await coord.rediscover(imageID)
        XCTAssertEqual(m2.pythonPackages.first?.name, "fresh")
        XCTAssertEqual(h.launchCalls.count, 1, "rediscover must actually launch a fresh probe")
    }

    func testTimeoutFallsThroughToManifestFetchIfFileLanded() async throws {
        // The poll loop hits its deadline, but the probe job
        // *did* finish and wrote the manifest. Fetching it before
        // surfacing the timeout error saves the user from manually
        // re-running.
        let store = makeStore()
        let h = MockHeadless()
        h.completeAfterPolls = 9999     // never reaches terminal in poll loop
        let v = MockVOSpace()

        let imageID = "test:landed-after-timeout"
        let safe = ImageManifest.sanitize(imageID: imageID)
        // Manifest IS in VOSpace by the time poll times out:
        v.fileContents["\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"] =
            sampleManifestJSON(imageID: imageID, packages: ["completed-late"])

        let coord = makeCoord(store: store, headless: h, vospace: v, timeout: 0.05)

        let manifest = try await coord.discover(imageID)
        XCTAssertEqual(manifest.pythonPackages.first?.name, "completed-late")
    }

    // MARK: - Skaha race retry (F-31)

    func testIsSkahaJobNotFoundRaceMatchesActualErrorBody() {
        // Pin the pattern detector against the actual body Skaha
        // returned in the field. Bigger letters / different
        // wording must NOT match (we only retry on the exact race).
        let raceErr = NSError(
            domain: "Skaha", code: 500,
            userInfo: [NSLocalizedDescriptionKey: """
                HTTP 500: unexpected exception: java.lang.RuntimeException: \
                io.kubernetes.client.openapi.ApiException: Message: \
                HTTP response code: 404 \
                HTTP response body: {"kind":"Status","apiVersion":"v1","metadata":{},\
                "status":"Failure","message":"jobs.batch \\"skaha-headless-szautkin-nie3d4qu\\" not found",\
                "reason":"NotFound","details":{"name":"skaha-headless-szautkin-nie3d4qu","group":"batch","kind":"jobs"},"code":404}
                """]
        )
        XCTAssertTrue(ImageDiscoveryCoordinator.isSkahaJobNotFoundRace(raceErr))

        let unrelated500 = NSError(
            domain: "Skaha", code: 500,
            userInfo: [NSLocalizedDescriptionKey: "HTTP 500: image pull failed"]
        )
        XCTAssertFalse(ImageDiscoveryCoordinator.isSkahaJobNotFoundRace(unrelated500))

        let real404 = NSError(
            domain: "Skaha", code: 404,
            userInfo: [NSLocalizedDescriptionKey: "HTTP 404: image not found"]
        )
        XCTAssertFalse(ImageDiscoveryCoordinator.isSkahaJobNotFoundRace(real404))
    }

    func testProbeRetriesOnceOnSkahaJobNotFoundRace() async throws {
        let store = makeStore()
        let h = MockHeadless()
        // Fail the FIRST launch with the race error; succeed on retry.
        h.launchErrorSequence = [
            NSError(
                domain: "Skaha", code: 500,
                userInfo: [NSLocalizedDescriptionKey: "HTTP 500: jobs.batch \"x-y\" not found"]
            )
        ]
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)

        let imageID = "test:race-survives"
        let coord = makeCoord(store: store, headless: h, vospace: v)
        let manifest = try await coord.discover(imageID)
        XCTAssertEqual(manifest.imageID, imageID)
        XCTAssertEqual(h.launchCalls.count, 2,
                       "launch must be retried once after the race-pattern error; got \(h.launchCalls.count) calls")
    }

    func testInspectorPathAlsoRetriesOnSkahaJobNotFoundRace() async throws {
        // The K8s race fires at job-submission time inside Skaha,
        // not specific to the strategy. The inspector path must
        // wear the same retry harness as the in-target path.
        let store = makeStore()
        let h = MockHeadless()
        h.launchErrorSequence = [
            NSError(
                domain: "Skaha", code: 500,
                userInfo: [NSLocalizedDescriptionKey: "HTTP 500: jobs.batch \"x\" not found"]
            )
        ]
        let v = MockVOSpace()
        h.onLaunchSimulate = { [weak v] params in
            // Inspector path: write at TARGET_IMAGE's path.
            guard let target = params.env.first(where: { $0.key == "TARGET_IMAGE" })?.value else { return }
            let safe = ImageManifest.sanitize(imageID: target)
            let path = "\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"
            v?.fileContents[path] = self.sampleManifestJSON(imageID: target)
        }

        let coord = ImageDiscoveryCoordinator(
            store: store, headless: h, vospace: v, username: "testuser",
            probeJobTimeout: 5.0, pollInterval: 0.01, maxConcurrentProbes: 3,
            imageTypesLookup: { _ in ["notebook"] }     // forces inspector strategy
        )

        _ = try await coord.discover("images.canfar.net/cirada/notebook:1")

        XCTAssertEqual(h.launchCalls.count, 2,
                       "inspector launch must retry once on the K8s race; got \(h.launchCalls.count)")
    }

    func testFriendlyRaceErrorSurvivesOuterCatchAfterRetryExhaust() async throws {
        // Both the original launch AND the 2.5s retry hit the race
        // pattern → retryingOnSkahaRace rewraps as
        // ImageDiscoveryError.jobSubmitFailed("Skaha refused…").
        // The OUTER catch in runDiscovery used to take
        // .localizedDescription on this typed error which fell
        // through to Cocoa's "(Verbinal.ImageDiscoveryError
        // error 0.)" because we didn't conform to LocalizedError,
        // and re-wrapped, producing a nonsense message in the UI.
        // Pin the contract: the friendly message must round-trip
        // unchanged through the outer catch.
        // Updated 2026-05: harness now does 4 attempts (initial +
        // 3 backoffs at 3/7/15s) and the message wording changed
        // from "Skaha refused to schedule" to a more accurate
        // "Skaha couldn't see the job it just created" once we
        // confirmed the failure mode is informer-cache lag, not
        // quota. Seed enough race errors to exhaust every attempt.
        let store = makeStore()
        let h = MockHeadless()
        let raceErr = NSError(domain: "Skaha", code: 500,
                              userInfo: [NSLocalizedDescriptionKey: "HTTP 500: jobs.batch \"x\" not found"])
        h.launchErrorSequence = Array(repeating: raceErr, count: 4)
        let v = MockVOSpace()

        let coord = makeCoord(store: store, headless: h, vospace: v)

        do {
            _ = try await coord.discover("test:race-exhausted")
            XCTFail("expected throw after every retry hit the race")
        } catch let err as ImageDiscoveryError {
            // Must NOT be the Cocoa "error 0" fallback wrapped.
            XCTAssertFalse(err.displayMessage.contains("error 0"),
                           "raw Error.localizedDescription leaked into the typed error; got: \(err.displayMessage)")
            XCTAssertTrue(err.displayMessage.contains("Skaha couldn't see"),
                          "friendly informer-cache-lag message must survive outer catch; got: \(err.displayMessage)")
            // LocalizedError conformance — .localizedDescription
            // must return the same friendly text.
            XCTAssertEqual(err.localizedDescription, err.displayMessage)
        }
    }

    func testProbeDoesNotRetryOnUnrelated500() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.launchErrorSequence = [
            NSError(domain: "Skaha", code: 500,
                    userInfo: [NSLocalizedDescriptionKey: "HTTP 500: image pull backoff"])
        ]
        let v = MockVOSpace()

        let coord = makeCoord(store: store, headless: h, vospace: v)
        do {
            _ = try await coord.discover("test:no-retry")
            XCTFail("expected throw on first launch")
        } catch is ImageDiscoveryError {
            // expected
        }
        XCTAssertEqual(h.launchCalls.count, 1,
                       "non-race errors must not retry; got \(h.launchCalls.count)")
    }

    // MARK: - Failure jobID capture + log fetch

    func testJobFailureCapturesJobIDInCacheForDiagnostics() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.failJobs = true   // every launched job ends Failed
        let v = MockVOSpace()

        let coord = makeCoord(store: store, headless: h, vospace: v)

        do {
            _ = try await coord.discover("test:badimage")
            XCTFail("expected throw")
        } catch is ImageDiscoveryError {
            // expected
        }

        let outcome = await store.outcome(for: "test:badimage")
        guard case .failure(_, _, _, _, let jobID) = outcome else {
            return XCTFail("expected .failure outcome")
        }
        XCTAssertNotNil(jobID, "jobID must be captured for post-launch failures so the user can fetch logs")
        XCTAssertTrue(jobID?.hasPrefix("job-") ?? false)
    }

    /// QA L17: a probe job that failed read "unknown" and "Failed". It is a
    /// failed job, and its log's last line says why.
    func testAFailedJobIsItsOwnCategoryAndSaysWhy() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.failJobs = true
        h.stubbedLogs["job-1"] = "Collecting packages\nModuleNotFoundError: No module named 'yaml'\n\n"
        let coord = makeCoord(store: store, headless: h, vospace: MockVOSpace())

        _ = try? await coord.discover("test:badimage")

        guard case .failure(_, let category, let message, let attemptedAt, let jobID) = await store.outcome(for: "test:badimage") else {
            return XCTFail("expected .failure outcome")
        }
        XCTAssertEqual(category, .jobFailed)
        XCTAssertTrue(message.hasSuffix("ModuleNotFoundError: No module named 'yaml'"), message)

        let records = await coord.failedProbeRecords()
        XCTAssertEqual(records.map(\.id), [jobID].compactMap { $0 })
        XCTAssertEqual(records.first?.failureReason, message)
        XCTAssertEqual(records.first?.finishedAt, attemptedAt)
        XCTAssertEqual(records.first?.targetImage, "test:badimage")
    }

    /// Plan 17 G6 (QA L17): the reason is the line that reads as an error,
    /// not a status line printed after it; a job that logged nothing says
    /// why through its last Warning event.
    func testAFailedProbeGivesTheLineThatReadsAsAnError() async throws {
        let log = "Collecting packages\nTraceback (most recent call last):\n  File \"probe.py\", line 3\n"
            + "ModuleNotFoundError: No module named 'yaml'\nWriting manifest\nprobe finished\n"
        XCTAssertEqual(ProbeFailureReason.from(log: log, events: nil), "ModuleNotFoundError: No module named 'yaml'")
        XCTAssertEqual(ProbeFailureReason.from(log: "step 1\n/bin/sh: line 1: 12 Killed python3 probe.py\ndone", events: nil),
                       "/bin/sh: line 1: 12 Killed python3 probe.py")

        let events = """
        TYPE      REASON      MESSAGE
        Normal    Scheduled   Successfully assigned skaha-workload/probe to node-7
        Warning   Failed      Error: ErrImagePull
        Normal    BackOff     Back-off pulling image
        """
        XCTAssertEqual(ProbeFailureReason.from(log: "", events: events), "Failed Error: ErrImagePull")
        XCTAssertEqual(ProbeFailureReason.from(log: "all fine\nbye", events: "<none>"), nil)
        XCTAssertEqual(ProbeFailureReason.from(log: "\n  \n", events: nil), nil)
        XCTAssertEqual(ProbeFailureReason.from(log: "Error: " + String(repeating: "x", count: 400), events: nil)?.count,
                       ProbeFailureReason.maxLength)

        let store = makeStore()
        let h = MockHeadless()
        h.failJobs = true
        h.stubbedEvents["job-1"] = events
        let coord = makeCoord(store: store, headless: h, vospace: MockVOSpace())
        _ = try? await coord.discover("test:unpullable")
        guard case .failure(_, _, let message, _, _) = await store.outcome(for: "test:unpullable") else {
            return XCTFail("expected .failure outcome")
        }
        XCTAssertTrue(message.hasSuffix("Failed Error: ErrImagePull"), message)
    }

    func testFetchLogsAndEventsRouteThroughHeadless() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.stubbedLogs["session-42"] = "Traceback (most recent call last):\n  ImportError: ..."
        h.stubbedEvents["session-42"] = "Successfully pulled image\nContainer started"
        let v = MockVOSpace()

        let coord = makeCoord(store: store, headless: h, vospace: v)

        let logs = try await coord.fetchLogs(jobID: "session-42")
        XCTAssertTrue(logs.contains("Traceback"))

        let events = try await coord.fetchEvents(jobID: "session-42")
        XCTAssertTrue(events.contains("Container started"))
    }

    // MARK: - Rediscover invalidates first

    func testRediscoverDropsCacheAndRerunsProbe() async throws {
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()

        let id = "test:rediscover"
        let safe = ImageManifest.sanitize(imageID: id)
        let path = "\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"

        // First call uses the launch path: the probe writes "v1" to
        // VOSpace and the coordinator picks it up post-poll.
        h.onLaunchSimulate = { [weak v] _ in
            v?.fileContents[path] = self.sampleManifestJSON(imageID: id, packages: ["v1"])
        }

        let coord = makeCoord(store: store, headless: h, vospace: v)
        let m1 = try await coord.discover(id)
        XCTAssertEqual(m1.pythonPackages.first?.name, "v1")
        XCTAssertEqual(h.launchCalls.count, 1)

        // Now: rediscover invalidates cache AND bypasses the
        // VOSpace-recovery short-circuit, so it must launch a
        // fresh probe even though the manifest sits in VOSpace.
        // Wire the next probe to write "v2" to VOSpace.
        h.onLaunchSimulate = { [weak v] _ in
            v?.fileContents[path] = self.sampleManifestJSON(imageID: id, packages: ["v2"])
        }

        let m2 = try await coord.rediscover(id)
        XCTAssertEqual(m2.pythonPackages.first?.name, "v2")
        XCTAssertEqual(h.launchCalls.count, 2, "rediscover must launch a fresh probe")
    }

    // MARK: - Cache count / clear (Settings ▸ Agents cache row)

    // The Settings ▸ Agents "Image Discovery" cache row renders its
    // "N entries" label from `cacheCount()` and wipes via
    // `clearCache()`. These pin the coordinator behaviour the row's
    // displayed count and disabled-after-clear state are anchored to,
    // so the (now explicitly MainActor-isolated) view closure can
    // trust the values it awaits.

    func testCacheCountReflectsStoreCount() async throws {
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        let coord = makeCoord(store: store, headless: h, vospace: v)

        // Empty cache → 0.
        let empty = await coord.cacheCount()
        XCTAssertEqual(empty, 0, "fresh cache must report 0 entries")

        // Seed two successes and one failure (failures count too — the
        // store's count() is total records, not just successes).
        let mA = ImageManifest(schemaVersion: ProbeScript.schemaVersion, imageID: "a:1",
                               contentHash: "x", capturedAt: Date(),
                               osFamily: "ubuntu", osVersion: "22.04", kernel: "Linux")
        let mB = ImageManifest(schemaVersion: ProbeScript.schemaVersion, imageID: "b:1",
                               contentHash: "x", capturedAt: Date(),
                               osFamily: "ubuntu", osVersion: "22.04", kernel: "Linux")
        try await store.setManifest(mA)
        try await store.setManifest(mB)
        try await store.setFailure(imageID: "c:1", category: .jobTimedOut,
                                   message: "timed out", attemptedAt: Date(), jobID: nil)

        let count = await coord.cacheCount()
        let storeCount = await store.count()
        XCTAssertEqual(count, storeCount,
                       "cacheCount() must mirror the store's count()")
        XCTAssertEqual(count, 3, "two manifests + one failure = 3 records")
    }

    func testClearCacheLeavesCacheCountZero() async throws {
        let store = makeStore()
        let h = MockHeadless()
        let v = MockVOSpace()
        let coord = makeCoord(store: store, headless: h, vospace: v)

        let m = ImageManifest(schemaVersion: ProbeScript.schemaVersion, imageID: "z:1",
                              contentHash: "x", capturedAt: Date(),
                              osFamily: "ubuntu", osVersion: "22.04", kernel: "Linux")
        try await store.setManifest(m)
        try await store.setFailure(imageID: "w:1", category: .jobSubmitFailed,
                                   message: "nope", attemptedAt: Date(), jobID: nil)

        let before = await coord.cacheCount()
        XCTAssertEqual(before, 2, "precondition: cache holds two records")

        try await coord.clearCache()

        let after = await coord.cacheCount()
        XCTAssertEqual(after, 0,
                       "clearCache() must leave cacheCount() == 0 — the row's '0 entries' label and disabled Clear button depend on it")
    }

    // MARK: - Timeout

    func testProbeTimeoutPersistsCacheFailure() async throws {
        let store = makeStore()
        let h = MockHeadless()
        h.completeAfterPolls = 9999   // never completes within timeout
        let v = MockVOSpace()

        let coord = makeCoord(store: store, headless: h, vospace: v, timeout: 0.05)

        do {
            _ = try await coord.discover("test:slow")
            XCTFail("expected timeout throw")
        } catch let err as ImageDiscoveryError {
            XCTAssertEqual(err, .jobTimedOut)
        }

        let outcome = await store.outcome(for: "test:slow")
        guard case .failure(_, let cat, _, _, _) = outcome else {
            return XCTFail("expected .failure outcome")
        }
        XCTAssertEqual(cat, .jobTimedOut)
    }

    // MARK: - Job history

    /// Each probe job is remembered when it ends — the platform forgets it
    /// and the coordinator deletes it — with the image, and why it failed.
    func testEveryProbeJobIsRememberedWithItsOutcome() async throws {
        let recorded = Locked<[JobRecord]>([])
        let record: @Sendable (JobRecord) async -> Void = { job in recorded.withValue { $0.append(job) } }

        let h = MockHeadless()
        let v = MockVOSpace()
        wireLaunchToWriteManifest(v, h)
        let imageID = "images.canfar.net/skaha/astroml:24.07"
        _ = try await makeCoord(store: makeStore(), headless: h, vospace: v, recordJob: record).discover(imageID)
        let success = try XCTUnwrap(recorded.value.first)
        XCTAssertEqual(success.origin, .imageProbe)
        XCTAssertEqual(success.outcome, .succeeded)
        XCTAssertEqual(success.targetImage, imageID)
        XCTAssertFalse(success.id.isEmpty, "keyed by the platform's job id")

        _ = try? await makeCoord(store: makeStore(), headless: MockHeadless(), vospace: MockVOSpace(), recordJob: record)
            .discover("missing:1")
        let failure = try XCTUnwrap(recorded.value.last)
        XCTAssertEqual(failure.outcome, .failed)
        XCTAssertEqual(failure.targetImage, "missing:1")
        XCTAssertFalse(failure.failureReason?.isEmpty ?? true, "the reason, while there is one")
    }
}
