// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (EventsWireOracleTests): read docs/oracles.md before changing it.

import Foundation

/// The MCP Events extension on the wire (`io.modelcontextprotocol/events`, SEP-3415; plan 96 tier 2):
/// its methods, its notices and their frames, its errors, and what a poll or a stream asks for. One
/// place for the app, which serves the events, and the bridge an assistant launches, which carries
/// them.
///
/// Every notice of a stream names it, by its request's id, in `_meta` (E1).
public enum EventsWire {
    public static let extensionID = "io.modelcontextprotocol/events"
    public static let list = "events/list"
    public static let poll = "events/poll"
    public static let stream = "events/stream"
    public static let active = "notifications/events/active"
    public static let event = "notifications/events/event"
    public static let heartbeat = "notifications/events/heartbeat"
    public static let terminated = "notifications/events/terminated"
    /// How Verbinal delivers every event (D2): a local app has no address for a webhook.
    public static let delivery = ["push", "poll"]
    /// A stream's notices: the bridge drops one for a stream it no longer holds (plan 96 tier 3).
    public static let notices: Set<String> = [active, event, heartbeat, terminated]
    /// What the bridge alone tells (plan 96 tier 3): it lost Verbinal, and Verbinal is back. Pushed on a
    /// stream, kept nowhere: Verbinal cannot tell that it has quit.
    public static let closedEvent = "verbinal.closed"
    public static let backEvent = "verbinal.back"
    public static let bridgeEvents: Set<String> = [closedEvent, backEvent]
    /// The heartbeats a stream may ask for, in milliseconds, and the one it gets unasked.
    public static let heartbeats = 5_000...120_000
    public static let defaultHeartbeat = 30_000

    /// The extension's errors besides JSON-RPC's invalid params (SEP-3415's numbers, provisional).
    public enum Code {
        public static let notFound = -32023
        public static let forbidden = -32024
    }

    /// What a poll or a stream asks for.
    public struct Subscription: Sendable, Equatable {
        public let name: String
        public let arguments: [String: JSONValue]
        /// Where to start; nil: from now.
        public let cursor: String?
        /// No event older than this many seconds is replayed; nil: any kept.
        public let maxAge: TimeInterval?
        public let maxEvents: Int?
        /// The heartbeat the client suggests, in milliseconds.
        public let heartbeatMs: Int?

        /// The request's params, or what is wrong with them.
        public static func parse(_ params: Data?) -> Result<Subscription, Refusal> {
            guard let params, let object = try? JSONDecoder().decode([String: JSONValue].self, from: params) else {
                return .failure(Refusal("The params are an object, with the event's name."))
            }
            guard case .string(let name)? = object["name"], !name.isEmpty else {
                return .failure(Refusal("name is the event's name, as events/list gives it."))
            }
            var arguments: [String: JSONValue] = [:]
            switch object["arguments"] {
            case nil, .null?: break
            case .object(let given)?: arguments = given
            default: return .failure(Refusal("arguments is an object, as the event's inputSchema says."))
            }
            var cursor: String?
            switch object["cursor"] {
            case nil, .null?: break
            case .string(let given)?: cursor = given
            default: return .failure(Refusal("cursor is the text an earlier answer gave, or null for now."))
            }
            guard let maxAge = whole(object["maxAgeMs"], atLeast: 0) else {
                return .failure(Refusal("maxAgeMs is a whole number of milliseconds, 0 or more."))
            }
            guard let maxEvents = whole(object["maxEvents"], atLeast: 1) else {
                return .failure(Refusal("maxEvents is a whole number, 1 or more."))
            }
            guard let heartbeat = whole(object["heartbeatMs"], atLeast: 1) else {
                return .failure(Refusal("heartbeatMs is a whole number of milliseconds, 1 or more."))
            }
            return .success(Subscription(name: name, arguments: arguments, cursor: cursor,
                                         maxAge: maxAge.map { TimeInterval($0) / 1000 },
                                         maxEvents: maxEvents, heartbeatMs: heartbeat))
        }

        /// A whole number of at least `least`: `.some(nil)` when absent, nil when not one. A whole number
        /// is read as `.int` however it is written (`15000.0`, `2e1`); a fraction never is.
        private static func whole(_ value: JSONValue?, atLeast least: Int) -> Int?? {
            switch value {
            case nil, .null?: return .some(nil)
            case .int(let number)? where number >= least: return .some(number)
            default: return nil
            }
        }
    }

    /// Why a poll or a stream is refused, in words.
    public struct Refusal: Error, Sendable, Equatable {
        public let words: String
        public init(_ words: String) { self.words = words }
    }

    // MARK: - A stream's frames

    /// The stream is open, or reopened past a gap (`truncated`): where it reads from, and the heartbeat.
    public static func active(_ id: JSONRPCID, cursor: String, truncated: Bool, heartbeatMs: Int) -> Data {
        notice(active, id, ["cursor": .string(cursor), "truncated": .bool(truncated), "heartbeatMs": .int(heartbeatMs)])
    }

    /// An event of the stream, `occurrence` as the extension has it, with the cursor after it.
    public static func event(_ id: JSONRPCID, _ occurrence: [String: JSONValue], cursor: String) -> Data {
        notice(event, id, occurrence.merging(["cursor": .string(cursor)]) { $1 })
    }

    /// Nothing happened that the stream asks for: where it has looked up to.
    public static func heartbeat(_ id: JSONRPCID, cursor: String) -> Data {
        notice(heartbeat, id, ["cursor": .string(cursor)])
    }

    /// The stream ends: who may listen changed, or, asked again when Verbinal was back, it was refused.
    /// `reason` says why, in the app's words.
    public static func terminated(_ id: JSONRPCID, reason: String, code: Int = Code.forbidden) -> Data {
        notice(terminated, id, ["error": .object([
            "code": .int(code), "message": .string(code == Code.forbidden ? "Forbidden" : reason),
            "data": .object(["reason": .string(reason)])])])
    }

    /// The stream's answer, its last frame.
    public static func complete(_ id: JSONRPCID) -> Data {
        frame(["jsonrpc": .string("2.0"), "id": value(id),
               "result": .object(["resultType": .string("complete"),
                                  "_meta": .object([ListSubscriptions.idKey: value(id)])])])
    }

    private static func notice(_ method: String, _ id: JSONRPCID, _ params: [String: JSONValue]) -> Data {
        frame(["jsonrpc": .string("2.0"), "method": .string(method),
               "params": .object(params.merging(["_meta": .object([ListSubscriptions.idKey: value(id)])]) { $1 })])
    }

    private static func value(_ id: JSONRPCID) -> JSONValue {
        switch id {
        case .int(let number): return .int(number)
        case .string(let text): return .string(text)
        case .null: return .null
        }
    }

    private static func frame(_ object: [String: JSONValue]) -> Data {
        (try? JSONEncoder().encode(JSONValue.object(object))) ?? Data()
    }
}
