// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Pin the wire shape `HeadlessService.launchHeadlessJob` produces
/// against Skaha's expectations and the canonical Python `canfar`
/// client. If these tests drift, agents and the in-app form will
/// silently produce malformed launches that Skaha rejects with
/// opaque 400s.
final class HeadlessServiceTests: XCTestCase {

    private func makeService() -> HeadlessService {
        HeadlessService(network: NetworkClient(session: MockURLProtocol.mockSession()))
    }

    private func okResponse(_ body: String = "session-abc-123\n") -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: URL(string: "https://ws-uv.canfar.net/skaha/v1/session")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: nil
        )!
        return (response, Data(body.utf8))
    }

    /// The form body of a POST: `MockURLProtocol` reads the stream back into `httpBody`.
    private static func bodyString(_ request: URLRequest) -> String {
        String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    // MARK: - Single-replica wire shape

    func testLaunchSingleReplicaSendsExpectedFormFields() async throws {
        let service = makeService()
        let capturedBody = Locked("")

        MockURLProtocol.requestHandler = { request in
            capturedBody.set(Self.bodyString(request))
            return self.okResponse("xyz789\n")
        }

        let params = HeadlessLaunchParams(
            name: "smoke-job",
            image: "images.canfar.net/skaha/terminal:1.1.2",
            cmd: "echo hello",
            args: "--verbose",
            env: [.init(key: "FOO", value: "bar")],
            cores: 2,
            ram: 8,
            gpus: 0,
            replicas: 1
        )

        let ids = try await service.launchHeadlessJob(params)
        XCTAssertEqual(ids, ["xyz789"])
        let body = capturedBody.value

        XCTAssertTrue(body.contains("type=headless"), "body: \(body)")
        XCTAssertTrue(body.contains("name=smoke-job"))
        XCTAssertTrue(body.contains("image=images.canfar.net/skaha/terminal:1.1.2") ||
                      body.contains("image=images.canfar.net%2Fskaha%2Fterminal%3A1.1.2"))
        XCTAssertTrue(body.contains("cmd=echo%20hello"))
        XCTAssertTrue(body.contains("args=--verbose"))
        XCTAssertTrue(body.contains("cores=2"))
        XCTAssertTrue(body.contains("ram=8"))
        // gpus=0 is omitted (matches in-app launch convention).
        XCTAssertFalse(body.contains("gpus="))
        // env: user var + auto-injected REPLICA_ID + REPLICA_COUNT.
        XCTAssertTrue(body.contains("env=FOO%3Dbar"))
        XCTAssertTrue(body.contains("env=REPLICA_ID%3D1"))
        XCTAssertTrue(body.contains("env=REPLICA_COUNT%3D1"))
        // replicas form field is NOT sent for count == 1 (matches
        // Python client behaviour: it only sends replicas when > 1).
        XCTAssertFalse(body.contains("replicas="))
    }

    // MARK: - Multi-replica loop

    func testLaunchThreeReplicasIssuesThreePostsWithIncrementalNames() async throws {
        let service = makeService()
        let capturedNames = Locked<[String]>([])
        let capturedReplicaIDs = Locked<[String]>([])
        let sequenceNumber = Locked(0)

        MockURLProtocol.requestHandler = { request in
            let body = Self.bodyString(request)
            // Pull out the replicaName and the REPLICA_ID injected per request
            if let nameMatch = body.range(of: "name=([^&]+)", options: .regularExpression) {
                let v = String(body[nameMatch]).replacingOccurrences(of: "name=", with: "")
                capturedNames.withValue { $0.append(v) }
            }
            if let idMatch = body.range(of: "REPLICA_ID%3D([0-9]+)", options: .regularExpression) {
                let v = String(body[idMatch]).replacingOccurrences(of: "REPLICA_ID%3D", with: "")
                capturedReplicaIDs.withValue { $0.append(v) }
            }
            return self.okResponse("job-\(sequenceNumber.increment())\n")
        }

        let params = HeadlessLaunchParams(
            name: "batch",
            image: "images.canfar.net/skaha/terminal:1.1.2",
            cmd: "true",
            replicas: 3
        )

        let ids = try await service.launchHeadlessJob(params)
        XCTAssertEqual(ids, ["job-1", "job-2", "job-3"])
        XCTAssertEqual(capturedNames.value.sorted(), ["batch-1", "batch-2", "batch-3"])
        XCTAssertEqual(capturedReplicaIDs.value.sorted(), ["1", "2", "3"])
    }

    // MARK: - Partial failure

    func testReplicaFailureMidLoopThrowsPartialErrorWithLaunchedIDs() async throws {
        let service = makeService()
        let attempt = Locked(0)

        MockURLProtocol.requestHandler = { _ in
            let n = attempt.increment()
            if n == 3 {
                return (
                    HTTPURLResponse(
                        url: URL(string: "https://ws-uv.canfar.net/skaha/v1/session")!,
                        statusCode: 500, httpVersion: nil, headerFields: nil)!,
                    Data("kaboom".utf8)
                )
            }
            return self.okResponse("ok-\(n)\n")
        }

        let params = HeadlessLaunchParams(
            name: "batch",
            image: "images.canfar.net/skaha/terminal:1.1.2",
            cmd: "true",
            replicas: 5
        )

        do {
            _ = try await service.launchHeadlessJob(params)
            XCTFail("expected partial failure")
        } catch let HeadlessLaunchError.partialReplicaFailure(launchedIDs, failedAt, _) {
            // Replicas 0 and 1 succeeded → "ok-1", "ok-2"; replica 2 (3rd) failed.
            XCTAssertEqual(launchedIDs, ["ok-1", "ok-2"])
            XCTAssertEqual(failedAt, 2)
        } catch {
            XCTFail("expected partialReplicaFailure, got \(error)")
        }
    }

    // MARK: - Empty optionals

    func testEmptyCmdAndArgsAreOmittedFromBody() async throws {
        let service = makeService()
        let capturedBody = Locked("")

        MockURLProtocol.requestHandler = { request in
            capturedBody.set(Self.bodyString(request))
            return self.okResponse()
        }

        let params = HeadlessLaunchParams(
            name: "no-cmd",
            image: "images.canfar.net/skaha/terminal:1.1.2",
            cmd: "",
            args: nil
        )
        _ = try await service.launchHeadlessJob(params)

        let body = capturedBody.value
        XCTAssertTrue(body.contains("name=no-cmd"), "body: \(body)")
        XCTAssertFalse(body.contains("cmd="), "body: \(body)")
        XCTAssertFalse(body.contains("args="), "body: \(body)")
    }
}
