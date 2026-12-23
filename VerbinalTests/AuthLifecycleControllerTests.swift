// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The Keychain as these tests set it and read it, away from the main thread:
/// Security warns of every Keychain call made there, and the app makes none.
enum TestKeychain {
    private static func away<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await Task.detached { work() }.value
    }

    static func clear() async { await away { KeychainStorage.clearToken() } }

    static func saveToken(_ token: String, username: String) async {
        await away { KeychainStorage.saveToken(token, username: username) }
    }

    static func saveCredentials(token: String, username: String, password: String?) async {
        await away { KeychainStorage.saveCredentials(token: token, username: username, password: password) }
    }

    static func loadToken() async -> (token: String?, username: String?) { await KeychainStorage.loadTokenAway() }

    static func loadCredentials() async -> (username: String?, password: String?) { await KeychainStorage.loadCredentialsAway() }
}

/// Behaviour tests for the auth lifecycle slice extracted from AppState.
///
/// These tests use a real `AuthService` backed by `MockURLProtocol` so we
/// exercise the actual `validateToken` / `getUserInfo` paths the controller
/// drives. Keychain reads/writes go to the live process Keychain — but
/// `tearDown` clears them so the suite is hermetic.
@MainActor
final class AuthLifecycleControllerTests: XCTestCase {

    /// The two offline status messages the controller can set, routed through
    /// the catalog so the asserts hold in any host locale (the app's language
    /// override applies to the hosted test runner too).
    private let offlineMessages = [
        String(localized: "You're offline. Verbinal will sign you in when the connection returns."),
        String(localized: "You appear to be offline. Verbinal will reconnect automatically."),
    ]

    private func makeController(handler: @escaping (URLRequest) -> (HTTPURLResponse, Data)) -> AuthLifecycleController {
        MockURLProtocol.requestHandler = { req in handler(req) }
        let session = MockURLProtocol.mockSession()
        let network = NetworkClient(session: session)
        let endpoints = APIEndpoints()
        let authService = AuthService(network: network, endpoints: endpoints)
        return AuthLifecycleController(authService: authService)
    }

