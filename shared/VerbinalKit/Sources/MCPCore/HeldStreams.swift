// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (EventsBridgeOracleTests): read docs/oracles.md before changing it.

import Foundation

/// The client's streams of events (`events/stream`), held by the bridge (plan 96 tier 3). The
/// `Verbinal mcp` process outlives the app, so a stream outlives Verbinal's restarts: the app serves
/// each one, and the bridge keeps what it takes to ask again from where the client was told it had got
/// to. It also tells what only it can know: that it lost Verbinal (`verbinal.closed`), and that Verbinal
/// is back (`verbinal.back`).
///
/// It knows frames, not time: the bridge sends what it gives back, and beats for each stream while the
/// app is away.
struct HeldStreams {
    struct Held {
        /// The client's request, as it sent it.
        let request: JSONRPCRequest
        let name: String
        /// The last cursor the client was told: in an `active`, an event or a heartbeat.
        var told: String?
        /// The last cursor the app told: where the stream goes on from. Nil until the app has served it.
        var fromApp: String?
        /// The heartbeat granted, once the client has the stream's `active`.
        var heartbeatMs: Int?
        /// Asked again of the app, its new `active` not yet come.
        var resuming = false
        /// Ended, `terminated`: only its answer is to come.
        var ended = false
        /// The app has confirmed it: the bridge did not alone.
        var servedByApp = false

        var confirmed: Bool { heartbeatMs != nil }
        /// Told by the bridge alone: nothing of it is kept in the app.
        var isTheBridges: Bool { EventsWire.bridgeEvents.contains(name) }
        /// Where the client asked it to start.
        var asked: String? { Self.text(Self.params(request)["cursor"]) }

