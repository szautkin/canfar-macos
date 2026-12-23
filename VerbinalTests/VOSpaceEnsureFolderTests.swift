// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Plan 36 2.9 (QA P2-1): a folder is asked for before it is made, and one
/// already there is not made again — no 409s, no failed changes.
final class VOSpaceEnsureFolderTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    /// A storage that answers each request with `status(method, path)`, a folder where 200; what was asked is noted.
    private func storage(_ status: @escaping (String, String) -> Int) -> (VOSpaceBrowserService, Locked<[String]>) {
        let asked = Locked<[String]>([])
        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            let path = url.path.components(separatedBy: "/me/").last ?? url.path
            let method = request.httpMethod ?? ""
            asked.withValue { $0.append("\(method) \(path)") }
            let code = status(method, path)
            let body = code == 200 ? Data("""
                <vos:node xmlns:vos="http://www.ivoa.net/xml/VOSpace/v2.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
                uri="vos://cadc.nrc.ca~arc/home/me/.verbinal" xsi:type="vos:ContainerNode"><vos:properties/></vos:node>
                """.utf8) : Data()
            return (HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!, body)
        }
        return (VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession())), asked)
    }

    func testOnlyTheMissingFoldersAreMadeParentsFirst() async throws {
        let (service, asked) = storage { method, path in
            method == "PUT" ? 201 : (path == ".verbinal" ? 200 : 404)
        }
        try await service.ensureFolder(username: "me", path: ".verbinal/exec/inbox")
        XCTAssertEqual(asked.value, ["GET .verbinal", "GET .verbinal/exec", "PUT .verbinal/exec", "PUT .verbinal/exec/inbox"],
                       "the folder that is there is not made; below a new one nothing is asked")
    }

    func testAFolderAlreadyThereIsOnlyAskedFor() async throws {
        let (service, asked) = storage { _, _ in 200 }
        try await service.ensureFolder(username: "me", path: ".verbinal/exec")
        XCTAssertEqual(asked.value, ["GET .verbinal", "GET .verbinal/exec"])
    }

    /// Made by someone else between the question and the make: said, not passed over.
    func testARefusedMakeIsAnError() async {
        let (service, asked) = storage { method, _ in method == "PUT" ? 409 : 404 }
        do {
            try await service.ensureFolder(username: "me", path: "a/b")
            XCTFail("409 is a failure")
        } catch {
            XCTAssertTrue(error is VOSpaceRequestFailure, "\(error)")
        }
        XCTAssertEqual(asked.value, ["GET a", "PUT a"])
    }

    func testAFolderThatCannotBeAskedForIsNotMade() async {
        for code in [403, 500] {
            let (service, asked) = storage { _, _ in code }
            do {
                try await service.ensureFolder(username: "me", path: "a/b")
                XCTFail("\(code) is not a folder missing")
            } catch {
                XCTAssertTrue(asked.value.allSatisfy { $0 == "GET a" }, "nothing is made: \(asked.value)")
            }
        }
    }
}
