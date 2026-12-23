// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Found reading handout 72's report (2026-11-18): every download from
/// storage went to the temporary folder under its bare name, and the next
/// download of a file with that name — from another folder, or the project's
/// read that deletes its copy after — replaced or deleted the copy a viewer
/// had open, and the copy's `vos:` identity moved to the other file. Each
/// download has a folder of its own now, keeping its name.
final class VOSpaceDownloadPlaceTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testTwoFilesOfOneNameAreTwoCopiesEachItsOwn() async throws {
        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            let folder = url.deletingLastPathComponent().lastPathComponent
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("from \(folder)".utf8))
        }
        let service = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        let a = try await service.downloadFile(username: "me", path: "A/spectrum.fits")
        defer { VOSpaceBrowserService.discard(a.tempURL) }
        let b = try await service.downloadFile(username: "me", path: "B/spectrum.fits")
        defer { VOSpaceBrowserService.discard(b.tempURL) }

        XCTAssertEqual(a.tempURL.lastPathComponent, "spectrum.fits", "its own name, as a viewer shows it")
        XCTAssertEqual(b.tempURL.lastPathComponent, "spectrum.fits")
        XCTAssertNotEqual(a.tempURL.standardizedFileURL, b.tempURL.standardizedFileURL)
        XCTAssertEqual(try String(contentsOf: a.tempURL, encoding: .utf8), "from A", "the first is not replaced by the second")
        XCTAssertEqual(try String(contentsOf: b.tempURL, encoding: .utf8), "from B")

        VOSpaceBrowserService.discard(b.tempURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.tempURL.deletingLastPathComponent().path), "read and let go: its folder too")
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.tempURL.path), "and the other copy stays")
    }

    /// The sync's and the projects' reads take a file's bytes and let the copy go.
    func testAReadLeavesNoCopyAndNoOtherCopyIsTouched() async throws {
        // This run's own words: a copy that holds them is one this read left.
        let mark = UUID().uuidString
        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            let folder = url.deletingLastPathComponent().lastPathComponent
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data("from \(folder) \(mark)".utf8))
        }
        let service = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        let open = try await service.downloadFile(username: "me", path: "A/project.json")
        defer { VOSpaceBrowserService.discard(open.tempURL) }
        let read = try await VOSpaceStorageRemote(vospace: service, username: "me").read("B/project.json")
        XCTAssertEqual(String(decoding: read, as: UTF8.self), "from B \(mark)")
        XCTAssertEqual(try String(contentsOf: open.tempURL, encoding: .utf8), "from A \(mark)", "the copy open is as it was")

        let temporary = FileManager.default.temporaryDirectory
        let left = try FileManager.default.contentsOfDirectory(atPath: temporary.path)
            .filter { $0.hasPrefix(VOSpaceBrowserService.downloadFolderPrefix) }
            .map { temporary.appendingPathComponent($0).appendingPathComponent("project.json") }
            .filter { (try? String(contentsOf: $0, encoding: .utf8)) == "from B \(mark)" }
        XCTAssertEqual(left, [], "the read's copy is let go")
    }
}