        static func params(_ request: JSONRPCRequest) -> [String: JSONValue] {
            request.params.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: $0) } ?? [:]
        }

        static func text(_ value: JSONValue?) -> String? {
            if case .string(let text)? = value { return text }
            return nil
        }
    }

    private(set) var held: [JSONRPCID: Held] = [:]
    /// Names the bridge's own positions and events, never one of the app's.
    let launch = "bridge-" + String(format: "%08x", UInt32.random(in: .min ... .max))
    private var count: UInt64 = 0
    /// This return's `verbinal.back`, told to each stream of it as the app confirms the stream again.
    private var back: [String: JSONValue]?
    private let heartbeats: ClosedRange<Int>
    private let heartbeat: Int

    init(heartbeats: ClosedRange<Int>, heartbeat: Int) {
        self.heartbeats = heartbeats
        self.heartbeat = heartbeat
    }

    /// The streams that beat while the app is away, and how often.
    var beating: [(id: JSONRPCID, every: Int)] {
        held.compactMap { id, stream in stream.ended ? nil : stream.heartbeatMs.map { (id: id, every: $0) } }
    }

    /// A stream the client asked for, passed on to the app.
    mutating func relayed(_ request: JSONRPCRequest) {
        held[request.id] = Held(request: request, name: Held.text(Held.params(request)["name"]) ?? "")
    }

    /// Why the bridge refuses a stream asked for, itself: an id is one stream's while it is open.
    func refusal(_ request: JSONRPCRequest) -> Data? {
        guard held[request.id] != nil else { return nil }
        return Self.encode(.failure(id: request.id, error: JSONRPCErrorPayload(
            code: JSONRPCErrorCode.invalidRequest, message: "A stream with this id is open: each request needs an id of its own.")))
    }

    /// A stream asked for while the app is away: the bridge confirms it, and asks the app for it when it is
    /// back. One that cannot be a stream is refused, as the app would refuse it.
    mutating func openedWhileAway(_ request: JSONRPCRequest) -> Data {
        held[request.id] = Held(request: request, name: "")
        return confirm(request.id)
    }

    /// The bridge confirms stream `id` itself: the client gets its `active`, or its refusal.
    private mutating func confirm(_ id: JSONRPCID) -> Data {
        guard let stream = held[id] else { return Data() }
        if let declared = MCPProtocol.declaredVersion(in: stream.request.params), !MCPProtocol.supported.contains(declared) {
            held[id] = nil
            return Self.encode(MCPProtocol.unsupported(id: id, requested: declared))
        }
        switch EventsWire.Subscription.parse(stream.request.params) {
        case .failure(let refusal):
            held[id] = nil
            return Self.encode(.failure(id: id, error: JSONRPCErrorPayload(code: JSONRPCErrorCode.invalidParams,
                                                                            message: refusal.words)))
        case .success(let subscription):
            let granted = min(max(subscription.heartbeatMs ?? heartbeat, heartbeats.lowerBound), heartbeats.upperBound)
            let cursor = subscription.cursor ?? position()
            held[id] = Held(request: stream.request, name: subscription.name, told: cursor, heartbeatMs: granted)
            return EventsWire.active(id, cursor: cursor, truncated: false, heartbeatMs: granted)
        }
    }

    /// What the app sent, when it is a held stream's: what the client gets instead (mostly the same frame),
    /// or nil when it is no stream's.
    mutating func fromApp(_ object: [String: Any], _ frame: Data) -> [Data]? {
        guard let method = object["method"] as? String else { return answered(object, frame) }
        let params = object["params"] as? [String: Any]
        guard let id = JSONRPCID(jsonObject: (params?["_meta"] as? [String: Any])?[ListSubscriptions.idKey]) else { return nil }
        // A stream's notice once it is no longer held, cancelled as it was sent: the client hears nothing more.
        guard var stream = held[id] else { return EventsWire.notices.contains(method) ? [] : nil }
        defer { held[id] = stream }
        let cursor = params?["cursor"] as? String
        if let cursor { stream.fromApp = cursor }
        switch method {
        case EventsWire.active:
            let resumed = stream.resuming
            // A stream the bridge confirmed from now starts at the app's now: what came before is not
            // replayed, and some of it may have been what it asks for.
            let fromNow = !stream.servedByApp && stream.asked == nil
            stream.servedByApp = true
            stream.resuming = false
            stream.heartbeatMs = params?["heartbeatMs"] as? Int ?? stream.heartbeatMs ?? heartbeat
            stream.told = cursor ?? stream.told
            guard resumed else { return [frame] }
            let truncated = !stream.isTheBridges && (params?["truncated"] as? Bool == true || fromNow)
            var frames = [EventsWire.active(id, cursor: stream.told ?? position(), truncated: truncated,
                                            heartbeatMs: stream.heartbeatMs ?? heartbeat)]
            if stream.name == EventsWire.backEvent, let back {
                frames.append(EventsWire.event(id, back, cursor: stream.told ?? position()))
            }
            return frames
        case EventsWire.event, EventsWire.heartbeat:
            stream.told = cursor ?? stream.told
            return [frame]
        case EventsWire.terminated:
            stream.ended = true
            return [frame]
        default:
            return [frame]
        }
    }

    /// The answer to a held stream: its last frame. A stream the app refuses when asked again has had its
    /// `active`: it ends as streams end, told why.
    private mutating func answered(_ object: [String: Any], _ frame: Data) -> [Data]? {
        guard let id = JSONRPCID(jsonObject: object["id"]), let stream = held.removeValue(forKey: id) else { return nil }
        guard let error = object["error"] as? [String: Any], stream.confirmed, !stream.ended else { return [frame] }
        let code = error["code"] as? Int ?? EventsWire.Code.forbidden
        let message = error["message"] as? String ?? "Verbinal refused this stream when it was back."
        return [EventsWire.terminated(id, reason: message, code: code), EventsWire.complete(id)]
    }

    /// The bridge lost the app: each stream is kept. One the app had not confirmed yet the bridge confirms;
    /// one that had ended is answered here, its answer lost with the app; the streams of `verbinal.closed`
    /// are told it.
    mutating func appClosed() -> [Data] {
        let closed = occurrence(EventsWire.closedEvent)
        var frames: [Data] = []
        for id in Array(held.keys) {
            guard let stream = held[id] else { continue }
            if stream.ended {
                held[id] = nil
                frames.append(EventsWire.complete(id))
                continue
            }
            if !stream.confirmed {
                frames.append(confirm(id))
                guard held[id] != nil else { continue }
            }
            if held[id]?.name == EventsWire.closedEvent {
                frames.append(EventsWire.event(id, closed, cursor: held[id]?.told ?? position()))
            }
        }
        return frames
    }

    /// The app is back: each stream asked of it again, from the last cursor it told, or as the client asked
    /// when it never served it.
    mutating func resubscriptions() -> [Data] {
        back = occurrence(EventsWire.backEvent)
        var requests: [Data] = []
        for id in Array(held.keys) {
            guard var stream = held[id], !stream.ended else { continue }
            var params = Held.params(stream.request)
            params["cursor"] = stream.fromApp.map(JSONValue.string) ?? params["cursor"] ?? .null
            let request = JSONRPCRequest(id: id, method: EventsWire.stream,
                                         params: try? JSONEncoder().encode(JSONValue.object(params)))
            if let bytes = try? JSONEncoder().encode(request) {
                stream.resuming = true
                held[id] = stream
                requests.append(bytes)
            }
        }
        return requests
    }

    /// A heartbeat for stream `id` while the app is away, at the cursor the client was told last.
    func heartbeat(_ id: JSONRPCID) -> Data? {
        guard let stream = held[id], stream.confirmed, !stream.ended else { return nil }
        return EventsWire.heartbeat(id, cursor: stream.told ?? position())
    }

    /// The client cancelled `id`: when it was a held stream, nothing more is sent for it.
    mutating func cancel(_ id: JSONRPCID) {
        held[id] = nil
    }

    /// Every stream ends, saying `reason`: the relay is stopping. None is held after.
    mutating func endAll(because reason: String) -> [Data] {
        defer { held.removeAll() }
        return held.flatMap { id, stream -> [Data] in
            if stream.ended { return [EventsWire.complete(id)] }
            guard stream.confirmed else {
                return [Self.encode(.failure(id: id, error: JSONRPCErrorPayload(
                    code: JSONRPCErrorCode.serviceUnavailable, message: reason)))]
            }
            return [EventsWire.terminated(id, reason: reason), EventsWire.complete(id)]
        }
    }

    // MARK: - The bridge's own

    /// The bridge's position now: a cursor of no launch of the app's.
    private func position() -> String { "\(launch).\(count)" }

    /// One of the bridge's events, as a stream tells it.
    private mutating func occurrence(_ name: String) -> [String: JSONValue] {
        count += 1
        return ["eventId": .string(position()), "name": .string(name),
                "timestamp": .string(Date().formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))),
                "data": .object([:])]
    }

    private static func encode(_ response: JSONRPCResponse) -> Data {
        (try? JSONEncoder().encode(response)) ?? Data()
    }
}

/// The bridge's own heartbeats, one timer a stream, while the app is away (plan 96 tier 3).
final class StreamBeats: @unchecked Sendable {
    private let lock = NSLock()
    private var timers: [JSONRPCID: Task<Void, Never>] = [:]

    /// Calls `beat` every `milliseconds` for stream `id`, until it is stopped or `beat` answers false.
    func start(_ id: JSONRPCID, every milliseconds: Int, _ beat: @escaping @Sendable () async -> Bool) {
        let timer = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(milliseconds))
                guard !Task.isCancelled, await beat() else { return }
            }
        }
        lock.withLock { timers.updateValue(timer, forKey: id) }?.cancel()
    }

    /// Stops stream `id`'s beat, if it has one.
    func stop(_ id: JSONRPCID) {
        lock.withLock { timers.removeValue(forKey: id) }?.cancel()
    }

    deinit { stopAll() }

    func stopAll() {
        let all = lock.withLock {
            defer { timers.removeAll() }
            return Array(timers.values)
        }
        for timer in all { timer.cancel() }
    }
}
