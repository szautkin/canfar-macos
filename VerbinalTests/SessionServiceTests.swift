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

    private func capturedFormData(from request: URLRequest) -> [String: String] {
        guard let body = request.httpBody ?? readBodyStream(request),
              let str = String(data: body, encoding: .utf8) else { return [:] }
        var result: [String: String] = [:]
        for pair in str.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                let key = String(kv[0]).removingPercentEncoding ?? String(kv[0])
                let val = String(kv[1]).removingPercentEncoding ?? String(kv[1])
                result[key] = val
            }
        }
        return result
    }

    private func readBodyStream(_ request: URLRequest) -> Data? {
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buf.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buf, maxLength: 4096)
            guard read > 0 else { break }
            data.append(buf, count: read)
        }
        return data
    }

    // MARK: - Registry Prefix

    func testLaunchPrependsRegistryWhenMissing() async throws {
        let service = makeService()
        var captured: [String: String] = [:]

        MockURLProtocol.requestHandler = { request in
            captured = self.capturedFormData(from: request)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"["sess-1"]"#.utf8))
        }

        var params = SessionLaunchParams(type: "contributed", name: "test1", image: "private-test/globus-ft:0.0.2")
        params.cores = 0
        _ = try await service.launchSession(params)

        XCTAssertEqual(captured["image"], "images.canfar.net/private-test/globus-ft:0.0.2")
    }

    /// A port or "localhost" before a "/" names a registry; a tag does not.
    func testLaunchKnowsARegistryByItsPortOrLocalhost() async throws {
        let service = makeService()
        var captured: [String: String] = [:]
        MockURLProtocol.requestHandler = { request in
            captured = self.capturedFormData(from: request)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"["sess-1"]"#.utf8))
        }
        for (asked, sent) in [("localhost/p/a:1", "localhost/p/a:1"), ("reg:5000/p/a:1", "reg:5000/p/a:1"),
                              ("tool:1", "images.canfar.net/tool:1")] {
            _ = try await service.launchSession(SessionLaunchParams(type: "notebook", name: "n", image: asked))
            XCTAssertEqual(captured["image"], sent)
        }
    }

    func testAnEmptyListOfIDsIsNoSessionID() async throws {
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("[]".utf8))
        }
        let id = try await makeService().launchSession(SessionLaunchParams(type: "notebook", name: "n", image: "p/a:1"))
        XCTAssertNil(id)
    }

    func testLaunchKeepsFullRegistryPath() async throws {
        let service = makeService()
        var captured: [String: String] = [:]

        MockURLProtocol.requestHandler = { request in
            captured = self.capturedFormData(from: request)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"["sess-1"]"#.utf8))
        }

        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 0
        _ = try await service.launchSession(params)

        XCTAssertEqual(captured["image"], "images.canfar.net/skaha/notebook:latest")
    }

    // MARK: - Resource Type

    func testFlexibleSendsSharedResourceType() async throws {
        let service = makeService()
        var captured: [String: String] = [:]

        MockURLProtocol.requestHandler = { request in
            captured = self.capturedFormData(from: request)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"["sess-1"]"#.utf8))
        }

        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 0
        params.ram = 0
        _ = try await service.launchSession(params)

        XCTAssertEqual(captured["resourceType"], "shared")
        XCTAssertNil(captured["cores"])
        XCTAssertNil(captured["ram"])
        XCTAssertNil(captured["gpus"])
    }

    func testFixedSendsCustomResourceType() async throws {
        let service = makeService()
        var captured: [String: String] = [:]

        MockURLProtocol.requestHandler = { request in
            captured = self.capturedFormData(from: request)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"["sess-1"]"#.utf8))
        }

        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 4
        params.ram = 8
        params.gpus = 0
        _ = try await service.launchSession(params)

        XCTAssertEqual(captured["resourceType"], "custom")
        XCTAssertEqual(captured["cores"], "4")
        XCTAssertEqual(captured["ram"], "8")
        XCTAssertNil(captured["gpus"]) // gpus=0 should not be sent
    }

    func testFixedWithGPUsSendsGPUs() async throws {
        let service = makeService()
        var captured: [String: String] = [:]

        MockURLProtocol.requestHandler = { request in
            captured = self.capturedFormData(from: request)
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"["sess-1"]"#.utf8))
        }

        var params = SessionLaunchParams(type: "notebook", name: "nb1", image: "images.canfar.net/skaha/notebook:latest")
        params.cores = 4
        params.ram = 16
        params.gpus = 1
        _ = try await service.launchSession(params)

        XCTAssertEqual(captured["gpus"], "1")
    }
}
