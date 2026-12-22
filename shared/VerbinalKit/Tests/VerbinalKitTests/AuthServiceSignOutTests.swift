// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

@testable import VerbinalKit
import XCTest

/// What a sign-in keeps, and what an answer that comes late may not undo.
final class AuthServiceSignOutTests: XCTestCase {

    private final class Store: CredentialStore, @unchecked Sendable {
        private let lock = NSLock()
        private var kept: (token: String, password: String?)?
        var token: String? { lock.withLock { kept?.token } }
        var password: String? { lock.withLock { kept?.password } }
        func save(token: String, username: String, password: String?) { lock.withLock { kept = (token, password) } }
        func clear() { lock.withLock { kept = nil } }
    }

    private let store = Store()
    private var network: NetworkClient!
    private var service: AuthService!

    override func setUp() {
        CADCStub.reset()
        network = NetworkClient(session: CADCStub.session(), ledger: RequestLedger())
        service = AuthService(network: network, credentials: store)
    }

    func testASignInKeepsThePasswordOnlyWhenAsked() async {
        let result = await service.login(username: "alice", password: "pw", rememberMe: false)
        XCTAssertTrue(result.success, result.errorMessage ?? "")
        XCTAssertEqual(store.token, "a-token")
        XCTAssertNil(store.password)
        XCTAssertEqual(result.userInfo?.firstName, "Alice")
        XCTAssertNil(result.userInfo?.lastName, "an empty element is no name")
    }

    func testASignOutWhileSigningInIsNotUndone() async {
        let service = service!
        CADCStub.beforeAnswering("/whoami") {
            let done = DispatchSemaphore(value: 0)
            Task { await service.logout(); done.signal() }
            _ = done.wait(timeout: .now() + 5)
        }
        let result = await service.login(username: "alice", password: "pw")
        XCTAssertFalse(result.success)
        XCTAssertNil(store.token)
        let live = await network.token
        XCTAssertNil(live)
    }

    func testASignOutWhileCheckingATokenIsNotUndone() async {
        let service = service!
        CADCStub.beforeAnswering("/whoami") {
            let done = DispatchSemaphore(value: 0)
            Task { await service.logout(); done.signal() }
            _ = done.wait(timeout: .now() + 5)
        }
        let outcome = await service.validateToken("old-token")
        guard case .networkError = outcome else { return XCTFail("\(outcome)") }
        let live = await network.token
        XCTAssertNil(live)
    }

    /// The registry says where /whoami is: a token goes to a trusted host only.
    func testATokenIsNotSentToAnUntrustedHost() async {
        await network.setTrustedAuthHostSuffixes(["elsewhere.example"])
        let outcome = await service.validateToken("old-token")
        guard case .networkError = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(CADCStub.count, 0)
    }
}

/// CADC's sign-in, /whoami and user document.
private final class CADCStub: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var hook: (path: String, run: @Sendable () -> Void)?
    nonisolated(unsafe) private static var requests = 0

    static var count: Int { lock.withLock { requests } }
    static func reset() { lock.withLock { hook = nil; requests = 0 } }
    static func beforeAnswering(_ path: String, _ run: @escaping @Sendable () -> Void) {
        lock.withLock { hook = (path, run) }
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CADCStub.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let hook = Self.lock.withLock {
            Self.requests += 1
            return Self.hook
        }
        if let hook, url.path.hasSuffix(hook.path) { hook.run() }
        let body: String
        if url.path.hasSuffix("/login") {
            body = "a-token"
        } else if url.path.hasSuffix("/whoami") {
            body = "alice"
        } else {
            body = "<user><personalDetails><firstName>Alice</firstName><lastName/></personalDetails></user>"
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
