// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The names CANFAR storage can take (plan 55 2.9, found live 2026-11-09):
/// a space, "[" or "]" is answered 500, a letter outside ASCII 400, and a
/// ";" cuts the path — so Verbinal makes no such name, and refuses to write
/// one before asking.
final class StorageNameTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testWhatStorageTookAndRefusedWhenAsked() {
        // Each answered 404 — a name it took — when asked for live.
        for name in ["probe_a-b.c", "a(b)+c", "a&b=c@d!e$f*g~h", "jw01558-o002_t004_miri_ch3-short_x1d.fits", "a,b"] {
            XCTAssertNil(StorageName.problem(name), name)
        }
        // 500, 400, or the path cut short. "a#b" was in the list above: read
        // live, it answered 404 as "a" would, which said nothing of the name;
        // written live, "qa79#hash.txt" became "qa79" (QA 79, 79-T-3).
        for name in ["NGC 6720 North", "a[b]", "Nébuleuse", "a;b", "a?b", "50%", "tab\there", "line\nbreak", "a#b"] {
            XCTAssertNotNil(StorageName.problem(name), name)
        }
        XCTAssertTrue(StorageName.problem("NGC 6720 North")?.contains("NGC 6720 North") == true, "it says which name")
    }

    func testANameMadeFromATitleIsOneStorageTakes() {
        XCTAssertEqual(StorageName.safe("NGC 6720 North"), "NGC_6720_North")
        XCTAssertEqual(StorageName.safe("Nébuleuse de l'Anneau"), "Nebuleuse_de_l_Anneau")
        XCTAssertEqual(StorageName.safe("  HD  140283 [a] ; b "), "HD_140283_a_b")
        XCTAssertEqual(StorageName.safe("..hidden"), "hidden")
        XCTAssertEqual(StorageName.safe("TOI-1235.01 (b)+c"), "TOI-1235.01_(b)+c", "what storage takes stays")
        XCTAssertEqual(StorageName.safe(" [ ] "), "")
        for title in ["NGC 6720 North", "α Ori", "M31 / disk : 2", "Ж-star"] {
            XCTAssertNil(StorageName.problem(StorageName.safe(title)), title)
        }
    }

    func testTheStorageClientRefusesSuchANameBeforeAsking() async throws {
        var asked: [String] = []
        MockURLProtocol.requestHandler = { request in
            asked.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")")
            return (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data())
        }
        let service = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        do {
            try await service.createFolder(username: "me", parentPath: "Verbinal-Analysis", folderName: "NGC 6720 North")
            XCTFail("a space")
        } catch VOSpaceError.unsafeName(let why) {
            XCTAssertTrue(why.contains("NGC 6720 North"), why)
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("storage-name-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try await service.uploadFile(username: "me", remotePath: "Verbinal-Analysis/NGC 6720 North/project.json", fileURL: file)
            XCTFail("a folder with a space")
        } catch VOSpaceError.unsafeName {}
        XCTAssertEqual(asked, [], "storage is not asked: it would answer 500, three times over")
        XCTAssertFalse(RetryingStorageRemote.isPassing(VOSpaceError.unsafeName("")), "not asked again")
    }

    func testAFolderIsMadeWithItsURIEncodedAsItsURLIs() async throws {
        var body = ""
        MockURLProtocol.requestHandler = { request in
            if request.httpMethod == "PUT", let stream = request.httpBodyStream {
                stream.open()
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buffer, maxLength: buffer.count)
                    if read <= 0 { break }
                    data.append(buffer, count: read)
                }
                stream.close()
                body = String(decoding: data, as: UTF8.self)
            } else if let data = request.httpBody {
                body = String(decoding: data, as: UTF8.self)
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: nil)!, Data())
        }
        let service = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        try await service.createFolder(username: "me", parentPath: "", folderName: "run(2)")
        XCTAssertTrue(body.contains("vos://cadc.nrc.ca~arc/home/me/run(2)"), body)
        // "run#2" was the name here, its URI written run%232. Storage takes
        // "#" for a URI's fragment, encoded or not (QA 79, 79-T-3): refused.
        body = ""
        do {
            try await service.createFolder(username: "me", parentPath: "", folderName: "run#2")
            XCTFail("a # in a folder's name")
        } catch VOSpaceError.unsafeName {}
        XCTAssertEqual(body, "", "storage is not asked")
    }
}
