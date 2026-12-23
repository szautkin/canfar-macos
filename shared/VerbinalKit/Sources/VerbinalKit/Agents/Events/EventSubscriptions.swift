// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (EventsWireOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore
import os

/// How often a stream's heartbeat comes, and a poller polls (plan 96 tier 2).
public struct EventTiming: Sendable {
    /// The heartbeats granted, in milliseconds, and the one when the client suggests none.
    public var heartbeats: ClosedRange<Int>
    public var heartbeat: Int
    /// How long a poller waits before polling again, when nothing more is waiting.
    public var nextPollMs: Int

    public init(heartbeats: ClosedRange<Int> = EventsWire.heartbeats, heartbeat: Int = EventsWire.defaultHeartbeat,
                nextPollMs: Int = 2_000) {
        self.heartbeats = heartbeats
        self.heartbeat = heartbeat
        self.nextPollMs = nextPollMs
    }

    public static let standard = EventTiming()
}

/// One connection's events over MCP (plan 96 tier 2): `events/list`, `events/poll` and
/// `events/stream`, read from the app's stream and catalogue.
///
/// - **Only for an allowed session (E6).** A poll or a stream of a session the person has not allowed
///   is refused. A stream ends, `terminated`, when its session ends or the person closes the
///   connection; a session that ended unsaid (for want of calls) is found at the stream's next read,
///   before anything is sent. Listening is not a call: it never keeps a session from ending.
/// - **First things first (E1).** A stream's first message is `active`; every message names it;
///   nothing follows its end.
/// - **Only what was asked (E2).** Each gets the events that match its name and arguments, once and
///   in order, or is told `truncated`. A cursor of null starts from now, as the extension says.
actor EventSubscriptions {
    static let defaultMaxEvents = 50
    static let mostEvents = 200

    private let catalogue: EventCatalogue
    private let stream: AgentEventStream
    private let gate: (any AgentSessionGate)?
    private let timing: EventTiming
    private let logger = Logger(subsystem: "com.codebg.Verbinal.agent", category: "events")
    private let recorder: (any AgentSessionRecorder)?
    private var transport: (any MCPTransport)?
    private var isClosed = false
    /// The streams open now, by their request's id.
    private var open: [JSONRPCID: Task<Void, Never>] = [:]
    /// What each is, for the person (D4), the oldest first.
    private var shown: [OpenStreams.Stream] = []
    /// The session they listen for: a connection's one.
    private var session: UUID?
    /// The last frame's write: each waits for the one before, so none passes another on its way.
    private var lastWrite: Task<Bool, Never>?

    init(catalogue: EventCatalogue, stream: AgentEventStream, gate: (any AgentSessionGate)?, timing: EventTiming = .standard,
         recorder: (any AgentSessionRecorder)? = nil) {
        self.catalogue = catalogue
        self.stream = stream
        self.gate = gate
        self.timing = timing
        self.recorder = recorder
    }

    func serve(_ transport: any MCPTransport) {
        self.transport = transport
    }

    // MARK: - events/list

    func list(_ id: JSONRPCID) -> JSONRPCResponse {
        let events: [JSONValue] = catalogue.types.map { type in
            .object(["name": .string(type.name), "description": .string(type.description),
                     "delivery": .array((type.kept ? EventsWire.delivery : ["push"]).map(JSONValue.string)),
                     "inputSchema": type.inputSchema, "payloadSchema": type.payloadSchema])
        }
        return MCPReply.success(id: id, body: JSONValue.object(["resultType": .string("complete"), "events": .array(events)]))
    }

    // MARK: - events/poll

    func poll(_ request: JSONRPCRequest, session: UUID) async -> JSONRPCResponse {
        let asked: Asked
        switch await check(request, session: session) {
        case .refused(let refusal): return .failure(id: request.id, error: refusal)
        case .asked(let checked): asked = checked
        }
        // What only the bridge tells is pushed, never kept to poll. The name is one of the catalogue's.
        if let type = catalogue.types.first(where: { $0.name == asked.subscription.name }), !type.kept {
            return .failure(id: request.id, error: invalid(EventReadError.notKept(asked.subscription.name).description))
        }
        let page: EventPage
        if let cursor = asked.subscription.cursor {
            page = await stream.read(after: cursor, limit: asked.limit, notBefore: asked.floor, matching: asked.filter)
        } else {
            let now = stream.cursor(at: await stream.head)
            page = EventPage(events: [], cursor: now, start: now, truncated: false, hasMore: false)
        }
        return MCPReply.success(id: request.id, body: JSONValue.object([
            "resultType": .string("complete"), "events": .array(page.events.map { .object(wire($0)) }),
            "cursor": .string(page.cursor), "truncated": .bool(page.truncated), "hasMore": .bool(page.hasMore),
            "nextPollMs": .int(timing.nextPollMs)]))
    }

    // MARK: - events/stream

    /// Opens a stream: nil when it opened (it is answered at its end), or its refusal.
    func stream(_ request: JSONRPCRequest, session: UUID) async -> JSONRPCResponse? {
        let asked: Asked
        switch await check(request, session: session) {
        case .refused(let refusal): return .failure(id: request.id, error: refusal)
        case .asked(let checked): asked = checked
        }
        // Looked at after the check, which waits: the connection may have closed, or another opened, meanwhile.
        guard !isClosed else { return nil }
        // An id is one request's while it is open: a second would be told the first one's events.
        guard open[request.id] == nil else {
            return .failure(id: request.id, error: JSONRPCErrorPayload(
                code: JSONRPCErrorCode.invalidRequest, message: "A stream with this id is open: each request needs an id of its own."))
        }
        let heartbeat = min(max(asked.subscription.heartbeatMs ?? timing.heartbeat, timing.heartbeats.lowerBound),
                            timing.heartbeats.upperBound)
        let id = request.id
        open[id] = Task { await self.run(id, asked, heartbeatMs: heartbeat, session: session) }
        shown.append(OpenStreams.Stream(id: id, name: asked.subscription.name, since: Date()))
        self.session = session
        await tellRecorder()
        return nil
    }

    /// The client cancelled `id`: true when it was one of the streams. Nothing more is sent for it.
    func cancel(_ id: JSONRPCID) async -> Bool {
        guard let task = forget(id) else { return false }
        task.cancel()
        await tellRecorder()
        return true
    }

    /// The person stops stream `id` (D4): it ends, saying `reason`.
    func stop(_ id: JSONRPCID, because reason: String) async {
        open[id]?.cancel()
        await end(id, because: reason)
    }

    /// Every stream ends, `terminated`, saying `reason`, then answered: the session ended, or the
    /// person closed the connection.
    func endAll(because reason: String) async {
        // All at once, before anything is sent: none goes on while another is told.
        let ending = shown.map(\.id)
        guard !ending.isEmpty else { return }
        for id in ending { forget(id)?.cancel() }
        for id in ending { await farewell(id, because: reason) }
        await tellRecorder()
    }

    /// The connection closed: every stream stops, with nothing more to send. Its row goes with it.
    func close() {
        isClosed = true
        for task in open.values { task.cancel() }
        open.removeAll()
        shown.removeAll()
    }

    // MARK: - A stream's life

    private func run(_ id: JSONRPCID, _ asked: Asked, heartbeatMs: Int, session: UUID) async {
        var page: EventPage
        if let cursor = asked.subscription.cursor {
            page = await stream.read(after: cursor, limit: asked.limit, notBefore: asked.floor, matching: asked.filter)
        } else {
            let now = stream.cursor(at: await stream.head)
            page = EventPage(events: [], cursor: now, start: now, truncated: false, hasMore: false)
        }
        guard await send(id, EventsWire.active(id, cursor: page.start, truncated: page.truncated, heartbeatMs: heartbeatMs))
        else { return }
        // The session may have ended since the request was checked: nothing kept is replayed to it.
        guard await stillAllowed(id, session: session) else { return }
        while true {
            for told in page.events {
                guard await send(id, EventsWire.event(id, wire(told), cursor: stream.eventID(told))) else { return }
            }
            let wait = page.hasMore ? 0 : Double(heartbeatMs) / 1000
            page = await stream.read(after: page.cursor, limit: asked.limit, waiting: wait, notBefore: asked.floor,
                                     matching: asked.filter)
            guard !Task.isCancelled, open[id] != nil else { return }
            guard await stillAllowed(id, session: session) else { return }
            if page.truncated {
                guard await send(id, EventsWire.active(id, cursor: page.start, truncated: true, heartbeatMs: heartbeatMs))
                else { return }
            }
            if page.events.isEmpty {
                guard await send(id, EventsWire.heartbeat(id, cursor: page.cursor)) else { return }
            }
        }
    }

    /// Nothing reaches a session the person no longer allows, though it ended unsaid (E6): its stream
    /// ends, saying why, and this is false.
    private func stillAllowed(_ id: JSONRPCID, session: UUID) async -> Bool {
        guard let gate, !(await gate.isAllowed(session)) else { return true }
        await end(id, because: await refusal(session))
        return false
    }

    /// Sends `frame` for stream `id` while it is open: false once it has ended, or when it cannot be
    /// written, which stops it.
    private func send(_ id: JSONRPCID, _ frame: Data) async -> Bool {
        guard open[id] != nil else { return false }
        if await write(frame) { return true }
        _ = await cancel(id)
        return false
    }

    /// Writes `frame` after those before it: false when the connection could not take it.
    private func write(_ frame: Data) async -> Bool {
        let previous = lastWrite
        let transport = transport
        let next = Task {
            _ = await previous?.value
            do {
                try await transport?.send(frame)
                return true
            } catch {
                return false
            }
        }
        lastWrite = next
        return await next.value
    }

    /// Ends stream `id` if it is still open: nothing more is sent for it but `terminated`, saying
    /// `reason`, and its answer.
    private func end(_ id: JSONRPCID, because reason: String) async {
        guard forget(id) != nil else { return }
        await farewell(id, because: reason)
        await tellRecorder()
    }

    /// The last of stream `id`, already forgotten: `terminated`, then its answer.
    private func farewell(_ id: JSONRPCID, because reason: String) async {
        logger.info("a stream of events ended, saying why")
        // A connection that cannot take them is closing: there is no one left to tell.
        _ = await write(EventsWire.terminated(id, reason: reason))
        _ = await write(EventsWire.complete(id))
    }

    /// Stream `id` is open no more: its task, if it was.
    private func forget(_ id: JSONRPCID) -> Task<Void, Never>? {
        shown.removeAll { $0.id == id }
        return open.removeValue(forKey: id)
    }

    /// Tells the person's list what is open now, the oldest first.
    private func tellRecorder() async {
        guard let recorder, let session else { return }
        await recorder.listening(session, to: OpenStreams(shown))
    }

    // MARK: - Checking a request

    private struct Asked: Sendable {
        let subscription: EventsWire.Subscription
        let filter: @Sendable (EventOccurrence) -> Bool
        let limit: Int
        let floor: Date?
    }

    private enum Checked: Sendable {
        case asked(Asked)
        case refused(JSONRPCErrorPayload)
    }

    /// A poll's or a stream's request, checked: its session, its params, its event, its arguments.
    private func check(_ request: JSONRPCRequest, session: UUID) async -> Checked {
        if let gate, !(await gate.isAllowed(session)) {
            return .refused(JSONRPCErrorPayload(code: EventsWire.Code.forbidden, message: await refusal(session)))
        }
        let subscription: EventsWire.Subscription
        switch EventsWire.Subscription.parse(request.params) {
        case .failure(let refusal): return .refused(invalid(refusal.words))
        case .success(let parsed): subscription = parsed
        }
        guard let type = catalogue.types.first(where: { $0.name == subscription.name }) else {
            return .refused(JSONRPCErrorPayload(
                code: EventsWire.Code.notFound, message: "Verbinal has no event \(subscription.name): events/list lists them.",
                data: .object(["kind": .string("event")])))
        }
        let filter: @Sendable (EventOccurrence) -> Bool
        do {
            filter = try catalogue.filter([type], arguments: subscription.arguments, session: session)
        } catch {
            let words = (error as? EventReadError)?.description ?? String(describing: error)
            return .refused(invalid("\(words) events/list gives each event's arguments."))
        }
        return .asked(Asked(subscription: subscription, filter: filter,
                              limit: min(subscription.maxEvents ?? Self.defaultMaxEvents, Self.mostEvents),
                              floor: subscription.maxAge.map { Date().addingTimeInterval(-$0) }))
    }

    /// Why `session` may not listen, in the words a refused call gets.
    private func refusal(_ session: UUID) async -> String {
        let reason: ToolFailureReason = await gate?.endedBecause(session).map { .sessionEnded(why: $0) } ?? .sessionRequired
        return reason.description
    }

    private func invalid(_ words: String) -> JSONRPCErrorPayload {
        JSONRPCErrorPayload(code: JSONRPCErrorCode.invalidParams, message: words)
    }

    /// An event as the extension has it.
    private func wire(_ occurrence: EventOccurrence) -> [String: JSONValue] {
        ["eventId": .string(stream.eventID(occurrence)), "name": .string(occurrence.name),
         "timestamp": .string(occurrence.timestampText), "data": .object(occurrence.data)]
    }
}
