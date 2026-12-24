// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The sign-in's renewal at its edges, and the Portal's models when answers come late or not at all.
@MainActor
final class PortalModelTests: XCTestCase {

    override func setUp() async throws {
        try await super.setUp()
        await TestKeychain.clear()
    }

    override func tearDown() async throws {
        MockURLProtocol.requestHandler = nil
        HeldURLProtocol.reset()
        await TestKeychain.clear()
        try await super.tearDown()
    }

    private nonisolated static func reply(_ request: URLRequest, _ status: Int = 200, _ body: String = "") -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
    }

    private func controller() -> AuthLifecycleController {
        AuthLifecycleController(authService: AuthService(network: NetworkClient(session: MockURLProtocol.mockSession()),
                                                         endpoints: APIEndpoints()))
    }

    // MARK: - Sign-in

    func testSigningOutWhileARenewalSignsInStaysSignedOut() async {
        await TestKeychain.saveCredentials(token: "stale", username: "alice", password: "pw")
        let asked = expectation(description: "the sign-in asks who the person is")
        let goOn = DispatchSemaphore(value: 0)
        MockURLProtocol.requestHandler = { request in
            let path = request.url!.path
            if path.contains("/login") { return Self.reply(request, 200, "fresh") }
            if path.contains("/whoami") {
                let fresh = request.value(forHTTPHeaderField: "Authorization") != "Bearer stale"
                return Self.reply(request, fresh ? 200 : 401, fresh ? "alice" : "")
            }
            asked.fulfill()
            goOn.wait()
            return Self.reply(request, 200, "<user/>")
        }
        let controller = controller()
        controller.apply(username: "alice", userInfo: nil)
        let renewal = Task { await controller.renew() }
        await fulfillment(of: [asked], timeout: 10)
        await controller.clear()
        goOn.signal()
        _ = await renewal.value
        XCTAssertFalse(controller.isAuthenticated)
        XCTAssertEqual(controller.statusMessage, String(localized: "Please log in"))
    }

    func testComingBackOnlineReplacesTheOfflineWords() async {
        await TestKeychain.saveToken("token", username: "alice")
        MockURLProtocol.requestHandler = { Self.reply($0, 200, "alice") }
        let controller = controller()
        var connectivity = NetworkPathMonitor.Connectivity.unsatisfied
        controller.connectivityProvider = { connectivity }
        controller.apply(username: "alice", userInfo: nil)
        await controller.renew()
        XCTAssertNotEqual(controller.statusMessage, controller.welcomeMessage)
        connectivity = .satisfied
        await controller.retryValidationIfConnectivityRestored()
        XCTAssertEqual(controller.statusMessage, controller.welcomeMessage)
    }

    func testComingBackToTheAppChecksASignInTheLaunchCouldNot() async {
        await TestKeychain.saveToken("token", username: "alice")
        MockURLProtocol.requestHandler = { Self.reply($0, 200, "alice") }
        let controller = controller()
        var connectivity = NetworkPathMonitor.Connectivity.unsatisfied
        controller.connectivityProvider = { connectivity }
        await controller.validateStoredToken()
        XCTAssertTrue(controller.awaitingConnectivity)
        connectivity = .satisfied
        await controller.recheckIfStale()
        XCTAssertTrue(controller.isAuthenticated)
    }

    // MARK: - Portal models

    func testARefusedPollDoesNotStopTheJobsMonitor() async {
        MockURLProtocol.requestHandler = { Self.reply($0, 401) }
        let monitor = HeadlessMonitorModel(headlessService: HeadlessService(network: NetworkClient(session: MockURLProtocol.mockSession())))
        var told = 0
        monitor.onAuthFailure = { told += 1 }
        monitor.isPolling = true
        await monitor.loadJobs()
        XCTAssertEqual(told, 1)
        XCTAssertTrue(monitor.isPolling)
    }

    func testAnOlderListArrivingLateChangesNothing() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [HeldURLProtocol.self]
        let service = PlatformService(network: NetworkClient(session: URLSession(configuration: configuration)))
        let model = PlatformLoadModel(platformService: service)

        let first = expectation(description: "the first request")
        HeldURLProtocol.onArrival { first.fulfill() }
        let older = Task { await model.loadStats() }
        await fulfillment(of: [first], timeout: 10)
        let second = expectation(description: "the second request")
        HeldURLProtocol.onArrival { second.fulfill() }
        let newer = Task { await model.loadStats() }
        await fulfillment(of: [second], timeout: 10)

        HeldURLProtocol.answer(1, with: #"{"instances": {"total": 2}}"#)
        await newer.value
        HeldURLProtocol.answer(0, with: #"{"instances": {"total": 9}}"#)
        await older.value
        XCTAssertEqual(model.totalInstances, 2)
    }

    func testMemoryIsReadHoweverItIsWritten() {
        XCTAssertEqual(PlatformLoadModel.parseRamGB("16 GB"), 16)
        XCTAssertEqual(PlatformLoadModel.parseRamGB("16gi"), 16)
        XCTAssertEqual(PlatformLoadModel.parseRamGB("1048576Ki"), 1)
        XCTAssertNil(ResourceLoad(used: 1, total: .infinity))
    }

    // MARK: - Viewer tabs

    func testACancelledWaitDoesNotCloseATabStillOpening() async {
        let host = TabHost()
        let url = URL(fileURLWithPath: "/tmp/still-opening.fits")
        let tab = TabDocument(url)
        tab.document.send(.begin)
        host.tabs = [tab]
        let wait = Task { await host.openFileDiscardingFailure(url: url) }
        wait.cancel()
        _ = await wait.value
        XCTAssertEqual(host.tabs.count, 1)
    }

    func testTheTabChosenMeanwhileStaysInFront() async {
        let host = TabHost()
        let empty = TabDocument(nil), other = TabDocument(URL(fileURLWithPath: "/tmp/other.fits"))
        host.tabs = [empty, other]
        // The file opens in the empty tab: the only two there are while it does.
        empty.whileOpening = {
            XCTAssertEqual(host.tabs.map(\.fileURL?.lastPathComponent), ["new.fits", "other.fits"])
            host.activeTabIndex = 1
        }
        await host.openFile(url: URL(fileURLWithPath: "/tmp/new.fits"))
        XCTAssertEqual(host.tabs.count, 2)
        XCTAssertTrue(host.tabs[host.activeTabIndex] === other)
    }
}