    private func okResponse(_ data: Data) -> (HTTPURLResponse, Data) {
        let url = URL(string: "https://ws-cadc.canfar.net/ac/whoami")!
        return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, data)
    }

    private func errorResponse(_ status: Int) -> (HTTPURLResponse, Data) {
        let url = URL(string: "https://ws-cadc.canfar.net/ac/whoami")!
        return (HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, Data())
    }

    override func setUp() async throws {
        try await super.setUp()
        await TestKeychain.clear()
    }

    override func tearDown() async throws {
        await TestKeychain.clear()
        MockURLProtocol.requestHandler = nil
        try await super.tearDown()
    }

    // MARK: - Initial state

    func testInitialStateIsLoggedOut() {
        let controller = makeController { _ in self.okResponse(Data()) }
        XCTAssertFalse(controller.isAuthenticated)
        XCTAssertEqual(controller.username, "")
        XCTAssertNil(controller.userInfo)
    }

    // MARK: - validateStoredToken

    func testValidateStoredTokenWithNoTokenSetsLoginPrompt() async {
        let controller = makeController { _ in self.okResponse(Data()) }
        await controller.validateStoredToken()
        XCTAssertEqual(controller.statusMessage, String(localized: "Please log in"))
        XCTAssertFalse(controller.isAuthenticated)
    }

    func testValidateStoredTokenWithValidTokenAuthenticates() async {
        // Seed Keychain with a valid token.
        await TestKeychain.saveToken("valid-token", username: "alice")
        // /whoami returns the username (text), /users/<u> returns XML user info.
        let controller = makeController { request in
            if request.url?.path.contains("/whoami") == true {
                return self.okResponse(Data("alice".utf8))
            }
            // Minimal user XML payload.
            let xml = #"""
            <user xmlns="http://www.opencadc.org/ucs/v1.0">
              <firstName>Alice</firstName>
              <lastName>Astronomer</lastName>
            </user>
            """#
            return self.okResponse(Data(xml.utf8))
        }
        await controller.validateStoredToken()
        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertEqual(controller.username, "alice")
    }

    func testValidateStoredTokenWithExpiredTokenSurfacesPrompt() async {
        await TestKeychain.saveToken("stale-token", username: "alice")
        let controller = makeController { _ in self.errorResponse(401) }
        await controller.validateStoredToken()
        XCTAssertFalse(controller.isAuthenticated)
        // Status messages are localized — match against the catalog-routed
        // values instead of English substrings.
        let prompts = [
            String(localized: "Session expired. Please log in again."),
            String(localized: "Please log in"),
        ]
        XCTAssertTrue(prompts.contains(controller.statusMessage),
                      "Expected a login prompt, got '\(controller.statusMessage)'")
    }

    // MARK: - apply / onAuthenticated

    func testApplyFiresOnAuthenticatedCallback() {
        let controller = makeController { _ in self.okResponse(Data()) }
        var fired = 0
        controller.onAuthenticated = { fired += 1 }
        controller.apply(username: "alice", userInfo: nil)
        XCTAssertEqual(fired, 1)
        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertEqual(controller.username, "alice")
        // Re-apply while already authenticated must not re-fire.
        controller.apply(username: "alice", userInfo: nil)
        XCTAssertEqual(fired, 1)
    }

    func testApplyUsesDisplayNameWhenAvailable() {
        let controller = makeController { _ in self.okResponse(Data()) }
        let info = UserInfo(
            username: "alice",
            email: "a@example.com",
            firstName: "Alice",
            lastName: "Astronomer",
            institute: "CADC"
        )
        controller.apply(username: "alice", userInfo: info)
        XCTAssertTrue(controller.statusMessage.contains("Alice Astronomer"))
    }

    // MARK: - handleTokenExpired

    func testHandleTokenExpiredNoOpWhenNotAuthenticated() {
        let controller = makeController { _ in self.errorResponse(401) }
        var sessionExpiredFires = 0
        controller.onSessionExpired = { sessionExpiredFires += 1 }
        XCTAssertNil(controller.handleTokenExpired(), "no renewal is started")
        XCTAssertEqual(sessionExpiredFires, 0)
    }

    func testHandleTokenExpiredSuccessfulReauthKeepsAuthenticated() async throws {
        await TestKeychain.saveToken("valid-token", username: "alice")
        let controller = makeController { request in
            if request.url?.path.contains("/whoami") == true {
                return self.okResponse(Data("alice".utf8))
            }
            return self.okResponse(Data())
        }
        controller.connectivityProvider = { .satisfied }
        controller.apply(username: "alice", userInfo: nil)

        var sessionExpiredFires = 0
        var authFires = 0
        controller.onSessionExpired = { sessionExpiredFires += 1 }
        controller.onAuthenticated = { authFires += 1 }

        let renewal = try XCTUnwrap(controller.handleTokenExpired())
        // Still authenticated during the in-flight silent reauth.
        XCTAssertTrue(controller.isAuthenticated)
        let outcome = await renewal.value
        XCTAssertEqual(outcome, .renewed)

        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertEqual(sessionExpiredFires, 0)
        XCTAssertEqual(authFires, 0, "Silent reauth must not re-fire onAuthenticated")
    }

    func testHandleTokenExpiredCoalescesConcurrentCalls() async throws {
        await TestKeychain.saveToken("stale-token", username: "alice")
        let whoamis = Locked(0)
        let answer = DispatchSemaphore(value: 0)
        let controller = makeController { request in
            if request.url?.path.contains("/whoami") == true {
                whoamis.increment()
                // Held, so that the calls overlap the check under way.
                _ = answer.wait(timeout: .now() + 10)
            }
            return self.errorResponse(401)
        }
        controller.apply(username: "alice", userInfo: nil)

        var sessionExpiredFires = 0
        controller.onSessionExpired = { sessionExpiredFires += 1 }

        // Fire a burst of expirations — they should all coalesce onto the
        // single in-flight reauth attempt.
        let renewals = (0..<3).compactMap { _ in controller.handleTokenExpired() }
        XCTAssertEqual(renewals.count, 3)
        try await eventually("CADC to be asked") { whoamis.value > 0 }
        answer.signal()
        for renewal in renewals { _ = await renewal.value }

        XCTAssertEqual(whoamis.value, 1, "one check for the three")
        XCTAssertEqual(sessionExpiredFires, 1, "Concurrent 401s must collapse onto one reauth + one prompt")
        XCTAssertFalse(controller.isAuthenticated)
    }

    // MARK: - handleNetworkUnauthorized

    func testHandleNetworkUnauthorizedReturnsTrueWhenTokenStillValid() async {
        await TestKeychain.saveToken("valid-token", username: "alice")
        let controller = makeController { _ in self.okResponse(Data("alice".utf8)) }
        let shouldRetry = await controller.handleNetworkUnauthorized()
        XCTAssertTrue(shouldRetry)
    }

    func testHandleNetworkUnauthorizedReturnsFalseWhenNoToken() async {
        let controller = makeController { _ in self.okResponse(Data()) }
        let shouldRetry = await controller.handleNetworkUnauthorized()
        XCTAssertFalse(shouldRetry)
    }

    func testHandleNetworkUnauthorizedReturnsFalseOnExpiredToken() async {
        await TestKeychain.saveToken("stale-token", username: "alice")
        let controller = makeController { _ in self.errorResponse(401) }
        let shouldRetry = await controller.handleNetworkUnauthorized()
        XCTAssertFalse(shouldRetry)
    }

    // MARK: - Offline gating / connectivity retry

    func testValidateStoredTokenOfflineShortCircuitsWithoutNetworkCall() async {
        await TestKeychain.saveToken("valid-token", username: "alice")
        let controller = makeController { _ in
            XCTFail("No network call expected while definitely offline")
            return self.errorResponse(500)
        }
        controller.connectivityProvider = { .unsatisfied }

        await controller.validateStoredToken()

        XCTAssertTrue(controller.awaitingConnectivity)
        XCTAssertEqual(controller.activity, .idle, "The spinner must never engage offline")
        XCTAssertFalse(controller.isAuthenticated)
        XCTAssertTrue(offlineMessages.contains(controller.statusMessage),
                      "Expected an offline status, got '\(controller.statusMessage)'")
    }

    func testUnknownConnectivityStillAttemptsValidation() async {
        // Regression pin: the default (unwired) provider must not change
        // online behavior — .unknown proceeds with the network call.
        await TestKeychain.saveToken("valid-token", username: "alice")
        let sawRequest = Locked(false)
        let controller = makeController { request in
            if request.url?.path.contains("/whoami") == true {
                sawRequest.set(true)
                return self.okResponse(Data("alice".utf8))
            }
            return self.okResponse(Data())
        }

        await controller.validateStoredToken()

        XCTAssertTrue(sawRequest.value)
        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertFalse(controller.awaitingConnectivity)
    }

    func testNetworkErrorArmsAwaitingConnectivity() async {
        await TestKeychain.saveToken("valid-token", username: "alice")
        let controller = makeController { _ in self.okResponse(Data()) }
        controller.connectivityProvider = { .satisfied }
        MockURLProtocol.requestHandler = { _ in throw URLError(.notConnectedToInternet) }

        await controller.validateStoredToken()

        XCTAssertTrue(controller.awaitingConnectivity)
        XCTAssertFalse(controller.isAuthenticated)
        XCTAssertEqual(controller.activity, .idle)
    }

    func testRetryAfterConnectivityRestoredAuthenticates() async {
        await TestKeychain.saveToken("valid-token", username: "alice")
        var connectivity = NetworkPathMonitor.Connectivity.unsatisfied
        let controller = makeController { request in
            if request.url?.path.contains("/whoami") == true {
                return self.okResponse(Data("alice".utf8))
            }
            return self.okResponse(Data())
        }
        controller.connectivityProvider = { connectivity }

        await controller.validateStoredToken()
        XCTAssertTrue(controller.awaitingConnectivity)

        connectivity = .satisfied
        await controller.retryValidationIfConnectivityRestored()

        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertFalse(controller.awaitingConnectivity)
    }

    func testRetryIsNoOpWhenNotAwaitingConnectivity() async {
        let controller = makeController { _ in
            XCTFail("Retry must be a no-op when nothing was deferred")
            return self.errorResponse(500)
        }
        controller.connectivityProvider = { .satisfied }
        await controller.retryValidationIfConnectivityRestored()
        XCTAssertFalse(controller.isAuthenticated)
    }

    func testRetryIsNoOpWhileStillUnsatisfied() async {
        await TestKeychain.saveToken("valid-token", username: "alice")
        let controller = makeController { _ in
            XCTFail("Retry must not fire while the path is still down")
            return self.errorResponse(500)
        }
        controller.connectivityProvider = { .unsatisfied }

        await controller.validateStoredToken()   // arms awaitingConnectivity
        await controller.retryValidationIfConnectivityRestored()

        XCTAssertTrue(controller.awaitingConnectivity, "Deferred sign-in must stay armed")
    }

    func testRetryIsNoOpWhenAlreadyAuthenticated() async {
        let controller = makeController { _ in
            XCTFail("Retry must be a no-op for an authenticated session")
            return self.errorResponse(500)
        }
        controller.connectivityProvider = { .satisfied }
        controller.apply(username: "alice", userInfo: nil)

        await controller.retryValidationIfConnectivityRestored()

        XCTAssertTrue(controller.isAuthenticated)
    }

    func testHandleTokenExpiredOfflineDoesNotFireSessionExpired() async throws {
        await TestKeychain.saveToken("valid-token", username: "alice")
        let controller = makeController { _ in
            XCTFail("No network call expected while definitely offline")
            return self.errorResponse(500)
        }
        controller.connectivityProvider = { .unsatisfied }
        controller.apply(username: "alice", userInfo: nil)

        var sessionExpiredFires = 0
        controller.onSessionExpired = { sessionExpiredFires += 1 }

        _ = await controller.handleTokenExpired()?.value

        XCTAssertEqual(sessionExpiredFires, 0, "Offline must not masquerade as session expiry")
        XCTAssertTrue(controller.isAuthenticated, "Mid-session offline must keep the live session")
        XCTAssertTrue(controller.awaitingConnectivity)
        let (token, _) = await TestKeychain.loadToken()
        XCTAssertEqual(token, "valid-token", "Offline must not clear the stored token")
        XCTAssertTrue(offlineMessages.contains(controller.statusMessage),
                      "Expected an offline status, got '\(controller.statusMessage)'")
    }

    func testRetryAfterMidSessionOfflineSoftValidates() async throws {
        await TestKeychain.saveToken("valid-token", username: "alice")
        var connectivity = NetworkPathMonitor.Connectivity.unsatisfied
        let controller = makeController { request in
            if request.url?.path.contains("/whoami") == true {
                return self.okResponse(Data("alice".utf8))
            }
            return self.okResponse(Data())
        }
        controller.connectivityProvider = { connectivity }
        controller.apply(username: "alice", userInfo: nil)

        _ = await controller.handleTokenExpired()?.value
        XCTAssertTrue(controller.awaitingConnectivity)
        XCTAssertTrue(controller.isAuthenticated)

        connectivity = .satisfied
        await controller.retryValidationIfConnectivityRestored()

        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertFalse(controller.awaitingConnectivity)
    }

    func testHandleTokenExpiredExpiredTokenStillFiresSessionExpired() async throws {
        // Regression guard: real expiry (401 from /whoami, no stored password)
        // must still surface the login sheet even with connectivity wired.
        await TestKeychain.saveToken("stale-token", username: "alice")
        let controller = makeController { _ in self.errorResponse(401) }
        controller.connectivityProvider = { .satisfied }
        controller.apply(username: "alice", userInfo: nil)

        var sessionExpiredFires = 0
        controller.onSessionExpired = { sessionExpiredFires += 1 }

        _ = await controller.handleTokenExpired()?.value

        XCTAssertEqual(sessionExpiredFires, 1)
        XCTAssertFalse(controller.isAuthenticated)
    }

    // MARK: - clear

    func testClearTearsDownAuthState() async {
        let controller = makeController { _ in self.okResponse(Data()) }
        controller.apply(username: "alice", userInfo: nil)
        XCTAssertTrue(controller.isAuthenticated)

        await controller.clear()

        XCTAssertFalse(controller.isAuthenticated)
        XCTAssertEqual(controller.username, "")
        XCTAssertNil(controller.userInfo)
    }
}

/// Plan 34 A: a 401 signs in again with the stored credentials and retries
/// the request that met it; the sign-in sheet only when that cannot work.
@MainActor
final class RenewalTests: XCTestCase {

    /// CADC, as the mock answers it: one token it accepts at /whoami, one
    /// the data service accepts, and a count of sign-ins.
    private final class CADC: @unchecked Sendable {
        private let lock = NSLock()
        var accepted = "new-token"
        var serviceAccepts = "new-token"
        /// The token a sign-in gets.
        var issued = "new-token"
        var password = "pw"
        var unreachable = false
        /// The data service answers a token it does not take as Skaha does
        /// an anonymous request: 400 "…for anonymous" (plan 52 E4).
        var anonymousAs400 = false
        /// Whoami refuses every token with 403, as a read-only account service did.
        var whoamiRefuses = false
        /// What the account service says of itself at /availability.
        var accountAvailable = true
        private(set) var signIns = 0
        private(set) var whoamis = 0

        func answer(_ request: URLRequest) throws -> (HTTPURLResponse, Data) {
            try lock.withLock {
                let bearer = request.value(forHTTPHeaderField: "Authorization") ?? ""
                let path = request.url?.path ?? ""
                if unreachable, path.hasSuffix("/login") || path.hasSuffix("/whoami") {
                    throw URLError(.notConnectedToInternet)
                }
                func reply(_ status: Int, _ body: String = "") -> (HTTPURLResponse, Data) {
                    (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
                }
                if path.hasSuffix("/login") {
                    signIns += 1
                    let form = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                    return form.contains("password=\(password)") ? reply(200, issued) : reply(401)
                }
                if path.hasSuffix("/whoami") {
                    whoamis += 1
                    if whoamiRefuses { return reply(403) }
                    return bearer == "Bearer \(accepted)" ? reply(200, "alice") : reply(401)
                }
                if path.hasSuffix("/availability") {
                    return reply(200, """
                    <vosi:availability xmlns:vosi="http://www.ivoa.net/xml/VOSIAvailability/v1.0">
                      <vosi:available>\(accountAvailable)</vosi:available>
                      <vosi:note>\(accountAvailable ? "service is accepting requests" : "service is in read-only mode")</vosi:note>
                    </vosi:availability>
                    """)
                }
                if path.contains("/users/") { return reply(200, "<user/>") }
                if bearer == "Bearer \(serviceAccepts)" { return reply(200, "data") }
                return anonymousAs400 ? reply(400, "cannot get group memberships for anonymous") : reply(401)
            }
        }
    }

    private var cadc: CADC!
    private var network: NetworkClient!
    private var controller: AuthLifecycleController!
    private var ended = 0
    private let data = "https://ws-uv.canfar.net/arc/nodes/home/alice"

    override func setUp() async throws {
        try await super.setUp()
        await TestKeychain.clear()
        cadc = CADC()
        MockURLProtocol.requestHandler = { [cadc] request in try cadc!.answer(request) }
        network = NetworkClient(session: MockURLProtocol.mockSession())
        controller = AuthLifecycleController(authService: AuthService(network: network))
        controller.connectivityProvider = { .satisfied }
        ended = 0
        controller.onSessionExpired = { [weak self] in self?.ended += 1 }
        await network.setUnauthorizedHandler { [controller] attempt in
            await controller!.handleNetworkUnauthorized(attempt)
        }
    }

    override func tearDown() async throws {
        await TestKeychain.clear()
        MockURLProtocol.requestHandler = nil
        try await super.tearDown()
    }

    /// Signed in with `old-token`, with or without a stored password.
    private func signedIn(rememberMe: Bool) async {
        await TestKeychain.saveCredentials(token: "old-token", username: "alice", password: rememberMe ? "pw" : nil)
        await network.setToken("old-token")
        controller.apply(username: "alice", userInfo: nil)
    }

    /// The one request of `results` failed for want of a sign-in.
    private func assertRefused(_ results: [Result<String, Error>], _ message: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        guard case .failure(let error) = results.first else {
            return XCTFail("\(message): \(results)", file: file, line: line)
        }
        XCTAssertEqual((error as? NetworkError)?.isUnauthorized, true, "\(error)", file: file, line: line)
    }

    private func fetchAll(_ count: Int) async -> [Result<String, Error>] {
        await withTaskGroup(of: Result<String, Error>.self) { group in
            for _ in 0..<count {
                group.addTask { [network, data] in
                    do { return .success(try await network!.getText(data)) } catch { return .failure(error) }
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
    }

    func testAnExpiredSignInIsRenewedAndTheRequestsThatMetItAreRetried() async {
        await signedIn(rememberMe: true)
        let results = await fetchAll(5)
        XCTAssertEqual(results.compactMap { try? $0.get() }, Array(repeating: "data", count: 5), "\(results)")
        XCTAssertEqual(cadc.signIns, 1, "five 401s, one sign-in")
        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertEqual(ended, 0)
        let storedToken = await TestKeychain.loadToken().token
        XCTAssertEqual(storedToken, "new-token")
        XCTAssertNil(controller.signInReason)
    }

    func testWithNoStoredPasswordTheSheetSaysWhy() async {
        await signedIn(rememberMe: false)
        let results = await fetchAll(3)
        XCTAssertTrue(results.allSatisfy { if case .failure(let error) = $0 { return (error as? NetworkError)?.isUnauthorized == true }; return false })
        XCTAssertEqual(cadc.signIns, 0)
        XCTAssertEqual(ended, 1, "one sheet for every 401")
        XCTAssertFalse(controller.isAuthenticated)
        XCTAssertEqual(controller.signInReason, String(localized: "Your CADC session ended. Sign in to continue."))
    }

    func testARefusedPasswordIsClearedAndTheSheetShows() async {
        await signedIn(rememberMe: true)
        cadc.password = "changed"
        assertRefused(await fetchAll(1), "the password is refused")
        XCTAssertEqual(cadc.signIns, 1)
        XCTAssertEqual(ended, 1)
        let storedPassword = await TestKeychain.loadCredentials().password
        XCTAssertNil(storedPassword, "a password CADC refuses is not kept")
        controller.apply(username: "alice", userInfo: nil)
        XCTAssertNil(controller.signInReason, "signing in clears the reason")
    }

    /// CADC accepts the token; the service refuses it: one fresh sign-in,
    /// one more try.
    func testAServiceRefusingATokenCADCAcceptsGetsOneFreshSignIn() async {
        await signedIn(rememberMe: true)
        cadc.accepted = "old-token"
        cadc.serviceAccepts = "new-token"
        let results = await fetchAll(1)
        XCTAssertEqual(try? results.first?.get(), "data")
        XCTAssertEqual(cadc.signIns, 1)
        XCTAssertEqual(ended, 0)
    }

    /// Without a stored password, one service's refusal fails the request
    /// and leaves the session alone.
    func testAServiceRefusalWithoutAPasswordLeavesTheSession() async {
        await signedIn(rememberMe: false)
        cadc.accepted = "old-token"
        cadc.serviceAccepts = "never"
        let results = await fetchAll(1)
        assertRefused(results, "refused")
        XCTAssertEqual(cadc.signIns, 0)
        XCTAssertEqual(ended, 0)
        XCTAssertTrue(controller.isAuthenticated)
        let storedToken = await TestKeychain.loadToken().token
        XCTAssertEqual(storedToken, "old-token")
    }

    /// A service that refuses even a fresh sign-in: the request fails after
    /// it — no loop, no second sign-in, the session stays.
    func testAServiceThatRefusesEvenAFreshSignInFailsOnce() async {
        await signedIn(rememberMe: true)
        cadc.accepted = "old-token"
        cadc.serviceAccepts = "never"
        let results = await fetchAll(1)
        assertRefused(results, "refused")
        XCTAssertEqual(cadc.signIns, 1)
        XCTAssertEqual(ended, 0)
        XCTAssertTrue(controller.isAuthenticated)
    }

    // MARK: - A session that ends while Verbinal is away
    //
    // The person (2026-10-24): on the Mac, an expiry did not ask to sign in
    // again. A launch found the stored sign-in expired and stayed silent;
    // what a launch's renewal started never asked for a renewal again; and
    // nothing looked until a request failed.

    /// At launch, a stored sign-in that expired and cannot be renewed asks
    /// to sign in again, saying why: it was the person's session.
    func testAStoredSignInThatEndedAtLaunchAsksToSignIn() async {
        await TestKeychain.saveCredentials(token: "old-token", username: "alice", password: nil)
        await controller.validateStoredToken()
        XCTAssertFalse(controller.isAuthenticated)
        XCTAssertEqual(ended, 1)
        XCTAssertEqual(controller.signInReason, String(localized: "Your CADC session ended. Sign in to continue."))
    }

    /// With no stored sign-in, a launch asks nothing: there was no session.
    func testNoStoredSignInAtLaunchAsksNothing() async {
        await controller.validateStoredToken()
        XCTAssertEqual(ended, 0)
        XCTAssertNil(controller.signInReason)
    }

    /// What a sign-in starts (watchers, sync) asks for a renewal on its own
    /// 401s, even when the sign-in was a renewal's.
    func testWhatASignInStartsStillAsksForRenewals() async throws {
        await TestKeychain.saveCredentials(token: "old-token", username: "alice", password: "pw")
        let (go, goOn) = AsyncStream<Void>.makeStream()
        var started: Task<String, Error>?
        controller.onAuthenticated = { [network, data] in
            started = Task {
                for await _ in go { break }
                return try await network!.getText(data)
            }
        }
        await controller.validateStoredToken()
        XCTAssertTrue(controller.isAuthenticated, "the expired token was renewed with the password")
        XCTAssertEqual(cadc.signIns, 1)

        // That sign-in expires too, a while later.
        cadc.issued = "token-3"
        cadc.accepted = "token-3"
        cadc.serviceAccepts = "token-3"
        controller.now = { Date().addingTimeInterval(120) }
        goOn.yield()
        goOn.finish()
        let answer = try await XCTUnwrap(started).value
        XCTAssertEqual(answer, "data", "its 401 asked for a renewal")
        XCTAssertEqual(cadc.signIns, 2)
    }

    /// Back in front after a while: the sign-in is checked, and one that
    /// ended asks at once; one confirmed a moment ago is not checked.
    func testComingBackAfterAWhileChecksTheSignIn() async {
        await signedIn(rememberMe: false)
        cadc.accepted = "other"
        await controller.recheckIfStale()
        XCTAssertEqual(ended, 0, "confirmed a moment ago: not checked")
        XCTAssertTrue(controller.isAuthenticated)

        controller.now = { Date().addingTimeInterval(AuthLifecycleController.recheckAfter + 60) }
        await controller.recheckIfStale()
        XCTAssertEqual(ended, 1)
        XCTAssertFalse(controller.isAuthenticated)
    }

    func testComingBackWithASignInStillGoodChangesNothing() async {
        await signedIn(rememberMe: false)
        cadc.accepted = "old-token"
        controller.now = { Date().addingTimeInterval(AuthLifecycleController.recheckAfter + 60) }
        await controller.recheckIfStale()
        XCTAssertEqual(ended, 0)
        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertEqual(cadc.signIns, 0)
    }

    // MARK: - Plan 52 E: what a check may not do

    /// E1: checking another token never changes the one requests carry.
    func testCheckingAnOlderTokenLeavesTheLiveOne() async {
        await TestKeychain.saveCredentials(token: "old-token", username: "alice", password: nil)
        await network.setToken("new-token")
        let outcome = await AuthService(network: network).validateToken("old-token")
        guard case .expired = outcome else { return XCTFail("\(outcome)") }
        let live = await network.token
        XCTAssertEqual(live, "new-token")
    }

    /// E2: two launch checks at once — two windows — check once, and leave
    /// the fresh sign-in in place; a check while signed in asks nothing.
    func testTwoLaunchChecksAtOnceCheckOnce() async {
        await TestKeychain.saveCredentials(token: "old-token", username: "alice", password: "pw")
        async let first: Void = controller.validateStoredToken()
        async let second: Void = controller.validateStoredToken()
        _ = await (first, second)
        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertEqual(cadc.signIns, 1)
        let live = await network.token
        XCTAssertEqual(live, "new-token")
        XCTAssertNotEqual(controller.statusMessage, String(localized: "Validating session..."))

        let asked = cadc.whoamis
        await controller.validateStoredToken()
        XCTAssertEqual(cadc.whoamis, asked, "signed in: nothing to check")
    }

    /// E4: Skaha's anonymous 400 is a sign-in question: an expired token is
    /// renewed, and the request goes again.
    func testAnAnonymousRefusalRenewsAnExpiredSignIn() async {
        await signedIn(rememberMe: true)
        cadc.anonymousAs400 = true
        let results = await fetchAll(1)
        XCTAssertEqual(results.compactMap { try? $0.get() }, ["data"], "\(results)")
        XCTAssertEqual(cadc.signIns, 1)
    }

    /// E4: with a token CADC accepts, an anonymous refusal is CANFAR's
    /// trouble: no fresh sign-in, and the error says what it means.
    func testAnAnonymousRefusalOfAGoodTokenIsSaidPlainly() async {
        await signedIn(rememberMe: true)
        cadc.accepted = "old-token"
        cadc.serviceAccepts = "never"
        cadc.anonymousAs400 = true
        let results = await fetchAll(1)
        XCTAssertEqual(cadc.signIns, 0, "signing in again would not help")
        guard case .failure(let error) = results.first else { return XCTFail("\(results)") }
        XCTAssertTrue(error.localizedDescription.contains("could not confirm who you are"), error.localizedDescription)
    }

    /// E4: whoami's 403 while the account service says it is unavailable is
    /// not expiry: the session and the password are kept, and it says why.
    func testARefusalWhileTheAccountServiceIsDownKeepsTheSession() async {
        await signedIn(rememberMe: true)
        cadc.whoamiRefuses = true
        cadc.accountAvailable = false
        let outcome = await controller.renew()
        guard case .unavailable(let why) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(why, "service is in read-only mode")
        XCTAssertTrue(controller.isAuthenticated)
        XCTAssertEqual(cadc.signIns, 0, "the password is not spent on an outage")
        let storedPassword = await TestKeychain.loadCredentials().password
        XCTAssertNotNil(storedPassword)
        XCTAssertEqual(ended, 0)

        cadc.accountAvailable = true
        let again = await controller.renew()
        XCTAssertEqual(again, .renewed, "available and refusing: expiry, so a fresh sign-in")
        XCTAssertEqual(cadc.signIns, 1)
    }

    /// CADC out of reach: the request fails, nothing is signed in or
    /// cleared, and the session stays.
    func testOfflineKeepsTheSignInAndSignsInNever() async {
        await signedIn(rememberMe: true)
        cadc.unreachable = true
        let results = await fetchAll(1)
        assertRefused(results, "offline")
        XCTAssertEqual(cadc.signIns, 0)
        XCTAssertEqual(ended, 0)
        let storedPassword = await TestKeychain.loadCredentials().password
        XCTAssertEqual(storedPassword, "pw")
        XCTAssertTrue(controller.isAuthenticated)
    }
}

/// Plan 23 A: the sign-in's decisions are said, with their reasons.
@MainActor
final class SignInDecisionTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        await TestKeychain.clear()
    }

    override func tearDown() async throws {
        await TestKeychain.clear()
        MockURLProtocol.requestHandler = nil
        try await super.tearDown()
    }

    func testAnExpiredSignInWithNoPasswordEndsAndSaysWhy() async throws {
        await TestKeychain.saveToken("old-token", username: "alice")
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!, Data())
        }
        let controller = AuthLifecycleController(authService: AuthService(network: NetworkClient(session: MockURLProtocol.mockSession())))
        controller.connectivityProvider = { .satisfied }
        controller.apply(username: "alice", userInfo: nil)
        let heard = HeardDecisions()
        defer { heard.stop() }
        let renewal = try XCTUnwrap(controller.handleTokenExpired())
        _ = await renewal.value
        XCTAssertEqual(heard.decisions.map(\.rule), [.signInLost])
        XCTAssertTrue(heard.decisions.first?.sentence.contains("no password is stored") == true, "\(heard.decisions)")
    }

    /// What the shared decision log says while a test runs.
    final class HeardDecisions: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [Decision] = []
        private var token: UUID?
        init() {
            token = DecisionLog.shared.observers.observe { [weak self] decision in self?.lock.withLock { self?.list.append(decision) } }
        }
        var decisions: [Decision] { lock.withLock { list } }
        func stop() { token.map(DecisionLog.shared.observers.stopObserving) }
    }
}
