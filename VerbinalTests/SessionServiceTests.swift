// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

final class SessionServiceTests: XCTestCase {

    private func makeService() -> SessionService {
        SessionService(network: NetworkClient(session: MockURLProtocol.mockSession()))
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    /// The form a request carries; an empty value is kept, so that a field sent empty is seen.
    private nonisolated static func formData(of request: URLRequest) -> [String: String] {
        guard let body = request.httpBody, let str = String(data: body, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for pair in str.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if kv.count == 2 {
                let key = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                let val = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                result[key] = val
            }
        }
        return result
    }

    /// Answers every request with `body`, and keeps the form of the last one.
    private func answer(_ status: Int = 200, _ body: String = #"["sess-1"]"#) -> Locked<[String: String]> {
        let form = Locked([String: String]())
        MockURLProtocol.requestHandler = { request in
            form.set(Self.formData(of: request))
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }
        return form
    }

    /// The form `params` are launched with; the session made is the one answered.
    private func launch(_ params: SessionLaunchParams) async throws -> [String: String] {
        let form = answer()
        let id = try await makeService().launchSession(params)
        XCTAssertEqual(id, "sess-1")
        return form.value
    }

    // MARK: - Registry Prefix

    func testLaunchPrependsRegistryWhenMissing() async throws {
        var params = SessionLaunchParams(type: "contributed", name: "test1", image: "private-test/globus-ft:0.0.2")
        params.cores = 0
        let captured = try await launch(params)

        XCTAssertEqual(captured["image"], "images.canfar.net/private-test/globus-ft:0.0.2")
    }

    /// A port or "localhost" before a "/" names a registry; a tag does not.
    func testLaunchKnowsARegistryByItsPortOrLocalhost() async throws {
        for (asked, sent) in [("localhost/p/a:1", "localhost/p/a:1"), ("reg:5000/p/a:1", "reg:5000/p/a:1"),
                              ("tool:1", "images.canfar.net/tool:1")] {
            let captured = try await launch(SessionLaunchParams(type: "notebook", name: "n", image: asked))
            XCTAssertEqual(captured["image"], sent)
        }
    }

    func testAnEmptyListOfIDsIsNoSessionID() async throws {
        _ = answer(200, "[]")
        let id = try await makeService().launchSession(SessionLaunchParams(type: "notebook", name: "n", image: "p/a:1"))
        XCTAssertNil(id)
    }

    func testAPlainTextAnswerIsTheSessionID() async throws {
        _ = answer(200, "sess-2\n")
        let id = try await makeService().launchSession(SessionLaunchParams(type: "notebook", name: "n", image: "p/a:1"))
        XCTAssertEqual(id, "sess-2")
    }

    func testARefusedLaunchThrows() async {
        for status in [400, 500] {
            _ = answer(status, "no")
            do {
                _ = try await makeService().launchSession(SessionLaunchParams(type: "notebook", name: "n", image: "p/a:1"))
                XCTFail("launched on \(status)")
            } catch let NetworkError.httpError(code, _) {
                XCTAssertEqual(code, status)
            } catch {
                XCTFail("\(status): \(error)")
            }
        }
    }

    func testLaunchKeepsFullRegistryPath() async throws {
        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 0
        let captured = try await launch(params)

        XCTAssertEqual(captured["image"], "images.canfar.net/skaha/notebook:latest")
    }

    // MARK: - Resource Type

    func testFlexibleSendsSharedResourceType() async throws {
        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 0
        params.ram = 0
        let captured = try await launch(params)

        XCTAssertEqual(captured["resourceType"], "shared")
        XCTAssertNil(captured["cores"])
        XCTAssertNil(captured["ram"])
        XCTAssertNil(captured["gpus"])
    }

    func testFixedSendsCustomResourceType() async throws {
        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 4
        params.ram = 8
        params.gpus = 0
        let captured = try await launch(params)

        XCTAssertEqual(captured["resourceType"], "custom")
        XCTAssertEqual(captured["cores"], "4")
        XCTAssertEqual(captured["ram"], "8")
        XCTAssertNil(captured["gpus"]) // gpus=0 should not be sent
    }

    func testFixedWithGPUsSendsGPUs() async throws {
        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 4
        params.ram = 16
        params.gpus = 1
        let captured = try await launch(params)

        XCTAssertEqual(captured["gpus"], "1")
    }
}
