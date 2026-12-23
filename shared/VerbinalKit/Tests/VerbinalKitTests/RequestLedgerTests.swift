// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import XCTest
@testable import VerbinalKit

/// Plan 23 L1: every request recorded, classified once, named by service,
/// with nothing of its URL's path, query, headers or body kept.
final class RequestLedgerTests: XCTestCase {

    private func request(_ url: String, timeout: TimeInterval = 120) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.timeoutInterval = timeout
        return request
    }

    private func answer(_ status: Int) -> (URLRequest) async throws -> (Data, URLResponse) {
        { request in (Data(), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!) }
    }

    private func failing(_ error: Error) -> (URLRequest) async throws -> (Data, URLResponse) {
        { _ in throw error }
    }

    // MARK: - How a request ended

    func testTheClassification() {
        XCTAssertEqual(RequestOutcome(status: 200), .ok)
        XCTAssertEqual(RequestOutcome(status: 304), .ok)
        XCTAssertEqual(RequestOutcome(status: 401), .signInNeeded)
        XCTAssertEqual(RequestOutcome(status: 403), .notAllowed)
        XCTAssertEqual(RequestOutcome(status: 404), .notFound)
        XCTAssertEqual(RequestOutcome(status: 408), .timedOut)
        XCTAssertEqual(RequestOutcome(status: 429), .busy)
        XCTAssertEqual(RequestOutcome(status: 503), .busy)
        XCTAssertEqual(RequestOutcome(status: 400), .rejected)
        XCTAssertEqual(RequestOutcome(status: 500), .serverError)
        XCTAssertEqual(RequestOutcome(error: URLError(.timedOut)), .timedOut)
        XCTAssertEqual(RequestOutcome(error: URLError(.cannotFindHost)), .unreachable)
        XCTAssertEqual(RequestOutcome(error: URLError(.cannotConnectToHost)), .unreachable)
        XCTAssertEqual(RequestOutcome(error: URLError(.secureConnectionFailed)), .unreachable)
        XCTAssertEqual(RequestOutcome(error: URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(RequestOutcome(error: URLError(.cancelled)), .cancelled)
        XCTAssertEqual(RequestOutcome(error: CancellationError()), .cancelled)
        XCTAssertEqual(RequestOutcome(error: NetworkError.unauthorized), .signInNeeded)
        XCTAssertEqual(RequestOutcome(error: NetworkError.httpError(502, "")), .serverError)
    }

    func testEachOutcomeSaysWhatItMeansAndWhetherToRetry() {
        for outcome in RequestOutcome.allCases {
            XCTAssertFalse(outcome.meaning.isEmpty, "\(outcome)")
            XCTAssertEqual(outcome.retry == nil, outcome == .ok, "\(outcome)")
        }
        XCTAssertEqual(RequestOutcome.timedOut.retry, .later)
        XCTAssertEqual(RequestOutcome.signInNeeded.retry, .afterSignIn)
        XCTAssertEqual(RequestOutcome.rejected.retry, .no)
        XCTAssertTrue(RequestOutcome.serverError.isServiceTrouble)
        XCTAssertFalse(RequestOutcome.signInNeeded.isServiceTrouble)
        XCTAssertFalse(RequestOutcome.offline.isServiceTrouble, "this Mac's network is not the service's fault")
    }

    // MARK: - Which service

    func testEveryEndpointInUseIsNamed() {
        let endpoints = APIEndpoints()
        let expected: [(String, String)] = [
            (endpoints.loginURL, "cadc-auth"),
            (endpoints.whoAmIURL, "cadc-auth"),
            (endpoints.userURL("someone"), "cadc-auth"),
            (endpoints.resourceCapsURL, "cadc-registry"),
            (endpoints.sessionsURL, "skaha"),
            (endpoints.imagesURL, "skaha"),
            (endpoints.storageURL("someone"), "vospace"),
            (endpoints.tapSyncURL, "cadc-tap"),
            (endpoints.caom2MetaURL, "cadc-caom2"),
            (endpoints.datalinkURL, "cadc-datalink"),
            (endpoints.caom2PkgURL, "cadc-data"),
            (endpoints.targetResolverURL, "cadc-resolver"),
            (endpoints.dataPubURL(forArtifactURI: "cadc:CFHT/1234o.fits")!.absoluteString, "cadc-data"),
        ]
        for (url, id) in expected {
            let service = RequestService.of(URL(string: url))
            XCTAssertEqual(service.id, id, url)
            XCTAssertNotEqual(service.name, service.host, "\(url) is named in words")
        }
    }

    func testAHostIsNamedWhenRegisteredAndByItselfOtherwise() {
        // A host of this test's own: a name registered stays for the run.
        let host = "Mirror-\(UUID().uuidString).Example"
        RequestService.register(host: host, id: "vizier-example", name: "the VizieR mirror")
        XCTAssertEqual(RequestService.of(URL(string: "https://\(host.lowercased())/TAPVizieR/tap/sync")).id, "vizier-example")
        XCTAssertEqual(RequestService.of(URL(string: "https://images.canfar.net/api/v2.0/projects")).id, "harbor")
        let unknown = RequestService.of(URL(string: "https://elsewhere.example/a/b"))
        XCTAssertEqual(unknown.id, "elsewhere.example")
        XCTAssertEqual(unknown.name, "elsewhere.example")
    }

    // MARK: - Recording

    func testAnAnswerIsRecordedWithItsServiceTimeAndStatus() async throws {
        let ledger = RequestLedger()
        _ = try await ledger.send(request("https://ws-uv.canfar.net/skaha/v1/session", timeout: 180), answer(200))
        let record = try XCTUnwrap(ledger.recent().last)
        XCTAssertEqual(record.service.id, "skaha")
        XCTAssertEqual(record.outcome, .ok)
        XCTAssertEqual(record.status, 200)
        XCTAssertEqual(record.timeout, 180)
        XCTAssertEqual(record.startedBy, .person)
        XCTAssertTrue(record.isFinished)
        XCTAssertTrue(ledger.waiting().isEmpty)
    }

    func testAFailureIsRecordedAndStillThrown() async {
        let ledger = RequestLedger()
        do {
            _ = try await ledger.send(request("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync"), failing(URLError(.timedOut)))
            XCTFail("the error goes on to the caller")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }
        let record = ledger.recent().last
        XCTAssertEqual(record?.outcome, .timedOut)
        XCTAssertEqual(record?.code, "URLError -1001")
    }

    func testAnUnauthorizedAnswerIsSignInNeeded() async throws {
        let ledger = RequestLedger()
        _ = try await ledger.send(request("https://ws-cadc.canfar.net/ac/whoami"), answer(401))
        XCTAssertEqual(ledger.recent().last?.outcome, .signInNeeded)
        // A health probe asks without credentials: the 401 is its answer (plan 30 N2).
        _ = try await ledger.send(request("https://ws-cadc.canfar.net/ac/whoami"), anonymous: true, answer(401))
        XCTAssertEqual(ledger.recent().last?.outcome, .ok)
        XCTAssertEqual(ledger.recent().last?.code, "HTTP 401", "the status is kept")
        XCTAssertEqual(RequestOutcome(anonymousStatus: 503), .busy, "only sign-in is expected")
    }

    func testACancelledRequestIsRecordedAsCancelled() async throws {
        let ledger = RequestLedger()
        let sent = Task {
            try await ledger.send(self.request("https://ws-uv.canfar.net/skaha/v1/session")) { _ -> (Data, URLResponse) in
                try await Task.sleep(for: .seconds(30))
                throw URLError(.timedOut)
            }
        }
        try await eventually("waiting while in flight") { ledger.waiting().count == 1 }
        sent.cancel()
        _ = await sent.result
        XCTAssertEqual(ledger.recent().last?.outcome, .cancelled)
    }

    func testWhoAskedIsKept() async throws {
        let ledger = RequestLedger()
        _ = try await Initiator.$current.withValue(.assistant) {
            try await ledger.send(request("https://ws-uv.canfar.net/skaha/v1/session"), answer(200))
        }
        XCTAssertEqual(ledger.recent().last?.startedBy, .assistant)
    }

    /// Nothing of a login — its path, its query, its form — is kept.
    func testALoginLeavesNothingOfItsFormOrPath() async throws {
        let ledger = RequestLedger()
        var login = request("https://ws-cadc.canfar.net/ac/login?next=%2Fsecret-place")
        login.httpMethod = "POST"
        login.httpBody = Data("username=someone&password=hunter2-secret".utf8)
        login.setValue("Bearer token-secret", forHTTPHeaderField: "Authorization")
        _ = try await ledger.send(login, answer(200))
        let json = try String(decoding: JSONEncoder().encode(ledger.recent()), as: UTF8.self)
        for leak in ["hunter2", "password", "token-secret", "Bearer", "secret-place", "/ac/login", "POST"] {
            XCTAssertFalse(json.contains(leak), "\(leak) reached the ledger: \(json)")
        }
        XCTAssertTrue(json.contains("CADC sign-in"))
    }

    func testOnlyTheLastFewHundredAreKept() async throws {
        let ledger = RequestLedger(keep: 3)
        for status in 200..<205 {
            _ = try await ledger.send(request("https://ws-uv.canfar.net/skaha/v1/session"), answer(status))
        }
        XCTAssertEqual(ledger.recent().map(\.status), [202, 203, 204], "the oldest go")
    }

    // MARK: - Traces

    func testTracesNestAndARequestReachesEveryTraceAbove() async throws {
        let ledger = RequestLedger()
        let call = RequestTrace()
        let task = try await call.run { () -> RequestTrace in
            let task = RequestTrace()
            try await task.run {
                // A child task inherits the trace.
                try await Task {
                    _ = try await ledger.send(self.request("https://ws-uv.canfar.net/skaha/v1/session"), self.answer(200))
                }.value
            }
            _ = try await ledger.send(self.request("https://ws-cadc.canfar.net/ac/whoami"), self.answer(200))
            return task
        }
        XCTAssertEqual(task.records.map(\.service.id), ["skaha"])
        XCTAssertEqual(call.records.map(\.service.id), ["skaha", "cadc-auth"])
        XCTAssertTrue(call.waiting.isEmpty)
        XCTAssertNil(RequestTrace.current, "no trace outside run")
    }

    func testATraceSeesARequestWhileItWaits() async throws {
        let ledger = RequestLedger()
        let trace = RequestTrace()
        let answer = Latch()
        let sent = Task {
            try await trace.run {
                try await ledger.send(self.request("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync")) { request in
                    await answer.wait()
                    return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
                }
            }
        }
        try await eventually("the trace sees it waiting") { !trace.waiting.isEmpty }
        XCTAssertEqual(trace.waiting.map(\.service.id), ["cadc-tap"])
        await answer.release()
        _ = try await sent.value
        XCTAssertTrue(trace.waiting.isEmpty)
        XCTAssertEqual(trace.records.first?.outcome, .ok)
    }

    // MARK: - A service failing and recovering

    func testThreeServiceFailuresInARowMarkItFailingAndAnAnswerRecovers() async throws {
        let ledger = RequestLedger()
        let events = EventBox()
        ledger.observe { event in
            switch event {
            case .serviceFailing(let service, _): events.add("failing \(service.id)")
            case .serviceRecovered(let service, _): events.add("recovered \(service.id)")
            default: break
            }
        }
        let tap = request("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync")
        _ = try? await ledger.send(tap, failing(URLError(.timedOut)))
        _ = try await ledger.send(tap, answer(401))  // not the service's fault: neither counts nor clears
        _ = try? await ledger.send(tap, failing(URLError(.cannotConnectToHost)))
        XCTAssertFalse(ledger.isFailing("cadc-tap"))
        _ = try await ledger.send(tap, answer(503))
        XCTAssertTrue(ledger.isFailing("cadc-tap"))
        XCTAssertEqual(ledger.failingServices().map(\.id), ["cadc-tap"])
        _ = try? await ledger.send(tap, failing(URLError(.timedOut)))
        _ = try await ledger.send(tap, answer(200))
        XCTAssertFalse(ledger.isFailing("cadc-tap"))
        XCTAssertEqual(events.values, ["failing cadc-tap", "recovered cadc-tap"], "each said once")
    }

    func testStatsSayWhatTheTrafficShowed() async throws {
        let ledger = RequestLedger()
        let skaha = request("https://ws-uv.canfar.net/skaha/v1/session")
        _ = try await ledger.send(skaha, answer(200))
        _ = try await ledger.send(skaha, answer(500))
        let stats = try XCTUnwrap(ledger.stats().first { $0.service.id == "skaha" })
        XCTAssertEqual(stats.calls, 2)
        XCTAssertEqual(stats.failures, 1)
        XCTAssertEqual(stats.lastFailure?.status, 500)
        XCTAssertNotNil(stats.lastAnswer)
        XCTAssertNotNil(stats.medianSeconds)
        XCTAssertFalse(stats.isFailing)
    }

    func testAPartnerArchivesDataIsNotCADCs() {
        XCTAssertEqual(RequestService.of(URL(string: "https://archive.eso.org/data/x.fits")).id, "archive.eso.org")
        XCTAssertEqual(RequestService.of(URL(string: "https://mast.stsci.edu/arc/x")).id, "mast.stsci.edu")
        XCTAssertEqual(RequestService.of(URL(string: "https://ws-cadc.canfar.net/data/pub/x")).id, "cadc-data")
    }

    func testADeploymentsHostsKeepTheirNames() async {
        _ = NetworkClient(trustedAuthHostSuffixes: ["src.deployment.example"])
        XCTAssertEqual(RequestService.of(URL(string: "https://src.deployment.example/arc/nodes")).id, "vospace")
    }

    func testAGatewayTimeoutIsATimeoutAndALocalFailureIsNotTheServices() {
        XCTAssertEqual(RequestOutcome(status: 504), .timedOut)
        XCTAssertEqual(RequestOutcome(error: CocoaError(.fileWriteOutOfSpace)), .localFailure)
        XCTAssertFalse(RequestOutcome.localFailure.isServiceTrouble)
    }

    func testAServiceStaysFailingAfterItsRequestsAreForgotten() async throws {
        let ledger = RequestLedger(keep: 1)
        let tap = request("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync")
        for _ in 0..<3 { _ = try await ledger.send(tap, answer(500)) }
        _ = try await ledger.send(request("https://ws-uv.canfar.net/skaha/v1/session"), answer(200))
        XCTAssertEqual(ledger.failingServices().map(\.id), ["cadc-tap"])
    }

    func testNegativeLimitsAreNone() async throws {
        let ledger = RequestLedger(keep: -1)
        _ = try await ledger.send(request("https://ws-uv.canfar.net/skaha/v1/session"), answer(200))
        XCTAssertEqual(ledger.recent(-1), [])
    }

    func testAnHTTPRequestAnsweredByNoHTTPIsNotAnAnswer() async throws {
        let ledger = RequestLedger()
        let url = "https://ws-uv.canfar.net/skaha/v1/session"
        _ = try await ledger.send(request(url)) { request -> (Data, URLResponse) in
            (Data(), URLResponse(url: request.url!, mimeType: nil, expectedContentLength: 0, textEncodingName: nil))
        }
        XCTAssertEqual(ledger.recent().last?.outcome, .serverError)
    }

    /// A recovery that lands while "failing" is being told waits its turn.
    func testFailingAndRecoveredArriveInTheOrderTheyHappened() async throws {
        let ledger = RequestLedger()
        let events = EventBox()
        let tap = request("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync")
        let recovered = DispatchSemaphore(value: 0)
        let ok = answer(200)
        let failures = EventBox()
        ledger.observe { event in
            switch event {
            case .finished(let record) where record.outcome != .ok:
                failures.add("x")
                guard failures.values.count == 3 else { return }
                Task.detached {
                    _ = try? await ledger.send(tap, ok)
                    recovered.signal()
                }
                _ = recovered.wait(timeout: .now() + 0.5)
            case .serviceFailing: events.add("failing")
            case .serviceRecovered: events.add("recovered")
            default: break
            }
        }
        for _ in 0..<3 { _ = try await ledger.send(tap, answer(500)) }
        await fulfillment(of: [XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in events.values.count == 2 }, object: nil)],
                          timeout: 5)
        XCTAssertEqual(events.values, ["failing", "recovered"])
    }

    func testTheMedianOfAnEvenNumberIsBetweenTheTwo() async throws {
        let ledger = RequestLedger()
        let url = "https://ws-uv.canfar.net/skaha/v1/session"
        _ = try await ledger.send(request(url), answer(200))
        _ = try await ledger.send(request(url), answer(200))
        let records = ledger.recent()
        let stats = try XCTUnwrap(ledger.stats().first)
        XCTAssertEqual(try XCTUnwrap(stats.medianSeconds), (records[0].seconds() + records[1].seconds()) / 2, accuracy: 1e-9)
        XCTAssertEqual(records[0].seconds(now: .distantPast), records[0].seconds())
        var waiting = records[0]
        waiting.finished = nil
        XCTAssertEqual(waiting.seconds(now: .distantPast), 0, "a clock set back")
    }

    // MARK: - Retrying

    func testBusyAndTimedOutAreTriedAgainButNotAfterALongWait() async {
        XCTAssertTrue(isTransient(NetworkError.httpError(429, "")))
        XCTAssertTrue(isTransient(NetworkError.httpError(408, "")))
        let tries = EventBox()
        _ = try? await retrying(.longRequests, decisions: DecisionLog()) { () async throws -> Int in
            tries.add("x")
            throw NetworkError.httpError(504, "")
        }
        XCTAssertEqual(tries.values.count, 1)
    }

    func testDelaysTooLargeAreTheLargestAllowed() {
        let policy = RetryPolicy(initialDelay: .seconds(60), maxDelay: .seconds(2), backoffMultiplier: .infinity)
        XCTAssertEqual(policy.initialDelay, .seconds(2))
        XCTAssertEqual(policy.nextDelay(after: .seconds(1)), .seconds(2))
    }

    func testARetryNamesTheServiceItsOwnRequestFailedAt() async {
        let ledger = RequestLedger()
        let decisions = DecisionLog()
        let said = EventBox()
        decisions.observers.observe { said.add($0.sentence) }
        let skaha = request("https://ws-uv.canfar.net/skaha/v1/session")
        let tap = request("https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync")
        let call = RequestTrace()
        _ = try? await call.run {
            try await retrying(.none, decisions: decisions) { () async throws -> Int in
                _ = try await ledger.send(tap, self.answer(500))
                _ = try await ledger.send(skaha, self.answer(200))
                throw NetworkError.httpError(500, "")
            }
        }
        XCTAssertEqual(said.values.count, 1)
        XCTAssertTrue(said.values.first?.hasPrefix("the CADC archive search") == true, "\(said.values)")
        XCTAssertEqual(call.records.count, 2, "the call still sees both")
    }

    private final class EventBox: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [String] = []
        func add(_ value: String) { lock.withLock { list.append(value) } }
        var values: [String] { lock.withLock { list } }
    }
}
