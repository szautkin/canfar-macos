// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import XCTest
@testable import VerbinalKit

/// A stream's writes and its session, at `EventSubscriptions` itself.
final class EventSubscriptionsTests: XCTestCase {

    /// Keeps the methods it was sent; refuses every frame when broken.
    private final class Line: MCPTransport, @unchecked Sendable {
        let incoming = AsyncThrowingStream<Data, Error> { $0.finish() }
        private let lock = NSLock()
        private var frames: [String] = []
        private let broken: Bool
        init(broken: Bool = false) { self.broken = broken }
        var sent: [String] { lock.withLock { frames } }
        func send(_ payload: Data) async throws {
            if broken { throw MCPTransportError.closed }
            let object = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any]
            lock.withLock { frames.append(object?["method"] as? String ?? "answer") }
        }
        func close() async {}
    }

    /// Allows the first `allowed` askings: the request's own check, then no more.
    private actor Gate: AgentSessionGate {
        private var allowed: Int
        init(allowed: Int) { self.allowed = allowed }
        func isOpen(_ session: UUID) async -> Bool { true }
        func isAllowed(_ session: UUID) async -> Bool {
            allowed -= 1
            return allowed >= 0
        }
    }

    /// Answers no asking until it is opened.
    private actor HeldGate: AgentSessionGate {
        private(set) var asked = 0
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var isHeld = true
        func isOpen(_ session: UUID) async -> Bool { true }
        func isAllowed(_ session: UUID) async -> Bool {
            asked += 1
            if isHeld { await withCheckedContinuation { waiting.append($0) } }
            return true
        }
        func letGo() {
            isHeld = false
            for one in waiting { one.resume() }
            waiting = []
        }
    }

    /// What the person's list of an assistant's streams was told, the newest last.
    private actor PersonsList: AgentSessionRecorder {
        private(set) var told: [[JSONRPCID]] = []
        func listening(_ session: UUID, to streams: OpenStreams) { told.append(streams.streams.map(\.id)) }
        func opened(_ session: UUID, client: String, relay: RelayIdentity?) {}
        func callBegan(_ session: UUID, call: UUID, tool: String) {}
        func callEnded(_ session: UUID, call: UUID, tool: String, traced: AIToolRouter.Traced) -> Int? { nil }
        func closed(_ session: UUID) {}
    }

    /// Counts the frames that reach it, and holds the first until let go.
    private actor SlowLine: MCPTransport {
        nonisolated let incoming = AsyncThrowingStream<Data, Error> { $0.finish() }
        private(set) var arrived = 0
        private var first: CheckedContinuation<Void, Never>?
        func send(_ payload: Data) async throws {
            arrived += 1
            if arrived == 1 { await withCheckedContinuation { first = $0 } }
        }
        func letGo() {
            first?.resume()
            first = nil
        }
        func close() async {}
    }

    private let catalogue = EventCatalogue([EventType("a.one", "", fields: [])])

    private func request(_ id: Int = 1, cursor: String) -> JSONRPCRequest {
        JSONRPCRequest(id: .int(id), method: EventsWire.stream,
                       params: Data(#"{"name":"a.one","cursor":"\#(cursor)"}"#.utf8))
    }

    private func until(_ condition: () async -> Bool) async throws {
        for _ in 0..<5000 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(1))
        }
        XCTFail("never came")
    }

    func testAStreamThatCannotBeWrittenStops() async throws {
        let stream = AgentEventStream(launch: "0000abcd"), list = PersonsList()
        let subscriptions = EventSubscriptions(catalogue: catalogue, stream: stream, gate: nil, recorder: list)
        await subscriptions.serve(Line(broken: true))
        let refused = await subscriptions.stream(request(cursor: "0000abcd.0"), session: UUID())
        XCTAssertNil(refused)
        // Off the list by itself: to cancel it here would stop it.
        try await until { await list.told.last == [] }
        let waiting = await stream.waitingReaders
        XCTAssertEqual(waiting, 0, "it reads on for no one")
    }

    func testASessionThatEndedAfterTheCheckIsReplayedNothing() async throws {
        let stream = AgentEventStream(launch: "0000abcd")
        await stream.append("a.one", [:], session: nil)
        let subscriptions = EventSubscriptions(catalogue: catalogue, stream: stream, gate: Gate(allowed: 1))
        let line = Line()
        await subscriptions.serve(line)
        _ = await subscriptions.stream(request(cursor: "0000abcd.0"), session: UUID())
        try await until { line.sent.last == "answer" }
        XCTAssertEqual(line.sent, ["notifications/events/active", "notifications/events/terminated", "answer"])
    }

    /// Every stream ended at once is off the person's list.
    func testStreamsEndedTogetherAreOffThePersonsList() async throws {
        let list = PersonsList()
        let subscriptions = EventSubscriptions(catalogue: catalogue, stream: AgentEventStream(launch: "0000abcd"), gate: nil,
                                               recorder: list)
        await subscriptions.serve(Line())
        let session = UUID()
        for id in [1, 2] { _ = await subscriptions.stream(request(id, cursor: "0000abcd.0"), session: session) }
        await subscriptions.endAll(because: "The person closed your connection.")
        let told = await list.told
        XCTAssertEqual(told, [[.int(1)], [.int(1), .int(2)], []])
    }

    /// A frame waits for the one before it to be written: none passes another on a slow connection.
    func testAFrameWaitsForTheOneBeforeIt() async throws {
        let subscriptions = EventSubscriptions(catalogue: catalogue, stream: AgentEventStream(launch: "0000abcd"), gate: nil)
        let line = SlowLine(), session = UUID()
        await subscriptions.serve(line)
        _ = await subscriptions.stream(request(1, cursor: "0000abcd.0"), session: session)
        try await until { await line.arrived == 1 }
        _ = await subscriptions.stream(request(2, cursor: "0000abcd.0"), session: session)
        try await Task.sleep(for: .milliseconds(50))
        let early = await line.arrived
        XCTAssertEqual(early, 1, "the second stream's first frame waits")
        await line.letGo()
        try await until { await line.arrived == 2 }
        await subscriptions.close()
    }

    /// Two requests with one id, both being checked: one stream opens, and the other is refused.
    func testOneIdOpensOneStreamThoughTwoAreCheckedAtOnce() async throws {
        let stream = AgentEventStream(launch: "0000abcd"), gate = HeldGate(), session = UUID()
        let subscriptions = EventSubscriptions(catalogue: catalogue, stream: stream, gate: gate)
        await subscriptions.serve(Line())
        let asking = request(cursor: "0000abcd.0")
        async let first = subscriptions.stream(asking, session: session)
        async let second = subscriptions.stream(asking, session: session)
        try await until { await gate.asked == 2 }
        await gate.letGo()
        let refused = await [first, second].compactMap(\.?.error)
        XCTAssertEqual(refused.map(\.code), [JSONRPCErrorCode.invalidRequest])
        try await until { await stream.waitingReaders == 1 }
        let stopped = await subscriptions.cancel(.int(1))
        XCTAssertTrue(stopped)
        try await until { await stream.waitingReaders == 0 }
    }

    /// The connection closed while a stream's request was being checked: nothing opens on it.
    func testNothingOpensOnceTheConnectionHasClosed() async throws {
        let stream = AgentEventStream(launch: "0000abcd"), gate = HeldGate()
        let subscriptions = EventSubscriptions(catalogue: catalogue, stream: stream, gate: gate)
        let line = Line()
        await subscriptions.serve(line)
        async let opening = subscriptions.stream(request(cursor: "0000abcd.0"), session: UUID())
        try await until { await gate.asked == 1 }
        await subscriptions.close()
        await gate.letGo()
        _ = await opening
        let open = await subscriptions.cancel(.int(1))
        XCTAssertFalse(open, "a stream no one can end")
        XCTAssertEqual(line.sent, [])
    }
}
