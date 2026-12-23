// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (EventsOracleTests, ListSubscriptionsTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore
import os

/// One connection's tool list as its assistant knows it (plan 96 tier 0), and the telling of its
/// changes (E2): to a relay that holds its client's subscriptions, with the list's fingerprint; to the
/// subscriptions a client opened at the app; to a client on the older handshake, plainly; to anyone
/// else, nothing. The list's computations run one after another, each reading what the one before
/// it left, so a slow one never overwrites a newer one.
actor ToolListNotices {
    private let compute: @Sendable () async -> [ToolDefinitionWire]
    private let logger = Logger(subsystem: "com.codebg.Verbinal.agent", category: "bridge")
    private var transport: (any MCPTransport)?
    /// The client came with the older `initialize` handshake.
    private var handshake = false
    /// The relay holds its client's subscriptions.
    private var relayListens = false
    /// Subscriptions of a client that connects without such a relay.
    private var listeners = ListSubscriptions()
    /// The fingerprint of the last list the client got or was told of; nil before it had one.
    private var known: String?
    private var work: Task<Void, Never>?
    /// How many looks have been asked for and put in line: a test waits for the second.
    private(set) var looksAsked = 0
    /// The connection is over: nothing more is computed or sent.
    private var closed = false

    init(compute: @escaping @Sendable () async -> [ToolDefinitionWire]) {
        self.compute = compute
    }

    func serve(_ transport: any MCPTransport) {
        self.transport = transport
    }

    func olderHandshake() {
        handshake = true
    }

    /// A relay's introduction: whether it holds its client's subscriptions, and the list its client
    /// had before, against the app's now — another is a change.
    func introduced(seen: String?, relayListens: Bool) async {
        self.relayListens = relayListens
        await inOrder { await self.compare(against: seen, fromLast: false) }
    }

    /// Something the list is made from changed: whether the list did.
    func mayHaveChanged() async {
        looksAsked += 1
        await inOrder { await self.compare(against: nil, fromLast: true) }
    }

    /// The list the client gets now; the client knows it after.
    func list() async -> [ToolDefinitionWire] {
        await inOrder {
            let tools = await self.compute()
            await self.know(tools)
            return tools
        }
    }

    /// A `subscriptions/listen`: confirmed, then open — nothing for it comes before its
    /// confirmation. In order with the comparing and the ending, so neither falls between.
    func listen(_ request: JSONRPCRequest) async {
        await inOrder { await self.confirm(request) }
    }

    private func confirm(_ request: JSONRPCRequest) async {
        guard !closed else { return }
        let tools = ListSubscriptions.asksForTools(request.params)
        do {
            try await transport?.send(ListSubscriptions.acknowledgment(request.id, tools: tools))
        } catch {
            // Unconfirmed is not open.
            logger.notice("a subscription's confirmation was not sent: \(errorWords(error), privacy: .public)")
            return
        }
        listeners.open(request.id, tools: tools)
    }

    /// The client cancelled `id`: true when it was one of the subscriptions.
    func cancel(_ id: JSONRPCID) -> Bool {
        listeners.cancel(id)
    }

    /// Ends every subscription, each with its answer: the person is closing the connection.
    func end() async {
        await inOrder { await self.sendEnds() }
    }

    private func sendEnds() async {
        for frame in listeners.closeAll() { try? await transport?.send(frame) }
    }

    /// The transport is gone: lets go of it and of every subscription.
    func close() {
        closed = true
        transport = nil
        listeners = ListSubscriptions()
    }

    // MARK: - Comparing

    /// The list now, against `seen` — or, `fromLast`, against the last one the client got or was told
    /// of. Nothing to compare against is no change.
    private func compare(against seen: String?, fromLast: Bool) async {
        guard !closed else { return }
        let current = ToolsFingerprint.of(await compute())
        let before = fromLast ? known : seen
        known = current
        guard let before, before != current else { return }
        logger.info("the tool list changed")
        let notices: [Data]
        if relayListens {
            notices = [ListSubscriptions.plainToolsChanged(fingerprint: current)]
        } else if handshake, listeners.isEmpty {
            notices = [ListSubscriptions.plainToolsChanged()]
        } else {
            notices = listeners.toolsChangedNotices()
        }
        for notice in notices { try? await transport?.send(notice) }
    }

    private func know(_ tools: [ToolDefinitionWire]) {
        known = ToolsFingerprint.of(tools)
    }

    private func inOrder<T: Sendable>(_ next: @escaping @Sendable () async -> T) async -> T {
        let previous = work
        let task = Task { () -> T in
            await previous?.value
            return await next()
        }
        work = Task { _ = await task.value }
        return await task.value
    }
}
