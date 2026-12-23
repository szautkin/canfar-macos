// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The image-discovery cache, the Canfar Images card and the image tools'
/// edges.
final class ImageCacheAndCardTests: XCTestCase {

    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("image-cache-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tempDir.path)
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func manifest(_ id: String, python: [String] = []) -> ImageManifest {
        ImageManifest(schemaVersion: 4, imageID: id, contentHash: "h", capturedAt: Date(timeIntervalSince1970: 1_000_000),
                      osFamily: "ubuntu", osVersion: "22.04", kernel: "Linux",
                      pythonPackages: python.map { .init(name: $0, version: "1", source: "pip", env: "") })
    }

    private func ctx() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8))
    }

    // MARK: - Store

    func testAFolderThatCouldNotBeReadIsReadAgain() async throws {
        // A file where the folder should be: it can be neither made nor listed.
        try Data("x".utf8).write(to: tempDir)
        let store = JSONManifestStore(directory: tempDir)
        let before = await store.count()
        XCTAssertEqual(before, 0)

        try FileManager.default.removeItem(at: tempDir)
        try await JSONManifestStore(directory: tempDir).setManifest(manifest("h/p/a:1"))
        let after = await store.count()
        XCTAssertEqual(after, 1)
    }

    func testARecordThatCannotBeDeletedIsStillKnown() async throws {
        let store = JSONManifestStore(directory: tempDir)
        try await store.setManifest(manifest("h/p/a:1"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: tempDir.path)

        do { try await store.invalidate(imageID: "h/p/a:1"); XCTFail("expected a failure") } catch {}
        do { try await store.clear(); XCTFail("expected a failure") } catch {}
        let count = await store.count()
        XCTAssertEqual(count, 1)
    }

    func testImagesWhoseNamesSanitizeAlikeKeepBothRecords() async throws {
        let store = JSONManifestStore(directory: tempDir)
        try await store.setManifest(manifest("h/p/foo_bar:1"))
        try await store.setManifest(manifest("h/p/foo:bar_1"))

        let reopened = JSONManifestStore(directory: tempDir)
        let known = await reopened.knownImages()
        XCTAssertEqual(known, ["h/p/foo:bar_1", "h/p/foo_bar:1"])
        try await reopened.invalidate(imageID: "h/p/foo:bar_1")
        let left = await JSONManifestStore(directory: tempDir).knownImages()
        XCTAssertEqual(left, ["h/p/foo_bar:1"])
    }

    func testClearFailureLeavesAListAlone() async throws {
        let store = JSONManifestStore(directory: tempDir)
        try await store.setManifest(manifest("h/p/ok:1"))
        try await store.setFailure(imageID: "h/p/bad:1", category: .jobFailed, message: "no", attemptedAt: Date(), jobID: nil)

        let list = try await store.clearFailure(imageID: "h/p/ok:1")
        let failure = try await store.clearFailure(imageID: "h/p/bad:1")
        XCTAssertFalse(list)
        XCTAssertTrue(failure)
        let known = await store.knownImages()
        XCTAssertEqual(known, ["h/p/ok:1"])
    }

    func testNoRoomForNearMissesIsNone() async throws {
        let store = JSONManifestStore(directory: tempDir)
        try await store.setManifest(manifest("h/p/a:1", python: ["x"]))
        var query = PackageQuery()
        query.python = ["x", "y"]
        for limit in [0, -1] {
            let found = await store.searchPartial(query, minScore: 0, limit: limit)
            XCTAssertTrue(found.isEmpty)
        }
        let one = await store.searchPartial(query, minScore: 0, limit: 1)
        XCTAssertEqual(one.map(\.imageID), ["h/p/a:1"])
    }

    func testACategoryANewerVersionWroteKeepsTheRecord() async throws {
        let store = JSONManifestStore(directory: tempDir)
        try await store.setFailure(imageID: "h/p/a:1", category: .jobFailed, message: "no", attemptedAt: Date(), jobID: nil)
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: nil).first)
        let text = try String(contentsOf: file, encoding: .utf8).replacingOccurrences(of: "job_failed", with: "job_evicted")
        try Data(text.utf8).write(to: file)

        guard case .failure(_, let category, _, _, _)? = await JSONManifestStore(directory: tempDir).outcome(for: "h/p/a:1") else {
            return XCTFail("the record was dropped")
        }
        XCTAssertEqual(category, .unknown)
    }

    // MARK: - find_images_with_packages

    private func findTool(catalogue: @escaping @Sendable () async throws -> [(id: String, types: [String])],
                          discovered: [String], withManifest: [String],
                          partial: [PartialMatch] = []) -> FindImagesWithPackagesTool {
        FindImagesWithPackagesTool(
            search: { query in query.isEmpty ? withManifest : [] },
            catalogue: catalogue,
            discoveredIDs: { discovered },
            searchPartial: { _, _, limit in Array(partial.prefix(limit)) })
    }

    func testATypeFilterRanksNearMissesOfThatType() async throws {
        let others = (1...5).map { PartialMatch(imageID: "n\($0)", score: 0.9, missing: []) }
        let tool = findTool(catalogue: { (1...5).map { (id: "n\($0)", types: ["notebook"]) } + [(id: "head", types: ["headless"])] },
                            discovered: [], withManifest: [],
                            partial: others + [PartialMatch(imageID: "head", score: 0.5, missing: ["python:x"])])
        var args = FindImagesWithPackagesTool.Args()
        args.python = ["x"]
        args.type = "headless"
        let out = try await tool.handle(args, context: ctx())
        XCTAssertEqual(out.partialMatches.map(\.imageID), ["head"])
    }

    func testAFailedProbeIsNeitherDiscoveredNorACandidate() async throws {
        let tool = findTool(catalogue: { [(id: "ok", types: []), (id: "bad", types: []), (id: "new", types: [])] },
                            discovered: ["ok", "bad"], withManifest: ["ok"])
        let out = try await tool.handle(.init(), context: ctx())
        XCTAssertEqual(out.allDiscovered, ["ok"])
        XCTAssertEqual(out.candidatesToProbe, ["new"])
        XCTAssertNil(out.note)
    }

    func testAnImageListThatCannotBeReadIsSaid() async throws {
        let tool = findTool(catalogue: { throw URLError(.timedOut) }, discovered: ["ok"], withManifest: ["ok"])
        let out = try await tool.handle(.init(), context: ctx())
        XCTAssertEqual(out.coverage.total, 1)
        XCTAssertNotNil(out.note)
    }

    // MARK: - Other tools

    func testOneProbeStreamIsAnsweredWhenTheOtherFails() throws {
        let both = try GetProbeLogsTool.combine(logs: .failure(URLError(.timedOut)), events: .success("ImagePullBackOff"))
        XCTAssertEqual(both.events, "ImagePullBackOff")
        XCTAssertTrue(both.logs.hasPrefix("(could not be read"))
        XCTAssertThrowsError(try GetProbeLogsTool.combine(logs: .failure(URLError(.timedOut)), events: .failure(URLError(.timedOut))))
    }

    func testAnEmptyImageIsRefused() async {
        do {
            _ = try await ClearProbeFailuresTool().plan(.init(image: " "), context: ctx())
            XCTFail("an empty image must not clear every failure")
        } catch {}
        do {
            _ = try await DiscoverImagePackagesTool().plan(.init(image: "  "), context: ctx())
            XCTFail("expected a refusal")
        } catch {}
    }

    // MARK: - The card

    @MainActor
    func testPopularKeepsRecentOrderAndAnImageListedTwiceIsFine() async {
        defer { MockURLProtocol.requestHandler = nil }
        MockURLProtocol.requestHandler = { request in
            let body = #"[{"id":"h/p/alpha:1","types":["notebook"]},{"id":"h/p/zulu:1","types":["notebook"]},{"id":"h/p/zulu:1","types":["notebook"]}]"#
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        let recents = RecentLaunchStore(fileName: "recents-\(UUID().uuidString).json")
        let settings = PortalSettingsService(fileName: "settings-\(UUID().uuidString).json")
        let card = CanfarImagesModel(imageService: ImageService(network: NetworkClient(session: MockURLProtocol.mockSession())),
                                     coordinator: nil, recentLaunchStore: recents,
                                     portalSettingsService: settings, userImages: nil, username: "u")
        await card.reload()
        recents.save(RecentLaunch(name: "a", type: "notebook", image: "h/p/alpha:1", project: "p", resourceType: "flexible", cores: 0, ram: 0))
        recents.save(RecentLaunch(name: "z", type: "notebook", image: "h/p/zulu:1", project: "p", resourceType: "flexible", cores: 0, ram: 0))
        card.selectedTab = .popular
        XCTAssertEqual(card.filteredRows.map(\.id), ["h/p/zulu:1", "h/p/alpha:1"])
        XCTAssertFalse(card.filteredRows.contains(where: \.isUserDefault))
        settings.setDefaultImage("h/p/alpha:1", for: "u")
        XCTAssertEqual(card.filteredRows.filter(\.isUserDefault).map(\.id), ["h/p/alpha:1"])
    }
}
