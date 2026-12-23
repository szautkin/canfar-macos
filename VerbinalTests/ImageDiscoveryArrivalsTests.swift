// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal
@testable import VerbinalKit

/// Plan 40 step 4: an open discovery sheet hears the package lists a new
/// device's sync brings, without a reopen, and cheaply — the rows at most
/// once a second, the filters (a `List` of thousands of rows) once.
@MainActor
final class ImageDiscoveryArrivalsTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("arrivals-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func coordinator() -> ImageDiscoveryCoordinator {
        ImageDiscoveryCoordinator(store: JSONManifestStore(directory: directory),
                                  headless: ImageDiscoveryCoordinatorTests.MockHeadless(),
                                  vospace: ImageDiscoveryCoordinatorTests.MockVOSpace(), username: "me")
    }

    private nonisolated func list(_ imageID: String, packages: [String], schema: Int = ProbeScript.schemaVersion) -> Data {
        ImageDiscoveryCoordinatorTests.manifestJSON(imageID: imageID, packages: packages, schema: schema)
    }

    private func images(_ ids: [String]) -> [ParsedImage] {
        ids.map { ImageParser.parse(RawImage(id: $0, types: ["notebook"])) }
    }

    private func until(_ seconds: TimeInterval, _ done: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !done(), Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
    }

    func testAnOpenSheetHearsAListArriveAndItsPackagesOnceTheyStop() async throws {
        let coordinator = coordinator()
        let model = ImageDiscoveryModel(coordinator: coordinator)
        let ids = ["images.canfar.net/skaha/astroml:24.07", "images.canfar.net/skaha/casa:6.6"]
        // Listening from here: the stream holds what comes before it is read.
        await model.onAppear(catalogue: images(ids))
        XCTAssertEqual(model.rowStates[ids[0]], .neverDiscovered)

        _ = await coordinator.importManifest(list(ids[0], packages: ["astropy"]))
        try await until(3) { if case .discovered = model.rowStates[ids[0]] { true } else { false } }
        guard case .discovered = model.rowStates[ids[0]] else { return XCTFail("the row did not turn") }
        XCTAssertFalse(model.allPackages.python.contains("astropy"), "the filters wait for the lists to stop")
        try await until(4) { model.allPackages.python.contains("astropy") }
        XCTAssertTrue(model.allPackages.python.contains("astropy"))
        XCTAssertEqual(model.filterUpdates, 1)
    }

    func testThreeHundredListsChangeTheFiltersOnceAndTheRowsAtMostOnceASecond() async throws {
        let coordinator = coordinator()
        let model = ImageDiscoveryModel(coordinator: coordinator)
        let ids = (1...300).map { "images.canfar.net/skaha/image-\($0):1.0" }
        await model.onAppear(catalogue: images(ids))
        let started = Date()
        for (index, id) in ids.enumerated() {
            _ = await coordinator.importManifest(list(id, packages: ["package-\(index)", "numpy"]))
        }
        try await until(30) { model.filterUpdates == 1 }
        let seconds = Date().timeIntervalSince(started)
        XCTAssertEqual(model.filterUpdates, 1, "the filters once, when the lists stopped")
        XCTAssertLessThanOrEqual(model.rowUpdates, Int(seconds.rounded(.up)) + 1, "the rows at most once a second")
        XCTAssertEqual(model.rowStates.values.filter { if case .discovered = $0 { true } else { false } }.count, 300)
        XCTAssertEqual(model.allPackages.python.count, 301)
    }

    func testAClosedSheetDoesNothing() async throws {
        let coordinator = coordinator()
        let model = ImageDiscoveryModel(coordinator: coordinator)
        let id = "images.canfar.net/skaha/astroml:24.07"
        await model.onAppear(catalogue: images([id]))
        model.onDisappear()
        try await Task.sleep(for: .milliseconds(100))
        _ = await coordinator.importManifest(list(id, packages: ["astropy"]))
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(model.rowStates[id], .neverDiscovered, "closed: it reads the cache when it opens again")
        XCTAssertEqual(model.rowUpdates, 0)
    }

    /// The discovery sheet for `ids` in a window, and the words on it.
    private func sheet(_ model: ImageDiscoveryModel, _ ids: [String]) async -> (NSWindow, () throws -> [String]) {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 900, height: 600), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ImageDiscoverySheet(model: model, onPick: { _ in }, catalogue: images(ids))
            .uiWindowPlace(.main))
        window.makeKeyAndOrderFront(nil)
        let source = AXElementSource(screenName: { _, _, _ in "discovery" })
        await source.ready()
        return (window, {
            let snapshot = source.snapshot()
            let ref = try XCTUnwrap(snapshot.windows.first { $0.number == window.windowNumber })
            return snapshot.elements(in: ref.index).compactMap(\.name)
        })
    }

    /// Waits for `names` to hold `enough`, and gives what they were then.
    private func words(_ names: () throws -> [String], until enough: ([String]) -> Bool) async throws -> [String] {
        var shown = try names()
        let deadline = Date().addingTimeInterval(10)
        while !enough(shown), Date() < deadline {
            try await Task.sleep(for: .milliseconds(100))
            shown = try names()
        }
        return shown
    }

    /// On screen: the header's count follows the lists as they come.
    func testTheHeaderCountsTheListsAsTheyCome() async throws {
        try await AXReadable.require()
        let coordinator = coordinator()
        let model = ImageDiscoveryModel(coordinator: coordinator)
        let ids = ["images.canfar.net/skaha/astroml:24.07", "images.canfar.net/skaha/casa:6.6"]
        let (window, names) = await sheet(model, ids)
        defer { window.contentView = nil; window.close() }
        func header(_ count: Int) async throws -> [String] {
            let expected = "Discovered \(count) of 2 images"
            return try await words(names) { $0.contains(expected) }.filter { $0.hasPrefix("Discovered") }
        }
        var shown = try await header(0)
        XCTAssertEqual(shown, ["Discovered 0 of 2 images"])
        _ = await coordinator.importManifest(list(ids[0], packages: ["astropy"]))
        shown = try await header(1)
        XCTAssertEqual(shown, ["Discovered 1 of 2 images"])
    }

    /// On screen (plan 40 step 5): a row whose list an older probe made says
    /// so — another device's, from before its probe looked for everything.
    func testARowFromAnOlderProbeSaysSo() async throws {
        try await AXReadable.require()
        let coordinator = coordinator()
        let model = ImageDiscoveryModel(coordinator: coordinator)
        let ids = ["images.canfar.net/skaha/astroml:24.07"]
        let (window, names) = await sheet(model, ids)
        defer { window.contentView = nil; window.close() }
        // The sheet is up and listening before the list comes.
        _ = try await words(names) { $0.contains("Discovered 0 of 1 images") }
        _ = await coordinator.importManifest(list(ids[0], packages: ["astropy"], schema: 3))
        let expected = "From an older probe: Re-run for the full package list"
        let shown = try await words(names) { $0.contains(expected) }
        XCTAssertTrue(shown.contains(expected), "\(shown)")
    }
}
