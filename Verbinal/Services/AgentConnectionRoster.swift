// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// The agent connections the server serves now, each with its bridge once
/// it has one: kept so a shutdown closes them promptly, and the person can
/// close one by its session (plan 52 C2).
@MainActor
final class AgentConnectionRoster {
    private var connections: [UUID: (transport: SocketTransport, bridge: MCPBridgeService?)] = [:]
    /// What the tool list is made from, watched (plan 96 tier 0).
    private var toolsWatch: ToolInputsWatch?

    /// A connection accepted; its token, until it ends.
    func add(_ transport: SocketTransport) -> UUID {
        let token = UUID()
        connections[token] = (transport, nil)
        return token
    }

    /// The bridge serving the connection of `token`.
    func attach(_ bridge: MCPBridgeService, to token: UUID) {
        connections[token]?.bridge = bridge
    }

    func remove(_ token: UUID) {
        connections[token] = nil
    }

    /// Closes the connection serving `session`, its relay told why.
    func close(serving session: UUID, telling reason: String) async {
        var serving: [(token: UUID, transport: SocketTransport, bridge: MCPBridgeService?)] = []
        for (token, connection) in connections {
            if let bridge = connection.bridge, await bridge.session == session {
                serving.append((token, connection.transport, connection.bridge))
            }
        }
        // Off the roster before closing, so that none is closed or told twice.
        let closing = serving.compactMap { connections.removeValue(forKey: $0.token) }
        await Self.close(closing, telling: reason)
    }

    /// `session` ended: the streams of events of its connections end, each
    /// saying why (plan 96 E6).
    func sessionEnded(_ session: UUID) async {
        await eachBridge { bridge in
            if await bridge.session == session { await bridge.sessionEnded() }
        }
    }

    /// The person stops stream `stream` of `session` (plan 96 D4): it ends, saying why.
    func endStream(_ stream: JSONRPCID, serving session: UUID, telling reason: String) async {
        await eachBridge { bridge in
            if await bridge.session == session { await bridge.endStream(stream, because: reason) }
        }
    }

    /// Watches what `read` reads, what the tool list is made from: when any
    /// of it changes, each connection looks whether its list did.
    func watchTools(_ read: @escaping @MainActor () -> Void) {
        toolsWatch?.stop()
        toolsWatch = ToolInputsWatch(read: read) { [weak self] in await self?.toolsMayHaveChanged() }
    }

    /// Each connection looks whether its tool list changed, and tells its
    /// assistant when it did (plan 96 tier 0).
    func toolsMayHaveChanged() async {
        await eachBridge { await $0.toolsMayHaveChanged() }
    }

    /// `body` on every bridge at once: one slow client holds up no other.
    private func eachBridge(_ body: @escaping @Sendable (MCPBridgeService) async -> Void) async {
        let bridges = connections.values.compactMap(\.bridge)
        await withTaskGroup(of: Void.self) { group in
            for bridge in bridges { group.addTask { await body(bridge) } }
        }
    }

    /// Closes every connection — each relay told why, when there is a
    /// reason; without one, relays wait for the next server.
    func closeAll(telling reason: String?) {
        let all = Array(connections.values)
        connections.removeAll()
        guard !all.isEmpty else { return }
        Task { await Self.close(all, telling: reason) }
    }

    /// With a reason, each connection's subscriptions end first, each with
    /// its answer, its streams of events saying why (plan 96 tiers 0 and 2),
    /// and its relay is told why.
    private static func close(_ closing: [(transport: SocketTransport, bridge: MCPBridgeService?)],
                              telling reason: String?) async {
        await withTaskGroup(of: Void.self) { group in
            for (transport, bridge) in closing {
                group.addTask {
                    if let reason {
                        await bridge?.endSubscriptions(because: reason)
                        try? await transport.send(AgentSession.relayClose(reason: reason))
                    }
                    await transport.close()
                }
            }
        }
    }
}
