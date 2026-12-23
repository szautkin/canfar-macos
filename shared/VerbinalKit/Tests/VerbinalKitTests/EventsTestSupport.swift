// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import XCTest
@testable import VerbinalKit

// What the worlds of the Events tests share: the client's inbox, the bridge's way to a world, and a slow tool.

/// Everything a client received, in order. A frame that is no JSON object, or a link that broke, is kept and
/// thrown, never passed over.
final class TestInbox: @unchecked Sendable {
    enum Failure: Error { case noAnswer, broken(String) }

    private let lock = NSLock()
    private var frames: [[String: Any]] = []
    private var failure: String?
    private var reader: Task<Void, Never>?
    private static let barrierKey = "test-barrier"

    init(_ transport: InMemoryTransport) {
        reader = Task {
            do {
                for try await frame in transport.incoming {
                    if let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any] {
                        self.lock.withLock { self.frames.append(object) }
                    } else {
                        self.fail("a frame that is no JSON object: \(String(decoding: frame, as: UTF8.self))")
                    }
                }
            } catch {
                self.fail("the link broke: \(error)")
            }
        }
    }

    private func fail(_ why: String) { lock.withLock { failure = failure ?? why } }

    func requireSound() throws {
        if let failure = lock.withLock({ failure }) { throw Failure.broken(failure) }
    }

    /// Waits up to 5 s for an answer that matches; it stays in the inbox, in its place.
    func take(_ matches: @escaping ([String: Any]) -> Bool) async throws -> [String: Any] {
        for _ in 0..<1000 {
            try requireSound()
            if let hit = lock.withLock({ frames.first(where: matches) }) { return hit }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw Failure.noAnswer
    }

    /// Waits until everything already sent from `sender`, the other end of the link, has arrived: a frame
    /// sent after it, taken out again.
    func barrier(from sender: InMemoryTransport) async throws {
        try await sender.send(try JSONSerialization.data(withJSONObject: [Self.barrierKey: true]))
        _ = try await take { $0[Self.barrierKey] != nil }
        lock.withLock { frames.removeAll { $0[Self.barrierKey] != nil } }
    }

    func peek() -> [[String: Any]] { lock.withLock { frames } }

    /// Everything that arrived since the last drain.
    func drain() -> [[String: Any]] {
        lock.withLock {
            defer { frames.removeAll() }
            return frames
        }
    }

    /// Ends the reading, and waits for it.
    func stop() async {
        reader?.cancel()
        await reader?.value
    }
}

/// A world a bridge reaches Verbinal through.
protocol BridgedWorld: AnyObject {
    func connect() -> (any MCPTransport)?
}

/// The bridge's way to the world, made before the world it reaches.
final class RelayConnector<World: BridgedWorld>: @unchecked Sendable {
    weak var world: World?
    func connect() -> (any MCPTransport)? { world?.connect() }
}

/// Waits until cancelled, saying that it started, and that it was cancelled.
struct SlowTool: AITool {
    static let verbClass: VerbClass = .read
    static let agentSafe = true
    var started: Locked<Bool>?
    var cancelled: Locked<Bool>?
    let definition = AIToolDefinition.withStaticSchema(
        name: "slow", description: "Waits.", schema: #"{"type":"object","properties":{}}"#)
    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        started?.value = true
        do { try await Task.sleep(for: .seconds(30)) } catch { cancelled?.value = true }
        return .data(Data("{}".utf8))
    }
}

/// The `_meta` of a request from a client on 2026-07-28.
func modernMeta(client: String, capabilities: [String: Any]? = nil) -> [String: Any] {
    var meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                               "io.modelcontextprotocol/clientInfo": ["name": client, "version": "1"]]
    if let capabilities { meta["io.modelcontextprotocol/clientCapabilities"] = capabilities }
    return meta
}

/// A client's capability of the Events extension.
let eventsCapability: [String: Any] = ["extensions": [EventsWire.extensionID: [String: Any]()]]
