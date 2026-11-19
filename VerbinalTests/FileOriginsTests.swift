// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import os
import VerbinalKit
@testable import Verbinal

/// A storage file's every copy here is known by where it is there (`vos:`),
/// across launches; a copy no longer on this Mac is let go at the next
/// launch, so the list does not grow with each read (found 2026-11-18).
@MainActor
final class FileOriginsTests: XCTestCase {
    func testACopyIsKnownAcrossLaunchesUntilItIsGone() throws {
        let persistence = DiskPersistence<[String: String]>(
            subdirectory: "VerbinalTests", fileName: "file_origins-\(UUID().uuidString).json",
            logger: Logger(subsystem: "test", category: "origins"))
        defer { if let url = persistence.fileURL { try? FileManager.default.removeItem(at: url) } }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("origins-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = folder.appendingPathComponent("a.fits"), gone = folder.appendingPathComponent("b.fits")
        try Data("a".utf8).write(to: kept)
        try Data("b".utf8).write(to: gone)

        let first = FileOrigins(persistence: persistence)
        first.noteFromStorage(kept, path: "A/a.fits")
        first.noteFromStorage(gone, path: "B/b.fits")
        try FileManager.default.removeItem(at: gone)

        let next = FileOrigins(persistence: persistence)
        XCTAssertEqual(next.identity(of: kept), FileOrigins.storageIdentity("A/a.fits"), "known after a launch")
        XCTAssertEqual(next.identity(of: gone), FileIdentity.key(gone), "a copy gone is let go")
        guard case .value(let stored) = persistence.readResult() else { return XCTFail("kept on disk") }
        XCTAssertEqual(Array(stored.values), ["vos:A/a.fits"], "and the file says so")
    }

    func testAStoragePathAndItsIdentityAreOneSpelling() {
        XCTAssertEqual(FileOrigins.storageIdentity("Verbinal-Analysis/P/x.ecsv"), "vos:Verbinal-Analysis/P/x.ecsv")
        XCTAssertEqual(FileOrigins.storagePath(FileOrigins.storageIdentity("Verbinal-Analysis/P/x.ecsv")), "Verbinal-Analysis/P/x.ecsv")
        XCTAssertNil(FileOrigins.storagePath("caom:ivo://cadc.nrc.ca/HST?a/b/x.fits"))
        XCTAssertNil(FileOrigins.storagePath("/Users/me/x.fits"))
    }
}
