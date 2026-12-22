// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import Foundation

/// An assistant's session with Verbinal (plan 25): what starts it, what
/// works before it, how replies name it, and the words that tell the
/// assistant — one place for the app's bridge, the relay and
/// `describe_app`.
public enum AgentSession {
    /// The tools that work before a session: starting one, and learning how.
    public static let openBeforeSession: Set<String> = ["start_session", "describe_app"]
    /// Every reply names its session in `_meta`, under Verbinal's own key.
    public static let metaKey = "com.codebg.verbinal/session"
    /// What every assistant is told first, in both MCP versions' answers,
    /// `describe_app`'s brief and AGENTS.md.
    public static let instructions = "Call `start_session` first, saying who you are and your purpose. The person approves it in Verbinal and may give you instructions for the session: follow them. Its `session` id identifies every log entry of your session; `get_session_log` reads them. Without a session, no other tool works but `describe_app`. Call it once: when Verbinal restarts, your session continues while your client keeps the same `Verbinal mcp` process; a new one starts a new session."

    // MARK: - The relay's secret (plan 34 S)

    /// The relay (`Verbinal mcp`) introduces itself to the app first on each
    /// connection, with a secret it makes once: a reconnection after
    /// Verbinal restarts continues the same session. The secret is never in
    /// a log or a reply — the session id is public, so it cannot be the key.
    public static let relayNotification = "notifications/com.codebg.verbinal/relay"

    /// A new relay's secret: 32 random bytes, base64url.
    public static func newRelaySecret() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The introduction the relay sends first on each connection: its
    /// secret, who it is (plan 52 A6), and the fingerprint of the last tool
    /// list its client got or was told of, so the app tells it when its
    /// list is another (plan 96 tier 0).
    public static func relayIntroduction(secret: String, identity: RelayIdentity? = nil, tools: String? = nil) -> Data {
        var params: [String: Any] = ["secret": secret]
        params["relay"] = identity?.jsonObject
        params["tools"] = tools
        params["subscriptions"] = true
        return notification(relayNotification, params)
    }

    /// Whether the relay holds its client's subscriptions (plan 96 tier 0):
    /// a relay older than that forwards them to the app.
    public static func relayListens(introduction params: [String: Any]?) -> Bool {
        params?["subscriptions"] as? Bool == true
    }

    /// The fingerprint of the tool list a relay's client last had; nil when
    /// it had none, or from a relay older than plan 96.
    public static func relayToolsSeen(introduction params: [String: Any]?) -> String? {
        params?["tools"] as? String
    }

    /// Who the relay of an introduction is; nil from a relay older than plan 52.
    public static func relayIdentity(introduction params: [String: Any]?) -> RelayIdentity? {
        RelayIdentity(jsonObject: params?["relay"])
    }

    // MARK: - Closing a relay (plan 52 A4)

    /// The app tells a relay to end: it answers what it holds with the
    /// reason, and exits, so its client sees its server end.
    public static let relayCloseNotification = "notifications/com.codebg.verbinal/relay/close"

    /// The close the app sends, with the words the assistant reads.
    public static func relayClose(reason: String) -> Data {
        notification(relayCloseNotification, ["reason": reason])
    }

    /// The words of a close; nil when the frame is not one.
    public static func closeReason(_ frame: [String: Any]?) -> String? {
        guard frame?["method"] as? String == relayCloseNotification else { return nil }
        return (frame?["params"] as? [String: Any])?["reason"] as? String ?? "Verbinal closed this connection."
    }

    private static func notification(_ method: String, _ params: [String: Any]) -> Data {
        let frame: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        return (try? JSONSerialization.data(withJSONObject: frame)) ?? Data()
    }

    /// What the app keeps of an introduction's secret: its SHA-256, in hex.
    /// Nil when the introduction carries no secret of the relay's shape.
    public static func relayFingerprint(introduction params: [String: Any]?) -> String? {
        guard let secret = params?["secret"] as? String, secret.count == 43,
              secret.unicodeScalars.allSatisfy({ CharacterSet.base64URL.contains($0) }) else { return nil }
        return SHA256.hash(data: Data(secret.utf8)).hexString
    }
}

private extension CharacterSet {
    static let base64URL = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
}

extension Sequence where Element == UInt8 {
    /// A digest as it is written: two hex digits a byte.
    var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
