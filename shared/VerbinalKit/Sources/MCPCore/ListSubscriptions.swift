// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (EventsOracleTests, ListSubscriptionsTests): read docs/oracles.md before changing it.

import CryptoKit
import Foundation

/// MCP 2026-07-28's `subscriptions/listen`, for the one kind Verbinal sends on it: its tool list
/// changed (plan 96 tier 0). One place for the bridge an assistant launches, which holds its client's
/// subscriptions across Verbinal's restarts, and the app, for a client that connects to it directly.
///
/// A subscription opens at its confirmation, `notifications/subscriptions/acknowledged`, which names
/// what Verbinal agreed to: the tool list, when asked, and nothing else. Every notice after it carries
/// its id; nothing follows its end (E1). It is told each change of the list, and only those (E2).
public struct ListSubscriptions: Sendable {
    public static let method = "subscriptions/listen"
    public static let acknowledged = "notifications/subscriptions/acknowledged"
    public static let toolsChanged = "notifications/tools/list_changed"
    public static let cancelled = "notifications/cancelled"
    /// Where every message of a subscription names it.
    public static let idKey = "io.modelcontextprotocol/subscriptionId"
    /// Verbinal's own key on the notice the app sends its relay: the list's fingerprint, so the relay
    /// knows which list its client was told of.
    public static let fingerprintKey = "com.codebg.verbinal/tools"

    /// Open subscriptions, as they opened: each one's id, and whether it asked for the tool list.
    private var open: [(id: JSONRPCID, tools: Bool)] = []

    public init() {}

    public var isEmpty: Bool { open.isEmpty }

    // MARK: - Opening and ending

    /// Whether a `subscriptions/listen` asks for the tool list's changes.
    public static func asksForTools(_ params: Data?) -> Bool {
        guard let params, let object = (try? JSONSerialization.jsonObject(with: params)) as? [String: Any] else { return false }
        return (object["notifications"] as? [String: Any])?["toolsListChanged"] as? Bool == true
    }

    /// The confirmation of subscription `id`: send it, then `open` it, so nothing for it comes first.
    public static func acknowledgment(_ id: JSONRPCID, tools: Bool) -> Data {
        let agreed: [String: JSONValue] = tools ? ["toolsListChanged": .bool(true)] : [:]
        return frame(acknowledged, params: ["_meta": .object([idKey: id.jsonValue]), "notifications": .object(agreed)])
    }

    /// Subscription `id` is open, once its confirmation is sent.
    public mutating func open(_ id: JSONRPCID, tools: Bool) {
        open.removeAll { $0.id == id }
        open.append((id, tools))
    }

    /// The client cancelled `id`. True when it was one of these: nothing more is sent for it.
    @discardableResult
    public mutating func cancel(_ id: JSONRPCID) -> Bool {
        guard open.contains(where: { $0.id == id }) else { return false }
        open.removeAll { $0.id == id }
        return true
    }

    /// The request a `notifications/cancelled` cancels.
    public static func cancelledRequest(_ params: Data?) -> JSONRPCID? {
        guard let params else { return nil }
        return cancelledRequest(in: try? JSONSerialization.jsonObject(with: params))
    }

    /// The request a `notifications/cancelled` cancels, from its parsed `params`.
    public static func cancelledRequest(in params: Any?) -> JSONRPCID? {
        JSONRPCID(jsonObject: (params as? [String: Any])?["requestId"])
    }

    /// The server ends every subscription (the person closed the connection): the answer to each
    /// `subscriptions/listen`, its end. None is open after.
    public mutating func closeAll() -> [Data] {
        defer { open.removeAll() }
        return open.map { EventsWire.complete($0.id) }
    }

    // MARK: - The tool list changed

    /// The notices one change of the list owes: one to each subscription that asked for it.
    public func toolsChangedNotices() -> [Data] {
        open.filter(\.tools).map { subscription in
            Self.frame(Self.toolsChanged, params: ["_meta": .object([Self.idKey: subscription.id.jsonValue])])
        }
    }

    /// The older handshake's notice, which names no subscription; from the app to its relay, with the
    /// list's fingerprint.
    public static func plainToolsChanged(fingerprint: String? = nil) -> Data {
        guard let fingerprint else { return frame(toolsChanged) }
        return frame(toolsChanged, params: ["_meta": .object([fingerprintKey: .string(fingerprint)])])
    }

    /// The fingerprint the app put on its notice; nil on any other frame.
    public static func fingerprint(in frame: [String: Any]?) -> String? {
        guard frame?["method"] as? String == toolsChanged else { return nil }
        return ((frame?["params"] as? [String: Any])?["_meta"] as? [String: Any])?[fingerprintKey] as? String
    }

    // MARK: - Frames

    private static func frame(_ method: String, params: [String: JSONValue]? = nil) -> Data {
        var object: [String: JSONValue] = ["jsonrpc": .string("2.0"), "method": .string(method)]
        object["params"] = params.map(JSONValue.object)
        return JSONValue.object(object).frameBytes
    }
}

/// What tells two tool lists apart (plan 96 tier 0): the same for the same tools, in the same order,
/// whichever way their JSON came — the app's encoder, or the bridge's reading of a reply re-written
/// for a client on 2026-07-28, where `1.0` may arrive as `1`.
public enum ToolsFingerprint {
    public static func of(_ tools: [ToolDefinitionWire]) -> String {
        var hasher = SHA256()
        for tool in tools {
            let text = canonical(.string(tool.name)) + "\u{1F}" + canonical(.string(tool.description)) + "\u{1F}"
                + canonical(tool.inputSchema) + "\u{1E}"
            hasher.update(data: Data(text.utf8))
        }
        return hasher.finalize().hexString
    }

    /// One text for one value: keys in order, a whole number written the same as an integer or not, a
    /// text by its length.
    static func canonical(_ value: JSONValue) -> String {
        switch value {
        case .null: return "null"
        case .bool(let flag): return flag ? "true" : "false"
        case .int(let number): return String(number)
        case .double(let number):
            if let whole = Int64(exactly: number) { return String(whole) }
            return String(number)
        case .string(let text):
            return "s\(text.utf8.count):" + text
        case .array(let items): return "[" + items.map(canonical).joined(separator: ",") + "]"
        case .object(let fields):
            return "{" + fields.sorted { $0.key < $1.key }.map { canonical(.string($0.key)) + ":" + canonical($0.value) }
                .joined(separator: ",") + "}"
        }
    }
}