@MainActor
private final class TabDocument: ViewerDocument {
    static var documentKind: String { "file" }
    let document = Machine<DocumentMachine>(.empty)
    var fileURL: URL?
    var whileOpening: () -> Void = {}
    init(_ url: URL?) { fileURL = url }

    func open(url: URL) async {
        fileURL = url
        document.send(.begin)
        whileOpening()
        document.send(.opened)
    }

    func close() {
        fileURL = nil
        document.send(.close)
    }
}

@MainActor
private final class TabHost: ViewerTabHosting {
    var documents = OpenDocuments<TabDocument>()
    var whileOpening: () -> Void = {}

    func makeDocument() -> TabDocument {
        let tab = TabDocument(nil)
        tab.whileOpening = whileOpening
        return tab
    }
}

/// Holds each request until the test answers it, in the order the test chooses.
private final class HeldURLProtocol: URLProtocol {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [HeldURLProtocol] = []
        private var arrival: (@Sendable () -> Void)?

        func add(_ request: HeldURLProtocol) {
            let told = lock.withLock { held.append(request); return arrival }
            told?()
        }
        func onArrival(_ told: (@Sendable () -> Void)?) { lock.withLock { arrival = told } }
        func request(_ index: Int) -> HeldURLProtocol { lock.withLock { held[index] } }
        func reset() { lock.withLock { held = []; arrival = nil } }
    }

    private static let box = Box()
    static func onArrival(_ told: @escaping @Sendable () -> Void) { box.onArrival(told) }
    static func reset() { box.reset() }

    static func answer(_ index: Int, with body: String) {
        let held = box.request(index)
        let response = HTTPURLResponse(url: held.request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        held.client?.urlProtocol(held, didReceive: response, cacheStoragePolicy: .notAllowed)
        held.client?.urlProtocol(held, didLoad: Data(body.utf8))
        held.client?.urlProtocolDidFinishLoading(held)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { Self.box.add(self) }
    override func stopLoading() {}
}
