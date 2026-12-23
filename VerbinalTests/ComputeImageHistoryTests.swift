// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import os
import VerbinalKit
import XCTest
@testable import Verbinal

/// The compute images used, to go back to one (the person, 2026-11-10: "a
/// small history of the images used in the app"; the image entered is the
/// default, option a).
@MainActor
final class ComputeImageHistoryTests: XCTestCase {
    private let execution = "images.canfar.net/private-test/verbinal-execution:0.0.2"
    private let openscience = "images.canfar.net/astroai/openscience:latest"
    private let day: TimeInterval = 86_400

    private func persistence(_ folder: String) -> DiskPersistence<[ComputeImageHistory.Entry]> {
        DiskPersistence(subdirectory: folder, fileName: "compute_images.json", logger: Logger(subsystem: "tests", category: "images"))
    }

    func testTheNewestFirstAtMostFiveAndALateUseMovesNothingBack() {
        let history = ComputeImageHistory(persistence: nil)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        for index in 0..<7 { history.used("images.canfar.net/p/image-\(index):1", at: start + Double(index) * day) }
        XCTAssertEqual(history.entries.count, ComputeImageHistory.most)
        XCTAssertEqual(history.entries.first?.image, "images.canfar.net/p/image-6:1")
        XCTAssertFalse(history.entries.contains { $0.image.contains("image-0") }, "the oldest goes")

        history.used("images.canfar.net/p/image-6:1", at: start)
        XCTAssertEqual(history.entries.first?.lastUsed, start + 6 * day, "a use read late does not move it back")
        history.used("  ")
        XCTAssertEqual(history.entries.count, ComputeImageHistory.most, "no image, no entry")
    }

    func testTheDefaultIsFirstUsedOrNot() {
        let history = ComputeImageHistory(persistence: nil)
        let used = Date(timeIntervalSince1970: 1_800_000_000)
        history.used(openscience, at: used)
        history.used(execution, at: used + day)
        XCTAssertEqual(history.listed(default: openscience).map(\.image), [openscience, execution])
        XCTAssertEqual(history.listed(default: openscience).map(\.isDefault), [true, false])
        let fresh = "images.canfar.net/p/new:1"
        XCTAssertEqual(history.listed(default: fresh).first, .init(image: fresh, lastUsed: nil, isDefault: true),
                       "entered, not run on yet")
        XCTAssertEqual(history.listed(default: "").map(\.isDefault), [false, false], "a new person: no default, never one of these")
    }

    func testItIsFilledFromTheRunsOnceThenKept() {
        let place = "VerbinalTests-\(UUID().uuidString)"
        let folder = persistence(place).fileURL?.deletingLastPathComponent()
        addTeardownBlock { if let folder { try? FileManager.default.removeItem(at: folder) } }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let seeded = ComputeImageHistory(persistence: persistence(place), seed: {
            [(image: self.openscience, at: start), (image: self.execution, at: start + self.day), (image: self.openscience, at: start - self.day)]
        })
        XCTAssertEqual(seeded.entries.map(\.image), [execution, openscience])
        XCTAssertEqual(seeded.entries.last?.lastUsed, start, "its latest run")

        let again = ComputeImageHistory(persistence: persistence(place), seed: {
            XCTFail("kept: the runs are not read again")
            return []
        })
        XCTAssertEqual(again.entries, seeded.entries)
    }

    func testRecentSaysEachImageAndADriftIsSaid() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let entry = ComputeImageHistory.Listed(image: execution, lastUsed: now - 3600, isDefault: true)
        let line = ComputeImageHistoryMenu.line(entry, runningNow: execution, now: now)
        XCTAssertTrue(line.hasPrefix("verbinal-execution:0.0.2 — default · running now · used "), line)
        XCTAssertEqual(ComputeImageHistoryMenu.line(.init(image: openscience, lastUsed: nil, isDefault: false), runningNow: nil),
                       "openscience:latest")

        XCTAssertNil(ComputeImageHistory.drift(running: execution, chosen: execution))
        XCTAssertNil(ComputeImageHistory.drift(running: nil, chosen: execution), "no session")
        XCTAssertEqual(ComputeImageHistory.drift(running: execution, chosen: openscience), "Your compute session runs verbinal-execution:0.0.2 now and keeps it until it is stopped; the next one starts on this image.")
    }

    /// Get Ready lists an image used before even when Image Discovery
    /// never looked inside it.
    func testGetReadyListsTheImagesUsedBeforeUnderYours() {
        let older = "images.canfar.net/p/old:1"
        let listed = AnalysisImageSuggestion.ranked([], current: openscience, used: [execution],
                                                    history: [execution, openscience, older])
        XCTAssertEqual(listed.map(\.image), [openscience, execution, older])
        XCTAssertNil(listed.last?.report, "not looked inside: it says so")
        let groups = AnalysisImageSuggestion.groups(listed + [.init(image: "images.canfar.net/p/never:1", report: nil, isCurrent: false)])
        XCTAssertEqual(groups.yours.map(\.image), [openscience])
        XCTAssertEqual(groups.usedBefore.map(\.image), [execution, older], "the newest first, not among the suggestions")
        XCTAssertEqual(groups.suggested.map(\.image), ["images.canfar.net/p/never:1"])
    }

    /// What readiness is said about: the image a live session runs, else none.
    func testTheImageNowIsTheLiveSessionsOnly() async {
        for (status, expected) in [("Running", execution), ("Pending", execution), ("Terminating", nil), ("Failed", nil)] {
            let service = RemoteComputeService(
                runs: ComputeRunStore(persistence: nil),
                sessions: FakeComputeSessions([.compute(id: "s1", status: status, image: execution)]), files: FakeComputeFiles(),
                username: { "me" }, configuration: { .init(image: self.openscience, cores: 1, ram: 1) }, registryAuth: { nil })
            let model = RemoteComputeModel(service: service)
            XCTAssertFalse(model.hasRead, "not known before the session is read")
            await model.refresh(quiet: true)
            XCTAssertTrue(model.hasRead)
            XCTAssertEqual(model.liveImage, expected, status)
        }
        // A read that fails ends the wait too: readiness falls back to the image chosen.
        let signedOut = RemoteComputeModel(service: RemoteComputeService(
            runs: ComputeRunStore(persistence: nil), sessions: FakeComputeSessions(), files: FakeComputeFiles(),
            username: { "" }, configuration: { .init(image: self.openscience, cores: 1, ram: 1) }, registryAuth: { nil }))
        await signedOut.refresh(quiet: true)
        XCTAssertTrue(signedOut.hasRead)
        XCTAssertNil(signedOut.liveImage)
    }
}
