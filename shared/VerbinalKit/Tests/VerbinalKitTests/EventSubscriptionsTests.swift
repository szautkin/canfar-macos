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

    private let catalogue = EventCatalogue([EventType("a.one", "", fields: [])])

    private func request(cursor: String) -> JSONRPCRequest {
        JSONRPCRequest(id: .int(1), method: EventsWire.stream,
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
        let stream = AgentEventStream(launch: "0000abcd")
        let subscriptions = EventSubscriptions(catalogue: catalogue, stream: stream, gate: nil)
        await subscriptions.serve(Line(broken: true))
        let refused = await subscriptions.stream(request(cursor: "0000abcd.0"), session: UUID())
        XCTAssertNil(refused)
        try await until { await subscriptions.cancel(.int(1)) == false }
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
}
