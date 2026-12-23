// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import os
import XCTest
@testable import VerbinalKit

/// A client at one end of an in-memory connection to a bridge that serves the other.
/// Nothing is waited for past `eventually`'s bound, and `close` ends the serving and the reading.
final class MCPTestClient: Sendable {
    static var modernMeta: [String: Any] {
        ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
         "io.modelcontextprotocol/clientInfo": ["name": "future-client", "version": "9.0"],
         "io.modelcontextprotocol/clientCapabilities": [String: Any]()]
    }

    let bridge: MCPBridgeService
    private let client: InMemoryTransport
    private let server: InMemoryTransport
    private let serving: Task<Void, Never>
    private let reading: Task<Void, Never>
    private let frames: OSAllocatedUnfairLock<[Data]>

    init(_ bridge: MCPBridgeService) {
        let (client, server) = InMemoryTransport.pair()
        let frames = OSAllocatedUnfairLock(initialState: [Data]())
        self.bridge = bridge
        (self.client, self.server, self.frames) = (client, server, frames)
        serving = Task { await bridge.serve(on: server) }
        reading = Task {
            do {
                for try await frame in client.incoming { frames.withLock { $0.append(frame) } }
            } catch {
                XCTFail("the connection broke: \(error)")
            }
        }
    }

    /// Hangs up, and waits for the bridge to be done.
    func close() async {
        await client.close()
        await server.close()
        await serving.value
        await reading.value
    }

    func send(_ frame: Data) async throws {
        try await client.send(frame)
    }

    func send(_ id: Any?, _ method: String, _ params: [String: Any] = [:]) async throws {
        var envelope: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        if let id { envelope["id"] = id }
        try await send(try JSONSerialization.data(withJSONObject: envelope))
    }

    /// The next frame from the bridge, which must be a JSON object.
    func next(file: StaticString = #filePath, line: UInt = #line) async throws -> [String: Any] {
        try await eventually("a frame from the bridge", file: file, line: line) { frames.withLock { !$0.isEmpty } }
        let frame = frames.withLock { $0.removeFirst() }
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: frame) as? [String: Any],
                             String(decoding: frame, as: UTF8.self), file: file, line: line)
    }

    /// The `initialize` handshake, its answer taken.
    func initialize(_ version: String = "2025-06-18") async throws {
        try await send(0, "initialize", ["protocolVersion": version, "capabilities": [String: Any]()])
        _ = try await next()
    }

    /// A `tools/call` without arguments, and its result.
    func call(_ id: Int, _ tool: String) async throws -> [String: Any] {
        try await send(id, "tools/call", ["name": tool, "arguments": [String: Any]()])
        let reply = try await next()
        return try XCTUnwrap(reply["result"] as? [String: Any], "\(reply)")
    }
}
