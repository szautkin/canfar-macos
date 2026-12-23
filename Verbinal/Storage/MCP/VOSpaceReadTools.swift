// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - list_vospace_path

/// List the contents of a VOSpace path. Returns a flat array of node
/// records (file or container). Paths are slash-separated, root is "".
struct ListVOSpacePathTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        var path: String?
        var limit: Int?
    }

    struct Output: Encodable, Sendable {
        let path: String
        let nodes: [Node]
        /// The folder holds more than `limit` entries; these are the first.
        var truncated = false
        /// Said when public entries here usually hold secrets.
        var warning: String? = nil
        struct Node: Encodable, Sendable {
            let name: String
            let path: String
            let type: String              // "container" | "dataNode" | "linkNode"
            let sizeBytes: Int64?
            let contentType: String?
            let lastModifiedISO: String?
            let isPublic: Bool
            /// True when it is public and of a kind that usually holds
            /// secrets (`.token`, `.ssh`, `.netrc`, …); absent otherwise.
            var exposedSecret: Bool? = nil
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_vospace_path",
        description: "List contents of a VOSpace path relative to the user's home (empty string is the root). Absolute `/home/<user>/…` and `/arc/home/<user>/…` prefixes are stripped so they are not double-prepended. Optional `limit` (default 200, max 500); the response is always ≤ `limit` entries, and `truncated` is true when the folder holds more. `contentType` is the file's extension's type, else the server's — the rule `read_vospace_file` uses. A public entry that usually holds secrets (`.token`, `.ssh`, `.netrc`, …) has `exposedSecret: true`, and `warning` says so. Requires auth.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "path":  { "type": "string" },
            "limit": { "type": "integer", "minimum": 1, "maximum": 500 }
          },
          "additionalProperties": false
        }
        """#
    )

    let listNodes: @Sendable (_ path: String, _ limit: Int) async throws -> [VOSpaceNodeOut]

    /// The public entries that usually hold secrets, said to the agent,
    /// with what it may do; nil when there are none.
    static func warning(_ nodes: [VOSpaceNodeOut]) -> String? {
        let exposed = nodes.filter(\.exposedSecret).map(\.name)
        guard !exposed.isEmpty else { return nil }
        return "Public — anyone can read them — and of a kind that usually holds secrets: \(exposed.joined(separator: ", ")). Tell the person; set_vospace_acl with isPublic false makes one private, once they approve."
    }

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let path = args.path ?? ""
        let limit = min(args.limit ?? 200, 500)
        do {
            // One more than asked, to know whether there are more. The
            // endpoint doesn't always honour `?limit=` (observed: ~1100
            // rows for limit=200), so the answer is capped here too.
            let nodes = try await listNodes(path, limit + 1)
            let capped = Array(nodes.prefix(limit))
            return Output(
                path: path,
                nodes: capped.map(Output.Node.init),
                truncated: nodes.count > limit,
                warning: Self.warning(capped)
            )
        } catch {
            throw Self.failure(error)
        }
    }

    /// A read's error as the assistant is told it, for both reads here.
    static func failure(_ error: any Error) -> ToolFailureReason {
        switch error {
        case let reason as ToolFailureReason: return reason
        case VOSpaceError.invalidPath: return .invalidArgument("path must not contain '..' segments")
        case NetworkError.unauthorized, NetworkError.httpError(401, _): return .authRequired
        default: return .backendError(errorWords(error))
        }
    }
}

// MARK: - get_vospace_node

/// Fetch one node's metadata: the node itself is asked for, so a folder of
/// any size answers.
struct GetVOSpaceNodeTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let path: String
    }

    typealias Output = ListVOSpacePathTool.Output.Node

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_vospace_node",
        description: "Fetch metadata for one VOSpace node. `path` is relative to the user's home (`folder/file.txt`); absolute `/home/<user>/…` is accepted and stripped. Requires auth.",
        schema: #"""
        {
          "type": "object",
          "required": ["path"],
          "properties": { "path": { "type": "string" } },
          "additionalProperties": false
        }
        """#
    )

    /// The node at `path`; nil when nothing is there.
    let node: @Sendable (_ path: String) async throws -> VOSpaceNodeOut?

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let trimmed = args.path.trimmingCharacters(in: .init(charactersIn: "/"))
        guard !trimmed.isEmpty else {
            throw ToolFailureReason.invalidArgument("path cannot be root for get_vospace_node")
        }
        do {
            guard let match = try await node(trimmed) else {
                throw ToolFailureReason.unknownTarget("vospace_node \(args.path)")
            }
            // `home/<user>` is the root too.
            guard !match.path.isEmpty else {
                throw ToolFailureReason.invalidArgument("path cannot be root for get_vospace_node")
            }
            return Output(match)
        } catch {
            throw ListVOSpacePathTool.failure(error)
        }
    }
}

extension ListVOSpacePathTool.Output.Node {
    init(_ node: VOSpaceNodeOut) {
        self.init(
            name: node.name,
            path: node.path,
            type: node.type,
            sizeBytes: node.sizeBytes,
            contentType: node.contentType,
            lastModifiedISO: node.lastModified.map { SharedFormatters.iso8601.string(from: $0) },
            isPublic: node.isPublic,
            exposedSecret: node.exposedSecret ? true : nil
        )
    }
}

// MARK: - DTO

struct VOSpaceNodeOut: Sendable {
    let name: String
    let path: String
    let type: String
    let sizeBytes: Int64?
    let contentType: String?
    let lastModified: Date?
    let isPublic: Bool
    /// Public, and of a kind that usually holds secrets (`VOSpaceSensitivity`).
    var exposedSecret = false
}
