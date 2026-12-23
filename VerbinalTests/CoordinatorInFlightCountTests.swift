// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal
@testable import VerbinalKit

/// Coverage for `ImageDiscoveryCoordinator.inFlightCount()` /
/// `inFlightImageIDs()` / `inFlightCountChanges()`.
///
/// 2026-05-19 addition closes the "Close button + visible
/// background-job tracking" pair: the Discovery sheet's footer
/// "Close" now keeps probes running, and `LaunchFormView`'s
/// magnifier icon shows a numeric badge bound to this stream so the
/// user retains awareness of in-flight work after dismissing the
/// sheet. Pinning the stream + getter contract here so future
/// changes can't silently regress the badge to "always 0".
final class CoordinatorInFlightCountTests: XCTestCase {

    private var tempDir: URL!

    override func setUp() async throws {
        try await super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("InFlightTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir { try? FileManager.default.removeItem(at: tempDir) }
        try await super.tearDown()
    }

    // MARK: - Helpers

    private func makeCoord(
        completeAfterPolls: Int = 0
    ) -> (ImageDiscoveryCoordinator,
          ImageDiscoveryCoordinatorTests.MockHeadless,
          ImageDiscoveryCoordinatorTests.MockVOSpace) {
        let store = JSONManifestStore(directory: tempDir)
        let headless = ImageDiscoveryCoordinatorTests.MockHeadless()
        headless.completeAfterPolls = completeAfterPolls
        let vospace = ImageDiscoveryCoordinatorTests.MockVOSpace()
        // Mirror the realistic probe: the list the job writes is where
        // the coordinator looks for it after the job ends.
        vospace.fileContents[DiscoveryFixtures.manifestPath("test:1")] = DiscoveryFixtures.manifest("test:1")
        let coord = ImageDiscoveryCoordinator(
            store: store,
            headless: headless,
            vospace: vospace,
            username: "testuser",
            probeJobTimeout: 5.0,
            pollInterval: 0.01,
            imageTypesLookup: { _ in ["headless"] }
        )
        return (coord, headless, vospace)
    }

    // MARK: - Synchronous getters

    /// A freshly-built coordinator with nothing in flight reports
    /// zero. Pin so the LaunchFormView magnifier badge isn't
    /// surprised at startup.
    func testInitialCountIsZero() async {
        let (coord, _, _) = makeCoord()
        let count = await coord.inFlightCount()
        XCTAssertEqual(count, 0)
    }

    /// `inFlightImageIDs()` returns an empty array, sorted (no
    /// sentinel value).
    func testInitialImageIDsIsEmpty() async {
        let (coord, _, _) = makeCoord()
        let ids = await coord.inFlightImageIDs()
        XCTAssertTrue(ids.isEmpty)
    }

    // MARK: - Stream contract

    /// Subscribing yields the current count immediately. The badge
    /// renders correctly on first paint without waiting for a
    /// mutation.
    func testStreamYieldsInitialValueImmediately() async throws {
        let (coord, _, _) = makeCoord()
        let collector = StreamCollector()
        let consumer = Task {
            for await count in coord.inFlightCountChanges() {
                await collector.append(count)
            }
        }
        defer { consumer.cancel() }
        try await eventually("the first count") { await collector.count() >= 1 }
        let seen = await collector.snapshot()
        XCTAssertEqual(seen.first, 0, "first yield must be the initial inFlight count (0)")
    }

    /// End-to-end: subscribe, launch a probe, let it complete and confirm
    /// the stream said 1 and then 0. The stream keeps every value, so the
    /// order holds however fast the job ends.
    func testStreamReflectsLaunchAndCompletion() async throws {
        let (coord, headless, _) = makeCoord(completeAfterPolls: 5)
        let collector = StreamCollector()
        let consumer = Task {
            for await count in coord.inFlightCountChanges() {
                await collector.append(count)
            }
        }
        defer { consumer.cancel() }

        // Let the initial yield (0) land.
        try await eventually("the first count") { await collector.count() >= 1 }

        let manifest = try await coord.discover("test:1")
        XCTAssertEqual(manifest.imageID, "test:1")
        XCTAssertEqual(headless.launchCalls.count, 1, "a job was launched")

        try await eventually("the count back to 0") {
            let s = await collector.snapshot()
            return s.contains(1) && s.last == 0
        }
        let seen = await collector.snapshot()
        XCTAssertEqual(seen, [0, 1, 0])
    }

    /// `.onTermination` must drop the consumer-side continuation
    /// when the stream's caller goes away.
    func testStreamCleansUpOnTermination() async throws {
        let (coord, _, _) = makeCoord()
        let collector = StreamCollector()
        let consumer = Task {
            for await count in coord.inFlightCountChanges() {
                await collector.append(count)
            }
        }
        defer { consumer.cancel() }
        try await eventually("the first count") { await collector.count() >= 1 }
        XCTAssertEqual(coord.inFlightBroadcast.listenerCount, 1)

        consumer.cancel()
        try await eventually("the listener dropped") { coord.inFlightBroadcast.listenerCount == 0 }
        let values = await collector.snapshot()
        XCTAssertEqual(values, [0])
    }

    // MARK: - Test utilities

    /// Thread-safe ordered collector. Tests spawn a Task that
    /// pushes to this from inside the stream consumer; the test
    /// body reads via `snapshot()` without sharing mutable state
    /// across actor boundaries (which would trip Swift 6's
    /// captured-var rules).
    private actor StreamCollector {
        private var values: [Int] = []
        func append(_ v: Int) { values.append(v) }
        func snapshot() -> [Int] { values }
        func count() -> Int { values.count }
    }
}
