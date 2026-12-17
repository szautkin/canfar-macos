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
    /// The streams open now, by their request's id.
    private var open: [JSONRPCID: Task<Void, Never>] = [:]
    /// What each is, for the person (D4).
    private var shown: [JSONRPCID: OpenStreams.Stream] = [:]
    /// The session they listen for: a connection's one.
    private var session: UUID?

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
        // An id is one request's while it is open: a second would be told the first one's events.
        guard open[request.id] == nil else {
            return .failure(id: request.id, error: JSONRPCErrorPayload(
                code: JSONRPCErrorCode.invalidRequest, message: "A stream with this id is open: each request needs an id of its own."))
        }
        let asked: Asked
        switch await check(request, session: session) {
        case .refused(let refusal): return .failure(id: request.id, error: refusal)
        case .asked(let checked): asked = checked
        }
        let heartbeat = min(max(asked.subscription.heartbeatMs ?? timing.heartbeat, timing.heartbeats.lowerBound),
                            timing.heartbeats.upperBound)
        let id = request.id
        open[id] = Task { await self.run(id, asked, heartbeatMs: heartbeat, session: session) }
        shown[id] = OpenStreams.Stream(id: id, name: asked.subscription.name, since: Date())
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
        for id in Array(open.keys) {
            open[id]?.cancel()
            await end(id, because: reason)
        }
    }

    /// The connection closed: every stream stops, with nothing more to send. Its row goes with it.
    func close() {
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
        while true {
            for told in page.events {
                guard await send(id, EventsWire.event(id, wire(told), cursor: stream.eventID(told))) else { return }
            }
            let wait = page.hasMore ? 0 : Double(heartbeatMs) / 1000
            page = await stream.read(after: page.cursor, limit: asked.limit, waiting: wait, notBefore: asked.floor,
                                     matching: asked.filter)
            guard !Task.isCancelled, open[id] != nil else { return }
            // Nothing reaches a session the person no longer allows, though it ended unsaid (E6).
            if let gate, !(await gate.isAllowed(session)) {
                return await end(id, because: await refusal(session))
            }
            if page.truncated {
                guard await send(id, EventsWire.active(id, cursor: page.start, truncated: true, heartbeatMs: heartbeatMs))
                else { return }
            }
            if page.events.isEmpty {
                guard await send(id, EventsWire.heartbeat(id, cursor: page.cursor)) else { return }
            }
        }
    }

    /// Sends `frame` for stream `id` while it is open: false once it has ended.
    private func send(_ id: JSONRPCID, _ frame: Data) async -> Bool {
        guard open[id] != nil else { return false }
        try? await transport?.send(frame)
        return true
    }

    /// Ends stream `id` if it is still open: nothing more is sent for it but `terminated`, saying
    /// `reason`, and its answer.
    private func end(_ id: JSONRPCID, because reason: String) async {
        guard forget(id) != nil else { return }
        logger.info("a stream of events ended, saying why")
        try? await transport?.send(EventsWire.terminated(id, reason: reason))
        try? await transport?.send(EventsWire.complete(id))
        await tellRecorder()
    }

    /// Stream `id` is open no more: its task, if it was.
    private func forget(_ id: JSONRPCID) -> Task<Void, Never>? {
        shown[id] = nil
        return open.removeValue(forKey: id)
    }

    /// Tells the person's list what is open now, the oldest first.
    private func tellRecorder() async {
        guard let recorder, let session else { return }
        let streams = shown.values.sorted { ($0.since, "\($0.id)") < ($1.since, "\($1.id)") }
        await recorder.listening(session, to: OpenStreams(streams))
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
