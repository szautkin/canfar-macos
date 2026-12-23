// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
@testable import MCPCore
import XCTest
@testable import VerbinalKit

/// The Events extension's surface beside the oracle (plan 96 tier 2): what discovery offers,
/// `events/list`, and how a request that cannot be served is refused.
final class EventsWireTests: XCTestCase {

    private static let catalogue = EventsStreamOracleTests.StreamWorld.catalogue

    /// A connection of this test, closed and waited for when it ends.
    private func connect(events: Bool, tools: [any AITool] = [], catalogue: EventCatalogue = EventsWireTests.catalogue,
                         recorder: (any AgentSessionRecorder)? = nil) async throws -> Connection {
        let connection = try await Connection(events: events, tools: tools, catalogue: catalogue, recorder: recorder)
        addTeardownBlock { await connection.close() }
        return connection
    }

    func testDiscoveryOffersEventsOnlyWithACatalogue() async throws {
        let offering = try await connect(events: true)
        let capabilities = try await offering.request("server/discover")["capabilities"] as? [String: Any]
        let extensions = capabilities?["extensions"] as? [String: Any]
        XCTAssertEqual((extensions?[EventsWire.extensionID] as? [String: Any])?.count, 0, "offered, with no list-change notices")

        let plain = try await connect(events: false)
        let none = try await plain.request("server/discover")["capabilities"] as? [String: Any]
        XCTAssertNil(none?["extensions"], "nothing offered without events")
        let refused = try await plain.answer("events/list")
        XCTAssertEqual((refused["error"] as? [String: Any])?["code"] as? Int, JSONRPCErrorCode.methodNotFound)
    }

    func testTheListGivesEveryEventWithItsDeliveryAndSchemas() async throws {
        let connection = try await connect(events: true)
        let result = try await connection.request("events/list")
        XCTAssertEqual(result["resultType"] as? String, "complete")
        XCTAssertNil(result["nextCursor"], "one page")
        let events = try XCTUnwrap(result["events"] as? [[String: Any]])
        XCTAssertEqual(events.compactMap { $0["name"] as? String }, Self.catalogue.types.map(\.name))
        for (event, type) in zip(events, Self.catalogue.types) {
            XCTAssertEqual(event["description"] as? String, type.description)
            XCTAssertEqual(event["delivery"] as? [String], ["push", "poll"], "no webhook: a local app has no address")
            XCTAssertEqual(try Self.value(event["inputSchema"]), type.inputSchema, type.name)
            XCTAssertEqual(try Self.value(event["payloadSchema"]), type.payloadSchema, type.name)
        }
    }

    /// What only the bridge tells (plan 96 tier 3) is listed pushed only: a poll is refused, saying where it is
    /// told; a stream of it opens, and hears nothing from Verbinal itself.
    func testTheBridgesOwnEventsArePushedOnly() async throws {
        let connection = try await connect(events: true, catalogue: EventCatalogue(Self.catalogue.types + EventCatalogue.bridge))
        let answer = try await connection.request("events/list")
        let listed = try XCTUnwrap(answer["events"] as? [[String: Any]])
        for name in [EventsWire.closedEvent, EventsWire.backEvent] {
            let event = try XCTUnwrap(listed.first { $0["name"] as? String == name }, name)
            XCTAssertEqual(event["delivery"] as? [String], ["push"], name)
            XCTAssertEqual(((event["payloadSchema"] as? [String: Any])?["properties"] as? [String: Any])?.count, 0, "no data")
            let polled = try await connection.answer(EventsWire.poll, ["name": name])
            let error = polled["error"] as? [String: Any]
            XCTAssertEqual(error?["code"] as? Int, JSONRPCErrorCode.invalidParams, name)
            XCTAssertTrue((error?["message"] as? String ?? "").contains("events/stream"), name)
        }
        XCTAssertEqual(listed.first { $0["name"] as? String == "b.one" }?["delivery"] as? [String], ["push", "poll"])
        let active = try await connection.open("s", EventsWire.backEvent)
        XCTAssertEqual((active["params"] as? [String: Any])?["truncated"] as? Bool, false)
    }

