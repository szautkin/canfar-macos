// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// MCP transport over standard input / standard output, ndjson framing.
///
/// Used by the `canfar-mcp` helper executable when spawned as a subprocess
/// by an MCP client (Claude Desktop, etc.).
///
/// **Read path:** direct `Darwin.read` on a thread of its own.
/// We do **not** use `FileHandle.readabilityHandler` / `availableData`
/// because, against a parent-inherited pipe (what Claude Desktop hands us
/// as stdin), those don't reliably wake up on data arrival — short
/// messages like MCP `initialize` are buffered until the client times out
/// and closes stdin (the verbinal-thought project caught this as a
/// 60-second stall in real usage). Calling `read(2)` directly has the
/// kernel wake us as soon as bytes arrive.
///
/// **Write path:** a serial queue, so concurrent senders never interleave
/// bytes within a frame. Closes are idempotent. See `DescriptorLink`.
///
/// **EOF handling:** stream finishes cleanly on `read` returning 0
/// (writer end of the pipe closed) — that's the conventional "client
/// disconnected" signal. After that all `send` calls throw `.closed`.
public final class StdioTransport: MCPTransport, Sendable {
    private let link: DescriptorLink

    public var incoming: AsyncThrowingStream<Data, Error> { link.incoming }

    /// Create a stdio transport. Defaults to the process's stdin/stdout;
    /// inject other handles for unit tests.
    public init(
        stdin: FileHandle = .standardInput,
        stdout: FileHandle = .standardOutput
    ) {
        link = DescriptorLink(reading: stdin, writing: stdout, mode: .ndjson)
        // Fails only on a closed link, and this one is new.
        try? link.startReading()
    }

    deinit { link.close() }

    public func send(_ payload: Data) async throws {
        try await link.send(payload)
    }

    public func close() async {
        link.close()
    }
}
