// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// The discovery sheet's model and the small rules its views and the
/// registry images follow.
@MainActor
final class ImageDiscoverySheetStateTests: XCTestCase {

    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sheet-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func coordinator(_ store: any ManifestStore) -> ImageDiscoveryCoordinator {
        ImageDiscoveryCoordinator(store: store, headless: ImageDiscoveryCoordinatorTests.MockHeadless(),
                                  vospace: ImageDiscoveryCoordinatorTests.MockVOSpace(), username: "me")
    }

    private func images(_ ids: [String]) -> [ParsedImage] {
        ids.map { ImageParser.parse(RawImage(id: $0, types: ["notebook"])) }
    }

    private func until(_ done: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(5)
        while !(await done()), Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    /// What the person does while arrived lists are being read stays done.
    func testAnArrivalDoesNotUndoAChangeMadeWhileItWasRead() async throws {
        let store = GatedStore(JSONManifestStore(directory: directory))
        let failed = "h/p/failed:1", arriving = "h/p/new:1"
        try await store.setFailure(imageID: failed, category: .jobFailed, message: "no", attemptedAt: Date(), jobID: nil)
        let coordinator = coordinator(store)
        let model = ImageDiscoveryModel(coordinator: coordinator)
        await model.onAppear(catalogue: images([failed, arriving]))
        try await Task.sleep(for: .milliseconds(100))   // its listening is set up

        let body: [String: Any] = ["schemaVersion": ProbeScript.schemaVersion, "imageID": arriving,
                                   "capturedAt": "2026-10-15T12:00:00Z",
                                   "pythonPackages": [["name": "numpy", "version": "1", "source": "pip", "env": ""]]]
        _ = await coordinator.importManifest(try JSONSerialization.data(withJSONObject: body))
        await store.close()
        try await until { await store.isHolding }
        await model.clearFailure(failed)
        await store.open()
        try await until { model.rowUpdates == 1 }

        XCTAssertEqual(model.rowStates[failed], .neverDiscovered)
        guard case .discovered = model.rowStates[arriving] else { return XCTFail("the list did not arrive") }
        model.onDisappear()
    }

    func testASuccessfulRediscoverLeavesNoFailureCategory() async throws {
        let store = JSONManifestStore(directory: directory)
        let id = "h/p/a:1"
        try await store.setFailure(imageID: id, category: .jobTimedOut, message: "late", attemptedAt: Date(), jobID: nil)
        let headless = ImageDiscoveryCoordinatorTests.MockHeadless()
        let vospace = ImageDiscoveryCoordinatorTests.MockVOSpace()
        let path = "\(ProbeScript.homeSubdirectory)/manifests/\(ImageManifest.sanitize(imageID: id)).json"
        headless.onLaunchSimulate = { [weak vospace] _ in
            vospace?.fileContents[path] = Data("""
            {"schemaVersion": 4, "imageID": "\(id)", "capturedAt": "2026-10-15T12:00:00Z",
             "pythonPackages": [{"name": "numpy", "version": "1", "source": "pip", "env": ""}]}
            """.utf8)
        }
        let coordinator = ImageDiscoveryCoordinator(store: store, headless: headless, vospace: vospace,
                                                    username: "me", pollInterval: 0.01,
                                                    imageTypesLookup: { _ in ["headless"] })
        let model = ImageDiscoveryModel(coordinator: coordinator)
        await model.refreshFromCache()
        await model.rediscover(id)

        guard case .discovered = model.rowStates[id] else { return XCTFail("\(String(describing: model.rowStates[id]))") }
        XCTAssertNil(model.failureCategories[id])
        XCTAssertTrue(model.allPackages.python.contains("numpy"))
        XCTAssertEqual(model.sortedPackages(.python), ["numpy"])
    }

    func testAVersionTwoFamiliesShareIsOneOrderedChoice() {
        let entries = PackageFilterPane.osVersionEntries(
            ["ubuntu": ["24.04", "12"], "debian": ["12"]], selected: [])
        XCTAssertEqual(entries.map(\.label), ["debian, ubuntu 12", "ubuntu 24.04"])
        XCTAssertEqual(PackageFilterPane.osVersionEntries(["ubuntu": ["12"], "debian": ["12"]], selected: ["debian"])
            .map(\.label), ["debian 12"])
    }

    func testAHalfWrittenImageReferenceIsRefused() {
        for reference in ["foo:", ":latest", ":", "images.canfar.net:5000/", "name:tag", "h//n:1", "h/p/n:"] {
            XCTAssertNotNil(RegistryImage.problem(with: reference), reference)
        }
        for reference in ["h/n:1", "h/p/n:1", "localhost:5000/me/tool:2", "h/p/n@sha256:abc"] {
            XCTAssertNil(RegistryImage.problem(with: reference), reference)
        }
    }
}

/// The real store, able to hold a read back until told.
private actor GatedStore: ManifestStore {
    private let inner: JSONManifestStore
    private var closed = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ inner: JSONManifestStore) { self.inner = inner }

    var isHolding: Bool { !waiting.isEmpty }
    func close() { closed = true }
    func open() {
        closed = false
        waiting.forEach { $0.resume() }
        waiting = []
    }
    private func pass() async {
        if closed { await withCheckedContinuation { waiting.append($0) } }
    }

    func outcome(for imageID: String) async -> LastOutcome? {
        let answer = await inner.outcome(for: imageID)
        await pass()
        return answer
    }
    func allOutcomes() async -> [String: LastOutcome] {
        let answer = await inner.allOutcomes()
        await pass()
        return answer
    }
    func setManifest(_ manifest: ImageManifest) async throws { try await inner.setManifest(manifest) }
    func setFailure(imageID: String, category: LastOutcome.FailureCategory, message: String,
                    attemptedAt: Date, jobID: String?) async throws {
        try await inner.setFailure(imageID: imageID, category: category, message: message,
                                   attemptedAt: attemptedAt, jobID: jobID)
    }
    func invalidate(imageID: String) async throws { try await inner.invalidate(imageID: imageID) }
    func clearFailure(imageID: String) async throws -> Bool { try await inner.clearFailure(imageID: imageID) }
    func clear() async throws { try await inner.clear() }
    func search(_ query: PackageQuery) async -> [String] { await inner.search(query) }
    func searchPartial(_ query: PackageQuery, minScore: Double, limit: Int) async -> [PartialMatch] {
        await inner.searchPartial(query, minScore: minScore, limit: limit)
    }
    func knownImages() async -> [String] { await inner.knownImages() }
    func allPackages() async -> AllPackages { await inner.allPackages() }
    func count() async -> Int { await inner.count() }
}