    /// A reader of what is kept (`list_events`) is given only kept events: the bridge's own are refused by
    /// name or family, saying where they are told, and left out of every event or a family that has others.
    func testAReaderOfWhatIsKeptIsNeverGivenTheBridgesOwn() throws {
        let catalogue = EventCatalogue(Self.catalogue.types + EventCatalogue.bridge
            + [EventType("verbinal.kept", "Kept.", fields: [])])
        XCTAssertEqual(try catalogue.select(nil).map(\.name), ["a.one", "a.two", "b.one", "verbinal.kept"])
        XCTAssertEqual(try catalogue.select([]).map(\.name), ["a.one", "a.two", "b.one", "verbinal.kept"])
        XCTAssertEqual(try catalogue.select(["verbinal.*"]).map(\.name), ["verbinal.kept"], "the family's kept ones")
        XCTAssertEqual(try catalogue.select(["b.one", "verbinal.kept"]).map(\.name), ["b.one", "verbinal.kept"])
        for names in [[EventsWire.closedEvent], [EventsWire.backEvent], ["b.one", EventsWire.backEvent]] {
            XCTAssertThrowsError(try catalogue.select(names), "\(names)") { error in
                XCTAssertEqual(error as? EventReadError, .notKept(names.last!))
                XCTAssertTrue("\(error)".contains("events/stream"))
            }
        }
        XCTAssertThrowsError(try EventCatalogue(EventCatalogue.bridge).select(["verbinal.*"])) { error in
            XCTAssertEqual(error as? EventReadError, .notKept("verbinal.*"), "a family of nothing kept")
        }
        XCTAssertThrowsError(try catalogue.select(["c.one"])) { error in
            guard case .unknownEvent(_, let known)? = error as? EventReadError else { return XCTFail("\(error)") }
            XCTAssertFalse(known.contains(EventsWire.closedEvent), "the events it can read, and only those")
        }
    }

    func testARequestThatCannotBeServedIsRefusedSayingWhy() async throws {
        let connection = try await connect(events: true)
        let unknown = try await connection.answer("events/poll", ["name": "c.one"])
        let error = unknown["error"] as? [String: Any]
        XCTAssertEqual(error?["code"] as? Int, EventsWire.Code.notFound)
        XCTAssertEqual((error?["data"] as? [String: Any])?["kind"] as? String, "event")
        XCTAssertTrue((error?["message"] as? String ?? "").contains("events/list"), "says where the events are listed")

        let wrong: [[String: Any]] = [[:], ["name": 5], ["name": "b.one", "arguments": "k"], ["name": "b.one", "cursor": 3],
                                      ["name": "b.one", "maxAgeMs": -1], ["name": "b.one", "maxEvents": 0],
                                      ["name": "b.one", "heartbeatMs": 0], ["name": "b.one", "maxEvents": 1.5],
                                      ["name": "b.one", "arguments": ["mine": true]]]
        for params in wrong {
            for method in ["events/poll", "events/stream"] {
                let answer = try await connection.answer(method, params)
                let error = answer["error"] as? [String: Any]
                XCTAssertEqual(error?["code"] as? Int, JSONRPCErrorCode.invalidParams, "\(method) \(params)")
                XCTAssertFalse((error?["message"] as? String ?? "").isEmpty, "says why: \(method) \(params)")
            }
        }
    }

