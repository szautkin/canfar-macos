// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os

/// The tool list Verbinal last gave an assistant, kept next to the socket
/// sidecar so the bridge can list the same tools while the app is closed.
public struct ToolManifestCache: Sendable {
    public static let fileName = "mcp-tools.json"

    private let locate: @Sendable () -> URL?

    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "ToolManifestCache")

    /// A cache at a known file (tests), or nowhere when `url` is nil. The
    /// events go in a second file beside it, `<name>-events.json`.
    public init(url: URL?) {
        locate = { url }
    }

    /// Beside the sidecar the app writes (the App Group container). Resolved
    /// on first use, not here: looking the container up can stall, and the
    /// bridge must answer the handshake first.
    public static func standard() -> ToolManifestCache {
        // Looked up once it is found: each look asks the system for the
        // container and makes the folder.
        let found = OSAllocatedUnfairLock<URL?>(initialState: nil)
        return ToolManifestCache(locate: {
            found.withLock { url in
                if url == nil {
                    do {
                        url = try SocketSidecar.appWriteDirectory().appendingPathComponent(fileName)
                    } catch {
                        logger.error("no folder for the tool list: \(error.localizedDescription, privacy: .public)")
                    }
                }
                return url
            }
        })
    }

    private init(locate: @escaping @Sendable () -> URL?) {
        self.locate = locate
    }

    public func load() -> [ToolDefinitionWire] {
        read(ListToolsResult.self, at: locate())?.tools ?? []
    }

    public func save(_ tools: [ToolDefinitionWire]) {
        write(ListToolsResult(tools: tools), at: locate())
    }

    /// The app's events, as its `events/list` gave them last (plan 96 tier 3): the bridge lists them
    /// while the app is closed, as it lists the tools.
    public func loadEvents() -> JSONValue? {
        read(JSONValue.self, at: eventsURL())
    }

    public func saveEvents(_ events: JSONValue) {
        write(events, at: eventsURL())
    }

    /// Nil when there is no file yet, and, said in the log, when it cannot be read.
    private func read<T: Decodable>(_ type: T.Type, at url: URL?) -> T? {
        guard let url else { return nil }
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            Self.logger.error("cannot read \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func write(_ value: some Encodable, at url: URL?) {
        guard let url else { return }
        do {
            let data = try JSONEncoder().encode(value)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic])
        } catch {
            Self.logger.error("cannot write \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Beside the tools: `mcp-tools-events.json`.
    private func eventsURL() -> URL? {
        locate().map { $0.deletingLastPathComponent().appendingPathComponent($0.deletingPathExtension().lastPathComponent + "-events.json") }
    }
}
