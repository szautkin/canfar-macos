// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

final class NetworkClientTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private func makeClient() -> NetworkClient {
        NetworkClient(session: MockURLProtocol.mockSession())
    }

    private func okResponse(
        url: String = "https://example.com",
        data: Data = Data()
    ) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: URL(string: url)!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (response, data)
    }

    private func errorResponse(
        statusCode: Int,
        body: String = ""
    ) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: URL(string: "https://example.com")!,
            statusCode: statusCode,
            httpVersion: nil,
            headerFields: nil
        )!
        return (response, Data(body.utf8))
    }

    // MARK: - Auth Header

    func testGetRequestIncludesBearerTokenForTrustedHost() async throws {
        // The default trusted host list includes CADC + CANFAR. Issue the
        // request to a CADC host so the token attaches.
        let client = makeClient()
        await client.setToken("test-token-123")

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer test-token-123"
            )
            return self.okResponse(data: Data("ok".utf8))
        }

        _ = try await client.get("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync")
    }

    func testGetRequestWithoutTokenHasNoAuthHeader() async throws {
        let client = makeClient()

        MockURLProtocol.requestHandler = { request in
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            return self.okResponse(data: Data("ok".utf8))
        }

        _ = try await client.get("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync")
    }

    func testGetRequestWithdrawsTokenFromUntrustedHost() async throws {
        // Critical security behaviour: a CADC token MUST NOT travel to a
        // third-party host (e.g., a DataLink response that points to a
        // partner archive).
        let client = makeClient()
        await client.setToken("test-token-123")

        MockURLProtocol.requestHandler = { request in
            XCTAssertNil(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer token leaked to non-CADC host"
            )
            return self.okResponse(data: Data("ok".utf8))
        }

        _ = try await client.get("https://example.com/somewhere")
    }

    func testIsTrustedAuthHostMatchesSubdomains() async {
        let client = makeClient()
        let trusted1 = await client.isTrustedAuthHost("ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca")
        let trusted2 = await client.isTrustedAuthHost("ws-uv.canfar.net")
        let untrusted = await client.isTrustedAuthHost("example.com")
        let untrusted2 = await client.isTrustedAuthHost("evil-cadc-ccda.hia-iha.nrc-cnrc.gc.ca")
        let nilHost = await client.isTrustedAuthHost(nil)
        XCTAssertTrue(trusted1)
        XCTAssertTrue(trusted2)
        XCTAssertFalse(untrusted)
        XCTAssertFalse(untrusted2, "Suffix matching must require dot boundary")
        XCTAssertFalse(nilHost)
    }

    func testIsTrustedAuthHostMatchesExactAndDottedSuffix() async {
        let client = NetworkClient(
            session: MockURLProtocol.mockSession(),
            trustedAuthHostSuffixes: ["canfar.net"]
        )
        let exact = await client.isTrustedAuthHost("canfar.net")
        let dotted = await client.isTrustedAuthHost("ws-uv.canfar.net")
        let nonBoundary = await client.isTrustedAuthHost("evilcanfar.net")
        XCTAssertTrue(exact, "Exact host must match its own suffix entry")
        XCTAssertTrue(dotted, "Dotted-subdomain host must match")
        XCTAssertFalse(nonBoundary, "Match must require a dot boundary, not a bare string suffix")
    }

    func testIsTrustedAuthHostFalseForEmptyAllowList() async {
        let client = NetworkClient(
            session: MockURLProtocol.mockSession(),
            trustedAuthHostSuffixes: []
        )
        // Empty allow-list means "trust nothing" — the safe default.
        let trusted = await client.isTrustedAuthHost("ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca")
        let nilHost = await client.isTrustedAuthHost(nil)
        XCTAssertFalse(trusted, "Empty allow-list must not trust any host")
        XCTAssertFalse(nilHost, "nil host is never trusted")
    }

    func testTokenAttachmentTracksTrustedHostListUpdates() async throws {
        // Same host, two allow-list states: the token must attach only while
        // the host is on the list, demonstrating that setTrustedAuthHostSuffixes
        // is reflected by subsequent requests.
        let client = NetworkClient(
            session: MockURLProtocol.mockSession(),
            trustedAuthHostSuffixes: []
        )
        await client.setToken("tok-list-update")
        let host = "https://service.example.com/api"

        // Before: host not on the (empty) allow-list → no Authorization.
        MockURLProtocol.requestHandler = { request in
            XCTAssertNil(
                request.value(forHTTPHeaderField: "Authorization"),
                "Token must be withheld while host is untrusted"
            )
            return self.okResponse(url: host)
        }
        _ = try await client.get(host)

        // After: add the host's suffix → token now attaches.
        await client.setTrustedAuthHostSuffixes(["example.com"])
        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer tok-list-update",
                "Token must attach once host becomes trusted"
            )
            return self.okResponse(url: host)
        }
        _ = try await client.get(host)
    }

    func testConfigureSetsTokenAndHostsAtomically() async throws {
        let client = NetworkClient(
            session: MockURLProtocol.mockSession(),
            trustedAuthHostSuffixes: []
        )
        await client.configure(
            token: "tok-configured",
            trustedAuthHostSuffixes: ["example.com"]
        )

        let token = await client.token
        let hosts = await client.trustedAuthHostSuffixes
        XCTAssertEqual(token, "tok-configured")
        XCTAssertEqual(hosts, ["example.com"])

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer tok-configured"
            )
            return self.okResponse(url: "https://api.example.com/x")
        }
        _ = try await client.get("https://api.example.com/x")
    }

    func testConcurrentSetTokenAndRequestLeaveConsistentState() async throws {
        // Hammer the actor with interleaved setToken writes and requests.
        // The actor serializes every call, so the token a request stamps is
        // always one of the values written (never a torn/partial value), and
        // the client's final token reflects the last serialized write.
        let client = NetworkClient(
            session: MockURLProtocol.mockSession(),
            trustedAuthHostSuffixes: ["example.com"]
        )
        let host = "https://api.example.com/ping"
        let allowed: Set<String?> = [
            nil,
            "Bearer tok-A",
            "Bearer tok-B",
            "Bearer tok-C",
        ]

        let requests = Locked(0)
        MockURLProtocol.requestHandler = { request in
            requests.withValue { $0 += 1 }
            let header = request.value(forHTTPHeaderField: "Authorization")
            XCTAssertTrue(
                allowed.contains(header),
                "Request stamped an unexpected (torn) Authorization value: \(header ?? "nil")"
            )
            return self.okResponse(url: host)
        }

        let rounds = 20
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<rounds {
                for token in ["tok-A", "tok-B", "tok-C"] {
                    group.addTask { await client.setToken(token) }
                    group.addTask { _ = try await client.get(host) }
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(requests.value, rounds * 3, "every request was sent")

        // A final serialized write must be the value observed afterward.
        await client.setToken("tok-final")
        let finalToken = await client.token
        XCTAssertEqual(finalToken, "tok-final")
    }

    // MARK: - Error Handling

    func testUnauthorizedThrowsNetworkError() async {
        let client = makeClient()

        MockURLProtocol.requestHandler = { _ in
            self.errorResponse(statusCode: 401)
        }

        do {
            _ = try await client.get("https://example.com/test")
            XCTFail("Expected NetworkError.unauthorized")
        } catch let error as NetworkError {
            if case .unauthorized = error {
                // Expected
            } else {
                XCTFail("Expected unauthorized, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testHTTPErrorIncludesStatusCodeAndBody() async {
        let client = makeClient()

        MockURLProtocol.requestHandler = { _ in
            self.errorResponse(statusCode: 500, body: "Internal Server Error")
        }

        do {
            _ = try await client.get("https://example.com/test")
            XCTFail("Expected NetworkError.httpError")
        } catch let error as NetworkError {
            if case .httpError(let code, let body) = error {
                XCTAssertEqual(code, 500)
                XCTAssertEqual(body, "Internal Server Error")
            } else {
                XCTFail("Expected httpError, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testInvalidURLThrowsNetworkError() async {
        let client = makeClient()

        do {
            _ = try await client.get("")
            XCTFail("Expected NetworkError.invalidURL")
        } catch let error as NetworkError {
            if case .invalidURL = error {
                // Expected
            } else {
                XCTFail("Expected invalidURL, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    // MARK: - GET

    func testGetJSONDecodesResponse() async throws {
        let client = makeClient()
        let json = #"{"username":"alice","email":"alice@example.com"}"#

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
            return self.okResponse(data: Data(json.utf8))
        }

        let user: UserInfo = try await client.getJSON(
            "https://example.com/user",
            type: UserInfo.self
        )
        XCTAssertEqual(user.username, "alice")
        XCTAssertEqual(user.email, "alice@example.com")
    }

    func testGetTextReturnsTrimmedString() async throws {
        let client = makeClient()

        MockURLProtocol.requestHandler = { _ in
            self.okResponse(data: Data("  hello world \n".utf8))
        }

        let text = try await client.getText("https://example.com/text")
        XCTAssertEqual(text, "hello world")
    }

    // MARK: - POST

    func testPostSendsFormEncodedBody() async throws {
        let client = makeClient()

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Content-Type"),
                "application/x-www-form-urlencoded"
            )
            let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
            XCTAssertTrue(body.contains("username=alice"))
            XCTAssertTrue(body.contains("password=secret"))
            return self.okResponse(data: Data("token-abc".utf8))
        }

        _ = try await client.post(
            "https://example.com/login",
            formData: ["username": "alice", "password": "secret"]
        )
    }

    func testPostFormPairsPreservesDuplicateKeysAndOrder() async throws {
        // Skaha headless launch needs `env=KEY=VAL` repeated per environment
        // variable. The dict-keyed `formData:` API can't express duplicates;
        // this test pins the ordered-pair API the headless service uses.
        let client = makeClient()

        MockURLProtocol.requestHandler = { request in
            let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
            // Order must be preserved exactly as supplied — header-line tools,
            // matchers, and even some servers depend on stable form ordering.
            XCTAssertEqual(
                body,
                "type=headless&env=FOO%3Dbar&env=BAZ%3Dqux&name=job-1"
            )
            return self.okResponse(data: Data("session-id\n".utf8))
        }

        _ = try await client.post(
            "https://example.com/skaha/v1/session",
            formPairs: [
                ("type", "headless"),
                ("env", "FOO=bar"),
                ("env", "BAZ=qux"),
                ("name", "job-1")
            ]
        )
    }

    func testPostFormPairsEncodesSpecialCharsInValues() async throws {
        let client = makeClient()

        MockURLProtocol.requestHandler = { request in
            let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
            // `=`, `&`, `+`, `?` in values must not corrupt the wire form
            // (they're the only chars beyond `.urlQueryAllowed` that we
            // strip — single-quote and parens stay literal because no
            // form parser splits on them). Space → %20.
            XCTAssertTrue(body.contains("cmd=python%20-c%20'print(1%2B2)'"),
                         "got body: \(body)")
            XCTAssertTrue(body.contains("env=A%3Db%26c"),
                         "got body: \(body)")
            return self.okResponse()
        }

        _ = try await client.post(
            "https://example.com/skaha/v1/session",
            formPairs: [
                ("cmd", "python -c 'print(1+2)'"),
                ("env", "A=b&c")
            ]
        )
    }

    func testPostIncludesCustomHeaders() async throws {
        let client = makeClient()

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Custom"), "value")
            return self.okResponse()
        }

        _ = try await client.post(
            "https://example.com/test",
            formData: [:],
            headers: ["X-Custom": "value"]
        )
    }

    // MARK: - DELETE

    func testDeleteUsesCorrectHTTPMethod() async throws {
        let client = makeClient()

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.httpMethod, "DELETE")
            return self.okResponse()
        }

        _ = try await client.delete("https://example.com/resource/1")
    }

    // MARK: - NetworkError descriptions

    func testNetworkErrorDescriptions() {
        XCTAssertEqual(
            NetworkError.invalidURL("bad").errorDescription,
            "Invalid URL: bad"
        )
        XCTAssertEqual(
            NetworkError.invalidResponse.errorDescription,
            "Invalid server response"
        )
        XCTAssertEqual(
            NetworkError.unauthorized.errorDescription,
            "Authentication required"
        )
        XCTAssertEqual(
            NetworkError.httpError(404, "Not Found").errorDescription,
            "HTTP 404: Not Found"
        )
    }

    // MARK: - putFile (Storage upload path)

    private func makeTempFile(contents: Data, name: String = "upload-test.bin") throws -> URL {
        // Each file its own: two runs never share one.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)-\(name)")
        try contents.write(to: url)
        return url
    }

    func testPutFileUsesPUTAndStreamsFileBody() async throws {
        let client = makeClient()
        await client.setToken("tok-upload")
        await client.setTrustedAuthHostSuffixes(["canfar.net"])
        let payload = Data(repeating: 0xAB, count: 4_096)
        let fileURL = try makeTempFile(contents: payload)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Content-Type"),
                "application/octet-stream"
            )
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer tok-upload"
            )
            let body = request.httpBody ?? Data()
            XCTAssertEqual(body, payload, "upload must stream the file bytes")
            return self.okResponse(
                url: request.url?.absoluteString ?? "https://ws-uv.canfar.net/arc/files/home/u/f.bin"
            )
        }

        let (_, response) = try await client.putFile(
            "https://ws-uv.canfar.net/arc/files/home/u/f.bin",
            fileURL: fileURL,
            contentType: "application/octet-stream"
        )
        XCTAssertEqual(response.statusCode, 200)
    }

    func testPutFileWithProgressCompletesAndReportsMonotonicBytes() async throws {
        let client = makeClient()
        let payload = Data(repeating: 0xCD, count: 16_384)
        let fileURL = try makeTempFile(contents: payload, name: "progress.bin")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.httpMethod, "PUT")
            return self.okResponse(url: request.url?.absoluteString ?? "https://example.com/f")
        }

        let samples = Locked<[(Int64, Int64)]>([])
        let (_, response) = try await client.putFile(
            "https://example.com/f",
            fileURL: fileURL,
            contentType: "application/octet-stream",
            onProgress: { sent, total in
                samples.withValue { $0.append((sent, total)) }
            }
        )
        XCTAssertEqual(response.statusCode, 200)

        let seen = samples.value

        // MockURLProtocol finishes instantly, so Progress may only fire
        // once — but it fires, and every sample is well-formed and non-decreasing.
        XCTAssertFalse(seen.isEmpty, "progress is reported")
        XCTAssertEqual(seen.last?.0, Int64(payload.count), "it ends at the whole file")
        for (sent, total) in seen {
            XCTAssertGreaterThanOrEqual(sent, 0)
            XCTAssertGreaterThanOrEqual(total, sent)
        }
        for i in seen.indices.dropFirst() {
            XCTAssertGreaterThanOrEqual(seen[i].0, seen[i - 1].0,
                                        "bytesSent must be monotonic")
        }
    }

    func testPutFileHTTPErrorPropagatesStatus() async {
        let client = makeClient()
        let fileURL: URL
        do {
            fileURL = try makeTempFile(contents: Data("x".utf8), name: "fail.bin")
        } catch {
            return XCTFail("temp file setup failed: \(error)")
        }
        defer { try? FileManager.default.removeItem(at: fileURL) }

        MockURLProtocol.requestHandler = { _ in
            self.errorResponse(statusCode: 507, body: "Insufficient Storage")
        }

        do {
            _ = try await client.putFile(
                "https://example.com/f",
                fileURL: fileURL,
                contentType: "application/octet-stream",
                onProgress: { _, _ in }
            )
            XCTFail("Expected httpError")
        } catch let error as NetworkError {
            guard case .httpError(let code, let body) = error else {
                return XCTFail("Expected httpError, got \(error)")
            }
            XCTAssertEqual(code, 507)
            XCTAssertEqual(body, "Insufficient Storage")
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testPutFileCancelThrowsCancellationError() async throws {
        let client = makeClient()
        let fileURL = try makeTempFile(contents: Data(repeating: 0xEF, count: 8_192),
                                       name: "cancel.bin")
        defer { try? FileManager.default.removeItem(at: fileURL) }

        // Hold the request open until the test has cancelled.
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let started = Locked(false)
        MockURLProtocol.requestHandler = { request in
            started.withValue { $0 = true }
            _ = release.wait(timeout: .now() + 10)
            return self.okResponse(url: request.url?.absoluteString ?? "https://example.com/f")
        }

        let upload = Task {
            try await client.putFile(
                "https://example.com/f",
                fileURL: fileURL,
                contentType: "application/octet-stream",
                onProgress: { _, _ in }
            )
        }

        // Cancel only once the upload is in flight.
        try await eventually("the upload to start") { started.value }
        upload.cancel()
        release.signal()

        do {
            _ = try await upload.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected — Storage UI maps this to "Upload cancelled".
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }
    }

    // MARK: - downloadFile (Storage download path)

    func testDownloadFileStreamsToTempURL() async throws {
        let client = makeClient()
        await client.setToken("tok-dl")
        await client.setTrustedAuthHostSuffixes(["canfar.net"])
        let payload = Data(repeating: 0x55, count: 2_048)

        MockURLProtocol.requestHandler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "Authorization"),
                "Bearer tok-dl"
            )
            return (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Length": "\(payload.count)"]
                )!,
                payload
            )
        }

        let (tempURL, response) = try await client.downloadFile(
            "https://ws-uv.canfar.net/arc/files/home/u/cube.fits",
            expectedTotal: Int64(payload.count)
        )
        defer { try? FileManager.default.removeItem(at: tempURL) }

        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(try Data(contentsOf: tempURL), payload)
    }

    func testDownloadFileCancelThrowsCancellationError() async throws {
        let client = makeClient()

        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let started = Locked(false)
        MockURLProtocol.requestHandler = { request in
            started.withValue { $0 = true }
            _ = release.wait(timeout: .now() + 10)
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(repeating: 0x66, count: 1_024)
            )
        }

        let download = Task {
            try await client.downloadFile(
                "https://example.com/big.fits",
                expectedTotal: 1_024,
                onProgress: { _, _ in }
            )
        }

        try await eventually("the download to start") { started.value }
        download.cancel()
        release.signal()

        do {
            _ = try await download.value
            XCTFail("Expected CancellationError")
        } catch is CancellationError {
            // Expected — Storage UI maps this to "Download cancelled".
        } catch {
            XCTFail("Expected CancellationError, got \(error)")
        }
    }

    func testDownloadFileWithProgressReportsTotalAndBytes() async throws {
        let client = makeClient()
        let payload = Data(repeating: 0x77, count: 8_192)

        MockURLProtocol.requestHandler = { request in
            (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Length": "\(payload.count)"]
                )!,
                payload
            )
        }

        let samples = Locked<[(Int64, Int64)]>([])
        let (tempURL, _) = try await client.downloadFile(
            "https://example.com/progress.fits",
            expectedTotal: Int64(payload.count),
            onProgress: { transferred, total in
                samples.withValue { $0.append((transferred, total)) }
            }
        )
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let seen = samples.value

        XCTAssertFalse(seen.isEmpty, "progress delegate must fire")
        XCTAssertTrue(
            seen.contains(where: { $0.1 == Int64(payload.count) }),
            "total must stay at expected/Content-Length; got \(seen)"
        )
        XCTAssertTrue(
            seen.contains(where: { $0.0 > 0 }),
            "must report transferred bytes > 0; got \(seen)"
        )
    }
}
