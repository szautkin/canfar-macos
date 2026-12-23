// SPDX-License-Identifier: MPL-2.0
import os
import XCTest
@testable import MCPCore

/// The bridge's side of the Events extension beside the oracle (plan 96 tier 3, EventsBridgeOracleTests):
/// what it answers while Verbinal is closed, and a stream Verbinal refuses when asked again.
final class BridgeStreamsTests: BridgeTestCase {

    // MARK: - Harness

    private func start(_ app: BridgeFakeApp, heartbeats: ClosedRange<Int> = EventsWire.heartbeats,
                       link wrapped: @escaping @Sendable (any MCPTransport) -> any MCPTransport = { $0 })
        -> (bridge: ResilientBridge, client: InMemoryTransport, inbox: BridgeInbox, task: Task<Void, Never>) {
        let cache = ToolManifestCache(url: cacheURL)
        cache.save([])
        let (clientEnd, bridgeEnd) = InMemoryTransport.pair()
        let bridge = ResilientBridge(
            client: bridgeEnd, connect: { await app.connect().map(wrapped) }, manifest: cache,
            configuration: ResilientBridge.Configuration(
                serverName: "Verbinal", serverVersion: "1.4.4", notRunningMessage: "Verbinal is not running.",
                reconnectInterval: .milliseconds(20), patientReconnectInterval: .milliseconds(20),
                firstConnectGrace: .milliseconds(50), eventHeartbeats: heartbeats))
        let task = Task { await bridge.run() }
        hangUpAtEnd(clientEnd, task)
        return (bridge, clientEnd, BridgeInbox(clientEnd), task)
    }