    func testASubscriptionIsReadFromItsParams() throws {
        func parse(_ object: [String: Any]) throws -> EventsWire.Subscription {
            try EventsWire.Subscription.parse(JSONSerialization.data(withJSONObject: object)).get()
        }
        let full = try parse(["name": "b.one", "arguments": ["k": "x"], "cursor": "0000abcd.4", "maxAgeMs": 300_000,
                              "maxEvents": 20, "heartbeatMs": 15_000.0])
        XCTAssertEqual(full, EventsWire.Subscription(name: "b.one", arguments: ["k": .string("x")], cursor: "0000abcd.4",
                                                     maxAge: 300, maxEvents: 20, heartbeatMs: 15_000))
        let bare = try parse(["name": "b.one", "cursor": NSNull()])
        XCTAssertEqual(bare, EventsWire.Subscription(name: "b.one", arguments: [:], cursor: nil, maxAge: nil, maxEvents: nil,
                                                     heartbeatMs: nil), "absent means null: from now")
        XCTAssertEqual(try parse(["name": "b.one", "maxAgeMs": 0]).maxAge, 0, "no replay at all")
        XCTAssertThrowsError(try EventsWire.Subscription.parse(nil).get(), "no params")
        // A whole number written with a point or an exponent is still whole; a fraction is not.
        let written = try EventsWire.Subscription.parse(Data(#"{"name":"b.one","heartbeatMs":15000.0,"maxEvents":2e1}"#.utf8)).get()
        XCTAssertEqual(written.heartbeatMs, 15_000)
        XCTAssertEqual(written.maxEvents, 20)
        for fraction in [#""maxEvents":20.5"#, #""heartbeatMs":0.5"#, #""maxAgeMs":-0.5"#, #""maxEvents":1e30"#] {
            XCTAssertThrowsError(try EventsWire.Subscription.parse(Data(#"{"name":"b.one",\#(fraction)}"#.utf8)).get(), fraction)
        }
    }

    /// One stream to an id: a request reusing the id of a stream still open is refused, and the stream
    /// open goes on alone.
    func testAStreamsIdIsItsOwn() async throws {
        let connection = try await connect(events: true)
        _ = try await connection.open("s", "b.one")
        let again = try await connection.answer(EventsWire.stream, ["name": "b.one"], id: "s")
        XCTAssertEqual((again["error"] as? [String: Any])?["code"] as? Int, JSONRPCErrorCode.invalidRequest, "\(again)")
        _ = await connection.stream.append("b.one", ["k": .string("x")], session: nil)
        let told = try await connection.inbox.take { $0["method"] as? String == EventsWire.event }
        XCTAssertEqual(Connection.subscription(told), "s")
        // One reader is back waiting for the next event: a second stream of this id would be another.
        try await connection.waiting(1, "one stream of this id")
        _ = try await connection.request("ping")
        XCTAssertEqual(connection.inbox.peek().filter { $0["method"] as? String == EventsWire.event }.count, 1, "told once")
        XCTAssertEqual(connection.inbox.peek().filter { $0["method"] as? String == EventsWire.active }.count, 1)
    }

    /// A heartbeat says a stream was quiet for its interval: none comes before.
    func testNoHeartbeatBeforeItsInterval() async throws {
        let connection = try await connect(events: true)
        _ = try await connection.open("now", "b.one")
        _ = try await connection.open("then", "b.one", cursor: "0000abcd.0")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertFalse(connection.inbox.peek().contains { $0["method"] as? String == EventsWire.heartbeat },
                       "the interval is 30 s")
    }

    /// A stream that ends leaves nothing waiting: cancelled, ended by the person, or its connection gone.
    func testAStreamThatEndsStopsListening() async throws {
        let connection = try await connect(events: true)
        _ = try await connection.open("a", "b.one")
        _ = try await connection.open("b", "b.one")
        _ = try await connection.open("c", "b.one")
        try await connection.waiting(3)
        try await connection.notify("notifications/cancelled", ["requestId": "a"])
        try await connection.waiting(2, "a cancelled stream stops waiting at once")
        await connection.service.endStream(.string("b"), because: "Stopped for the test.")
        try await connection.waiting(1, "a stream the person stopped stops waiting at once")
        await connection.service.endSubscriptions(because: "Closed for the test.")
        try await connection.waiting(0, "an ended stream stops waiting at once")

        let other = try await connect(events: true)
        _ = try await other.open("d", "b.one")
        try await other.waiting(1)
        await other.client.close()
        try await other.waiting(0, "a stream whose connection closed stops waiting")
    }

    /// The person sees what each session listens to, as each stream opens and ends, and can stop one
    /// (D4): it ends saying why, and the others go on.
    func testThePersonSeesEachStreamAndCanStopIt() async throws {
        let heard = Listening()
        let connection = try await connect(events: true, recorder: heard)
        _ = try await connection.open("a", "b.one")
        _ = try await connection.open("b", "a.two")
        // The recorder is told beside the stream's confirmation, not before it.
        try await heard.wait(forStreams: 2)
        let both = await heard.lists.last
        XCTAssertEqual(both?.streams.map(\.id), [.string("a"), .string("b")], "the oldest first")
        XCTAssertEqual(both?.streams.map(\.name), ["b.one", "a.two"])

        await connection.service.endStream(.string("a"), because: "Stopped for the test.")
        let ended = try await connection.inbox.take { $0["method"] as? String == EventsWire.terminated }
        XCTAssertEqual(Connection.subscription(ended), "a")
        let error = (ended["params"] as? [String: Any])?["error"] as? [String: Any]
        XCTAssertEqual((error?["data"] as? [String: Any])?["reason"] as? String, "Stopped for the test.")
        _ = try await connection.inbox.take { ($0["id"] as? String) == "a" }
        try await heard.wait(forStreams: 1)
        let left = await heard.lists.last
        XCTAssertEqual(left?.streams.map(\.id), [.string("b")])
        _ = await connection.stream.append("a.two", ["k": .string("x")], session: nil)
        let told = try await connection.inbox.take { $0["method"] as? String == EventsWire.event }
        XCTAssertEqual(Connection.subscription(told), "b", "the other goes on")

        try await connection.notify("notifications/cancelled", ["requestId": "b"])
        try await heard.wait(forStreams: 0)
        let lists = await heard.lists
        XCTAssertEqual(lists.last?.streams, [], "cancelled: none left")
        let orders = lists.map(\.order)
        XCTAssertEqual(orders, orders.sorted(), "each list later than the one before")
        XCTAssertEqual(Set(orders).count, orders.count)
        let sessions = await heard.sessions
        XCTAssertEqual(Set(sessions).count, 1, "one connection, one session")
    }

    private actor Listening: AgentSessionRecorder {
        var lists: [OpenStreams] = []
        var sessions: [UUID] = []
        func opened(_ session: UUID, client: String, relay: RelayIdentity?) async {}
        func callBegan(_ session: UUID, call: UUID, tool: String) async {}
        func callEnded(_ session: UUID, call: UUID, tool: String, traced: AIToolRouter.Traced) async -> Int? { nil }
        func closed(_ session: UUID) async {}
        /// Waits, at most 5 s, until the last list told has `count` streams; the caller checks it.
        func wait(forStreams count: Int) async throws {
            for _ in 0..<1_000 where lists.last?.streams.count != count { try await Task.sleep(for: .milliseconds(5)) }
        }
        func listening(_ session: UUID, to streams: OpenStreams) async {
            lists.append(streams)
            sessions.append(session)
        }
    }

    /// With events offered, a cancel that is not a stream's still cancels its call.
    func testACancelledCallStopsBesideTheStreams() async throws {
        let cancelled = Locked(false)
        let started = Locked(false)
        let connection = try await connect(events: true, tools: [SlowTool(started: started, cancelled: cancelled)])
        _ = try await connection.open("s", "b.one")
        try await connection.notify("tools/call", ["name": "slow", "arguments": [:]], id: "call")
        for _ in 0..<500 where !started.value { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(started.value, "the call runs before it is cancelled")
        try await connection.notify("notifications/cancelled", ["requestId": "call"])
        for _ in 0..<100 where !cancelled.value { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(cancelled.value, "the call was cancelled")
        try await connection.waiting(1, "the stream goes on")
    }

    func testAStreamsFramesNameIt() throws {
        func object(_ data: Data) throws -> [String: Any] {
            try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        func named(_ frame: [String: Any], _ key: String = "params") -> Any? {
            ((frame[key] as? [String: Any])?["_meta"] as? [String: Any])?[ListSubscriptions.idKey]
        }
        let active = try object(EventsWire.active(.int(7), cursor: "0000abcd.2", truncated: true, heartbeatMs: 30_000))
        XCTAssertEqual(active["method"] as? String, EventsWire.active)
        XCTAssertEqual(named(active) as? Int, 7)
        let terminated = try object(EventsWire.terminated(.string("s"), reason: "Ended."))
        let error = (terminated["params"] as? [String: Any])?["error"] as? [String: Any]
        XCTAssertEqual(error?["code"] as? Int, EventsWire.Code.forbidden)
        XCTAssertEqual(error?["message"] as? String, "Forbidden")
        XCTAssertEqual((error?["data"] as? [String: Any])?["reason"] as? String, "Ended.")
        XCTAssertEqual(named(terminated) as? String, "s")
        let complete = try object(EventsWire.complete(.string("s")))
        XCTAssertEqual(complete["id"] as? String, "s")
        XCTAssertEqual((complete["result"] as? [String: Any])?["resultType"] as? String, "complete")
        XCTAssertEqual(named(complete, "result") as? String, "s")
    }

    private static func value(_ any: Any?) throws -> JSONValue {
        let data = try JSONSerialization.data(withJSONObject: try XCTUnwrap(any))
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    /// A client on 2026-07-28 at the app's own service.
    private final class Connection: @unchecked Sendable {
        let client: InMemoryTransport
        let inbox: TestInbox
        let stream = AgentEventStream(capacity: 8, launch: "0000abcd")
        let service: MCPBridgeService
        let serving: Task<Void, Never>
        private var requests = 0

        init(events: Bool, tools: [any AITool] = [], catalogue: EventCatalogue = EventsWireTests.catalogue,
             recorder: (any AgentSessionRecorder)? = nil) async throws {
            let (clientEnd, appEnd) = InMemoryTransport.pair()
            client = clientEnd
            inbox = TestInbox(clientEnd)
            let service = MCPBridgeService(
                router: AIToolRouter(tools: tools, auditSink: CapturingAuditSink()),
                identity: .init(name: "Verbinal", version: "1.4.4"),
                services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8),
                                events: events ? .init(stream: stream, catalogue: catalogue) : nil, recorder: recorder))
            self.service = service
            serving = Task { await service.serve(on: appEnd) }
        }

        static func subscription(_ frame: [String: Any]) -> String? {
            ((frame["params"] as? [String: Any])?["_meta"] as? [String: Any])?[ListSubscriptions.idKey] as? String
        }

        /// Opens a stream; returns its `active`.
        func open(_ id: String, _ name: String, cursor: String? = nil) async throws -> [String: Any] {
            try await notify(EventsWire.stream, ["name": name, "cursor": cursor ?? NSNull()], id: id)
            return try await inbox.take { $0["method"] as? String == EventsWire.active && Self.subscription($0) == id }
        }

        /// Sends a request, as `id`, or a notification, without waiting for anything.
        func notify(_ method: String, _ params: [String: Any], id: String? = nil) async throws {
            var params = params
            params["_meta"] = modernMeta(client: "test")
            var frame: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
            if let id { frame["id"] = id }
            try await client.send(try JSONSerialization.data(withJSONObject: frame))
        }

        /// Waits, at most 2 s, until `count` readers wait on the stream.
        func waiting(_ count: Int, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) async throws {
            for _ in 0..<200 where await stream.waitingReaders != count { try await Task.sleep(for: .milliseconds(10)) }
            let now = await stream.waitingReaders
            XCTAssertEqual(now, count, message, file: file, line: line)
        }

        func close() async {
            await client.close()
            serving.cancel()
            await serving.value
            await inbox.stop()
        }

        func answer(_ method: String, _ params: [String: Any] = [:], id: String? = nil) async throws -> [String: Any] {
            requests += 1
            let id = id ?? "request-\(requests)"
            try await notify(method, params, id: id)
            return try await inbox.take { ($0["id"] as? String) == id }
        }

        func request(_ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
            let answer = try await answer(method, params)
            return try XCTUnwrap(answer["result"] as? [String: Any], "\(answer)")
        }
    }
}