    private let meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                                       "io.modelcontextprotocol/clientInfo": ["name": "test", "version": "1"]]

    private func request(_ transport: InMemoryTransport, _ id: Any, _ method: String, _ params: [String: Any] = [:]) async throws {
        var params = params
        params["_meta"] = meta
        try await transport.send(JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": method,
                                                                         "params": params]))
    }

    private func answer(_ transport: InMemoryTransport, _ id: Any, result: [String: Any]? = nil,
                        error: [String: Any]? = nil) async throws {
        var frame: [String: Any] = ["jsonrpc": "2.0", "id": id]
        frame["result"] = result
        frame["error"] = error
        try await transport.send(JSONSerialization.data(withJSONObject: frame))
    }

    private func notice(_ transport: InMemoryTransport, _ method: String, _ id: Any, _ params: [String: Any]) async throws {
        var params = params
        params["_meta"] = ["io.modelcontextprotocol/subscriptionId": id]
        try await transport.send(JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "method": method, "params": params]))
    }

    /// The link just closed is seen to be closed: a ping the bridge answers itself.
    private func untilClosed(_ client: InMemoryTransport, _ inbox: BridgeInbox) async throws {
        try await request(client, "ping-closed", "ping")
        _ = try await inbox.take(id("ping-closed"))
    }

    // MARK: - Tests

    /// While Verbinal is closed the bridge offers the extension, and lists the events Verbinal listed last.
    func testWhileClosedTheEventsAreTheOnesVerbinalListedLast() async throws {
        let app = BridgeFakeApp()
        app.setRunning(true)
        let (_, client, inbox, _) = start(app)
        try await request(client, "list-1", "events/list")
        let link = try await app.link(after: 0)
        let asked = try await link.inbox.take(id("list-1"))
        XCTAssertEqual(asked["method"] as? String, "events/list", "passed on while Verbinal runs")
        let events: [[String: Any]] = [["name": "request.finished", "delivery": ["push", "poll"]],
                                       ["name": "verbinal.back", "delivery": ["push"]]]
        try await answer(link.end, "list-1", result: ["resultType": "complete", "events": events])
        _ = try await inbox.take(id("list-1"))

        app.setRunning(false)
        await link.end.close()
        try await untilClosed(client, inbox)
        try await request(client, "list-2", "events/list")
        let listed = try await inbox.take(id("list-2"))["result"] as? [String: Any]
        XCTAssertEqual(listed?["resultType"] as? String, "complete")
        XCTAssertEqual((listed?["events"] as? [[String: Any]])?.compactMap { $0["name"] as? String },
                       ["request.finished", "verbinal.back"])
        try await request(client, "discover", "server/discover")
        let discovered = try await inbox.take(id("discover"))["result"] as? [String: Any]
        XCTAssertEqual(discovered?["resultType"] as? String, "complete", "answered as 2026-07-28 answers")
        let offered = discovered?["capabilities"] as? [String: Any]
        XCTAssertNotNil((offered?["extensions"] as? [String: Any])?["io.modelcontextprotocol/events"], "offered while closed")
        XCTAssertEqual((offered?["tools"] as? [String: Any])?["listChanged"] as? Bool, true, "as Verbinal says it")

        // A poll needs Verbinal: it says it is not running.
        try await request(client, "poll", "events/poll", ["name": "request.finished", "cursor": NSNull()])
        let refused = try await inbox.take(id("poll"))["error"] as? [String: Any]
        XCTAssertEqual(refused?["code"] as? Int, JSONRPCErrorCode.serviceUnavailable)
        XCTAssertEqual(refused?["message"] as? String, "Verbinal is not running.")
    }

    /// The first list is kept though its folder is not there yet.
    func testAListIsKeptInAFolderNotThereYet() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mcp-lists-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = ToolManifestCache(url: folder.appendingPathComponent("mcp-tools.json"))
        XCTAssertNil(cache.loadEvents())
        cache.saveEvents(.array([.string("request.finished")]))
        XCTAssertEqual(cache.loadEvents(), .array([.string("request.finished")]))
    }

    /// Never listed, nothing to list while closed: the bridge says Verbinal is not running.
    func testWhileClosedWithNoListSeenTheListSaysVerbinalIsNotRunning() async throws {
        let (_, client, inbox, _) = start(BridgeFakeApp())
        try await request(client, "list", "events/list")
        let refused = try await inbox.take(id("list"))["error"] as? [String: Any]
        XCTAssertEqual(refused?["code"] as? Int, JSONRPCErrorCode.serviceUnavailable)
    }

    /// A link that takes no stream asked for `refusing` times in all, and stays open.
    private final class NoStreams: MCPTransport {
        private let inner: any MCPTransport
        private let left: OSAllocatedUnfairLock<Int>

        init(_ inner: any MCPTransport, _ left: OSAllocatedUnfairLock<Int>) { (self.inner, self.left) = (inner, left) }

        var incoming: AsyncThrowingStream<Data, Error> { inner.incoming }
        func send(_ payload: Data) async throws {
            if String(decoding: payload, as: UTF8.self).contains("stream"), left.withLock({ $0 -= 1; return $0 >= 0 }) {
                throw MCPTransportError.closed
            }
            try await inner.send(payload)
        }
        func close() async { await inner.close() }
    }

    /// Verbinal lost again as its streams are asked for again: the bridge goes on looking, and leaves
    /// no link of it open.
    func testVerbinalLostAsItsStreamsAreAskedForAgainIsLookedForStill() async throws {
        let app = BridgeFakeApp()
        let failures = OSAllocatedUnfairLock(initialState: 0)
        let (_, client, inbox, _) = start(app) { NoStreams($0, failures) }
        try await request(client, "s", "events/stream", ["name": "request.finished"])
        _ = try await inbox.take(method("notifications/events/active"))

        failures.withLock { $0 = 1 }
        app.setRunning(true)
        let failed = try await app.link(after: 0)
        let next = try await app.link(after: 1)
        _ = try await next.inbox.take(id("s"))
        let deadline = ContinuousClock.now + .seconds(5)
        while !failed.inbox.hasEnded, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(failed.inbox.hasEnded, "the link that failed is closed")
    }

    /// Asked again when Verbinal is back, a stream it refuses — its event gone — ends as streams end, saying why.
    func testAStreamRefusedWhenAskedAgainEndsSayingWhy() async throws {
        let app = BridgeFakeApp()
        app.setRunning(true)
        let (_, client, inbox, _) = start(app)
        try await request(client, "s", "events/stream", ["name": "request.finished", "cursor": NSNull()])
        let first = try await app.link(after: 0)
        _ = try await first.inbox.take(id("s"))
        try await notice(first.end, "notifications/events/active", "s", ["cursor": "aaaa0000.3", "truncated": false, "heartbeatMs": 30_000])
        _ = try await inbox.take(method("notifications/events/active"))

        app.setRunning(false)
        await first.end.close()
        try await untilClosed(client, inbox)
        app.setRunning(true)
        let second = try await app.link(after: 1)
        let again = try await second.inbox.take(id("s"))
        XCTAssertEqual((again["params"] as? [String: Any])?["cursor"] as? String, "aaaa0000.3", "from where it had got to")
        try await answer(second.end, "s", error: ["code": -32_023, "message": "Verbinal has no event request.finished."])
        let ended = try await inbox.take(method("notifications/events/terminated"))
        let error = (ended["params"] as? [String: Any])?["error"] as? [String: Any]
        XCTAssertEqual(error?["code"] as? Int, -32_023)
        XCTAssertEqual((error?["data"] as? [String: Any])?["reason"] as? String, "Verbinal has no event request.finished.")
        let last = try await inbox.take(id("s"))
        XCTAssertEqual((last["result"] as? [String: Any])?["resultType"] as? String, "complete", "then its answer")
    }

    /// An id is one stream's while it is open, at the bridge as in Verbinal; one that cannot be a stream is
    /// refused while Verbinal is closed as Verbinal would refuse it.
    func testAStreamsRequestIsCheckedWhileVerbinalIsClosed() async throws {
        let (_, client, inbox, _) = start(BridgeFakeApp())
        try await request(client, "s", "events/stream", ["name": "request.finished"])
        let active = try await inbox.take(method("notifications/events/active"))
        let params = active["params"] as? [String: Any]
        XCTAssertEqual(params?["truncated"] as? Bool, false)
        XCTAssertEqual(params?["heartbeatMs"] as? Int, 30_000, "the heartbeat Verbinal grants unasked")
        XCTAssertTrue((params?["cursor"] as? String)?.hasPrefix("bridge-") == true, "a position of the bridge's own")

        try await request(client, "s", "events/stream", ["name": "request.finished"])
        let twice = try await inbox.take(id("s"))["error"] as? [String: Any]
        XCTAssertEqual(twice?["code"] as? Int, JSONRPCErrorCode.invalidRequest)

        try await request(client, "t", "events/stream", ["name": "request.finished", "maxEvents": 0])
        let wrong = try await inbox.take(id("t"))["error"] as? [String: Any]
        XCTAssertEqual(wrong?["code"] as? Int, JSONRPCErrorCode.invalidParams)
        XCTAssertEqual(wrong?["message"] as? String, "maxEvents is a whole number, 1 or more.")

        // Refused, it is no stream: its id is free again.
        try await request(client, "t", "events/stream", ["name": "request.finished"])
        let confirmed = try await inbox.take(method("notifications/events/active"))
        let meta = (confirmed["params"] as? [String: Any])?["_meta"] as? [String: Any]
        XCTAssertEqual(meta?["io.modelcontextprotocol/subscriptionId"] as? String, "t")
    }

    /// A stream refused while Verbinal is closed is not held: its id may be asked with again.
    func testAStreamRefusedWhileVerbinalIsClosedLeavesItsIdFree() {
        let badParams: [[String: Any]] = [
            ["name": "request.finished", "_meta": ["io.modelcontextprotocol/protocolVersion": "1999-01-01"]],
            ["name": "request.finished", "maxEvents": 0]]
        for params in badParams {
            var streams = HeldStreams(heartbeats: EventsWire.heartbeats, heartbeat: 1000)
            let request = JSONRPCRequest(id: .string("s"), method: EventsWire.stream,
                                         params: try? JSONSerialization.data(withJSONObject: params))
            let refusal = try? JSONSerialization.jsonObject(with: streams.openedWhileAway(request)) as? [String: Any]
            XCTAssertNotNil(refusal?["error"], "\(params)")
            XCTAssertNil(streams.refusal(request), "\(params)")
            XCTAssertTrue(streams.held.isEmpty, "\(params)")
        }
    }

    /// A stream asked of Verbinal that it quit before confirming is confirmed by the bridge, from where it
    /// asked, and told Verbinal closed when it asks for that; one that cannot be a stream is refused then.
    func testAStreamVerbinalHadNotConfirmedIsConfirmedByTheBridgeWhenItQuits() async throws {
        let app = BridgeFakeApp()
        app.setRunning(true)
        let (_, client, inbox, _) = start(app)
        try await request(client, "s", "events/stream", ["name": "verbinal.closed", "cursor": "aaaa0000.2"])
        try await request(client, "t", "events/stream", ["name": "request.finished", "maxEvents": 0])
        let first = try await app.link(after: 0)
        _ = try await first.inbox.take(id("s"))
        _ = try await first.inbox.take(id("t"))

        app.setRunning(false)
        await first.end.close()
        let active = try await inbox.take(method("notifications/events/active"))
        let params = active["params"] as? [String: Any]
        XCTAssertEqual(params?["cursor"] as? String, "aaaa0000.2", "from where it asked")
        XCTAssertEqual(params?["truncated"] as? Bool, false)
        let closed = try await inbox.take(method("notifications/events/event"))
        XCTAssertEqual((closed["params"] as? [String: Any])?["name"] as? String, "verbinal.closed")
        let refused = try await inbox.take(id("t"))["error"] as? [String: Any]
        XCTAssertEqual(refused?["code"] as? Int, JSONRPCErrorCode.invalidParams)

        app.setRunning(true)
        let second = try await app.link(after: 1)
        let again = try await second.inbox.take(id("s"))
        XCTAssertEqual((again["params"] as? [String: Any])?["cursor"] as? String, "aaaa0000.2", "asked again from there")
        let refusedAgain = try await second.inbox.arrived(id("t"), waiting: 100)
        XCTAssertFalse(refusedAgain, "a refused stream is not asked of Verbinal")

        app.setRunning(false)
        await second.end.close()
        let closedAgain = try await inbox.take(method("notifications/events/event"))
        let firstID = (closed["params"] as? [String: Any])?["eventId"] as? String
        let secondID = (closedAgain["params"] as? [String: Any])?["eventId"] as? String
        XCTAssertNotNil(firstID)
        XCTAssertNotEqual(firstID, secondID, "each closing an event of its own")
    }

    /// While Verbinal is away each stream beats at its interval, once: not twice when its id is asked for
    /// again, nor when Verbinal comes and goes within an interval.
    func testWhileAwayEachStreamBeatsAtItsIntervalOnce() async throws {
        let app = BridgeFakeApp()
        let (_, client, inbox, _) = start(app, heartbeats: 100...1_000)
        let beat: ([String: Any]) -> Bool = { ($0["method"] as? String) == "notifications/events/heartbeat" }
        let every = Duration.milliseconds(150)
        try await request(client, "s", "events/stream", ["name": "request.finished", "heartbeatMs": 150])
        _ = try await inbox.take(method("notifications/events/active"))
        try await assertBeatsOnce(inbox, beat, every: every, "every 150 ms, again and again")

        try await client.send(JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": "s"]]))
        try await request(client, "s", "events/stream", ["name": "request.finished", "heartbeatMs": 150])
        _ = try await inbox.take(method("notifications/events/active"))
        try await assertBeatsOnce(inbox, beat, every: every, "the same id asked again beats once")

        // Verbinal comes and goes just after a beat of a slow stream: its next beat is the new one's, a
        // second after Verbinal went, and no other comes before.
        let slow: ([String: Any]) -> Bool = { frame in
            beat(frame) && ((frame["params"] as? [String: Any])?["_meta"] as? [String: Any])?[
                "io.modelcontextprotocol/subscriptionId"] as? String == "u"
        }
        try await request(client, "u", "events/stream", ["name": "request.finished", "heartbeatMs": 1_000])
        _ = try await inbox.take(method("notifications/events/active"))
        _ = try await inbox.take(slow)
        // Well into the interval, so that a beat left from before would come visibly early.
        try await Task.sleep(for: .milliseconds(300))
        app.setRunning(true)
        let link = try await app.link()
        _ = try await link.inbox.take(id("u"))
        app.setRunning(false)
        _ = inbox.takeAll(slow)
        let closed = ContinuousClock.now
        await link.end.close()
        _ = try await inbox.take(slow)
        let first = ContinuousClock.now
        XCTAssertGreaterThanOrEqual(first - closed, .seconds(1), "Verbinal come and gone: the next beat is the new one's")
        try await Task.sleep(for: .milliseconds(200))
        let more = inbox.takeAll(slow)
        XCTAssertLessThanOrEqual(more, Int((ContinuousClock.now - first) / .seconds(1)), "and one beat, not two")
    }

    /// Beats counted until there are three and most of a second has gone: no more than a timer every
    /// `every` could send in that long, however slow the machine.
    private func assertBeatsOnce(_ inbox: BridgeInbox, _ beat: ([String: Any]) -> Bool, every: Duration,
                                 _ message: String) async throws {
        _ = inbox.takeAll(beat)
        let start = ContinuousClock.now
        var count = 0
        while count < 3 || ContinuousClock.now - start < .milliseconds(900) {
            guard ContinuousClock.now - start < .seconds(5) else { break }
            try await Task.sleep(for: .milliseconds(10))
            count += inbox.takeAll(beat)
        }
        let elapsed = ContinuousClock.now - start
        XCTAssertGreaterThanOrEqual(count, 3, message)
        // One more for a beat already on its way when the count began.
        XCTAssertLessThanOrEqual(count, Int(elapsed / every) + 2, message)
    }

    /// A stream the client cancels while Verbinal serves it is cancelled at Verbinal too, and nothing more
    /// Verbinal says of it reaches the client.
    func testAStreamCancelledIsCancelledAtVerbinal() async throws {
        let app = BridgeFakeApp()
        app.setRunning(true)
        let (_, client, inbox, _) = start(app)
        try await request(client, "s", "events/stream", ["name": "request.finished"])
        let link = try await app.link(after: 0)
        _ = try await link.inbox.take(id("s"))
        try await notice(link.end, "notifications/events/active", "s", ["cursor": "aaaa0000.1", "truncated": false,
                                                                         "heartbeatMs": 30_000])
        _ = try await inbox.take(method("notifications/events/active"))
        try await client.send(JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": "s"]]))
        let cancelled = try await link.inbox.take(method("notifications/cancelled"))
        XCTAssertEqual((cancelled["params"] as? [String: Any])?["requestId"] as? String, "s")
        try await notice(link.end, "notifications/events/event", "s", ["eventId": "aaaa0000.2", "name": "request.finished",
                                                                       "cursor": "aaaa0000.2"])
        let told = try await inbox.arrived(method("notifications/events/event"), waiting: 100)
        XCTAssertFalse(told, "sent as it was cancelled: dropped")
    }

    /// A stream Verbinal ended, whose answer Verbinal took with it as it quit, is answered by the bridge,
    /// once, and not asked of Verbinal again when it is back.
    func testAStreamVerbinalEndedIsAnsweredThoughVerbinalQuitBeforeItsAnswer() async throws {
        let app = BridgeFakeApp()
        app.setRunning(true)
        let (_, client, inbox, _) = start(app)
        try await request(client, "s", "events/stream", ["name": "request.finished", "cursor": NSNull()])
        let first = try await app.link(after: 0)
        _ = try await first.inbox.take(id("s"))
        try await notice(first.end, "notifications/events/active", "s", ["cursor": "aaaa0000.3", "truncated": false,
                                                                          "heartbeatMs": 30_000])
        _ = try await inbox.take(method("notifications/events/active"))
        try await notice(first.end, "notifications/events/terminated", "s",
                         ["error": ["code": -32_024, "message": "Forbidden", "data": ["reason": "Your session ended."]]])
        _ = try await inbox.take(method("notifications/events/terminated"))

        app.setRunning(false)
        await first.end.close()
        let last = try await inbox.take(id("s"))
        XCTAssertEqual((last["result"] as? [String: Any])?["resultType"] as? String, "complete", "its answer, from the bridge")
        app.setRunning(true)
        let second = try await app.link(after: 1)
        let askedAgain = try await second.inbox.arrived(id("s"), waiting: 150)
        XCTAssertFalse(askedAgain, "an ended stream is not asked of Verbinal again")
        let toldTwice = try await inbox.arrived({ ($0["method"] as? String) == "notifications/events/terminated" || ($0["id"] as? String) == "s" },
                                              waiting: 50)
        XCTAssertFalse(toldTwice, "nothing more for it")
        // Answered, it is forgotten: its id may be a new stream's.
        try await request(client, "s", "events/stream", ["name": "request.finished"])
        _ = try await second.inbox.take(id("s"))
    }
}
