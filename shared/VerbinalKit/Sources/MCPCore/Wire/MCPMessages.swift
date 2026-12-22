// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// MCP protocol message shapes — the strongly-typed counterparts to the
/// `params` / `result` JSON values inside JSON-RPC envelopes.
///
/// We type only the messages the bridge actually consumes. Anything else
/// passes through as raw JSON and is rejected at the dispatcher with
/// `methodNotFound`.

// MARK: - Initialize

public struct ClientInfo: Codable, Sendable, Equatable {
    public let name: String
    public let version: String

    public init(name: String, version: String) {
        self.name = name
        self.version = version
    }
}

public struct ServerInfo: Codable, Sendable, Equatable {
    public let name: String
    public let version: String

    public init(name: String, version: String) {
        self.name = name
        self.version = version
    }
}

public struct ServerCapabilities: Codable, Sendable, Equatable {
    public let tools: ToolsCapability?
    public let resources: ResourcesCapability?
    /// Logging capability is encoded as an open-ended JSON object —
    /// MCP spec allows servers to advertise log-level support; current
    /// shape is `{}` (no fields) but future extensions append here.
    public let logging: JSONValue?
    /// The extensions the server offers (2026-07-28), each with its settings: the Events
    /// extension's (plan 96 tier 2).
    public let extensions: [String: JSONValue]?

    public init(tools: ToolsCapability? = nil,
                resources: ResourcesCapability? = nil,
                logging: JSONValue? = nil,
                extensions: [String: JSONValue]? = nil) {
        self.tools = tools
        self.resources = resources
        self.logging = logging
        self.extensions = extensions
    }

    public struct ToolsCapability: Codable, Sendable, Equatable {
        public let listChanged: Bool?
        public init(listChanged: Bool? = nil) { self.listChanged = listChanged }
    }
    public struct ResourcesCapability: Codable, Sendable, Equatable {
        public let subscribe: Bool?
        public let listChanged: Bool?
        public init(subscribe: Bool? = nil, listChanged: Bool? = nil) {
            self.subscribe = subscribe
            self.listChanged = listChanged
        }
    }
}

public struct InitializeParams: Codable, Sendable, Equatable {
    public let protocolVersion: String
    public let clientInfo: ClientInfo?
    public let capabilities: JSONValue?  // pass-through; we don't negotiate v1

    public init(protocolVersion: String,
                clientInfo: ClientInfo? = nil,
                capabilities: JSONValue? = nil) {
        self.protocolVersion = protocolVersion
        self.clientInfo = clientInfo
        self.capabilities = capabilities
    }
}

public struct InitializeResult: Codable, Sendable, Equatable {
    public let protocolVersion: String
    public let capabilities: ServerCapabilities
    public let serverInfo: ServerInfo
    public let instructions: String?

    public init(protocolVersion: String,
                capabilities: ServerCapabilities,
                serverInfo: ServerInfo,
                instructions: String? = nil) {
        self.protocolVersion = protocolVersion
        self.capabilities = capabilities
        self.serverInfo = serverInfo
        self.instructions = instructions
    }
}

// MARK: - tools/list

public struct ToolDefinitionWire: Codable, Sendable, Equatable {
    public let name: String
    public let description: String
    public let inputSchema: JSONValue

    public init(name: String, description: String, inputSchema: JSONValue) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }
}

public struct ListToolsResult: Codable, Sendable, Equatable {
    public let tools: [ToolDefinitionWire]
    public let nextCursor: String?

    public init(tools: [ToolDefinitionWire], nextCursor: String? = nil) {
        self.tools = tools
        self.nextCursor = nextCursor
    }
}

// MARK: - resources/list

public struct ResourceWire: Codable, Sendable, Equatable {
    public let uri: String
    public let name: String
    public let description: String?
    public let mimeType: String?

    public init(uri: String, name: String, description: String? = nil, mimeType: String? = nil) {
        self.uri = uri
        self.name = name
        self.description = description
        self.mimeType = mimeType
    }
}

public struct ListResourcesResult: Codable, Sendable, Equatable {
    public let resources: [ResourceWire]
    public let nextCursor: String?

    public init(resources: [ResourceWire], nextCursor: String? = nil) {
        self.resources = resources
        self.nextCursor = nextCursor
    }
}

// MARK: - tools/call

public struct CallToolParams: Codable, Sendable, Equatable {
    public let name: String
    public let arguments: JSONValue?

    public init(name: String, arguments: JSONValue? = nil) {
        self.name = name
        self.arguments = arguments
    }
}

/// One block of MCP `content` — the tool's reply to the agent.
public enum CallToolContent: Codable, Sendable, Equatable {
    case text(String)
    /// Allow opaque JSON content blocks for forward-compatibility with
    /// future MCP content types (image, resource, etc.), and for a text block
    /// with fields `.text` cannot hold. An object with a string `type`.
    case other(JSONValue)

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        // The whole block, so that no field is dropped.
        let raw = try JSONValue(from: decoder)
        if type == "text", case .object(let fields) = raw,
           fields.keys.allSatisfy({ CodingKeys(stringValue: $0) != nil }) {
            self = .text(try c.decode(String.self, forKey: .text))
        } else {
            self = .other(raw)
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .text(let text):
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode("text", forKey: .type)
            try c.encode(text, forKey: .text)
        case .other(let json):
            try json.encode(to: encoder)
        }
    }

    /// An MCP `image` content block (base64 payload + media type), carried via
    /// the `.other` opaque case so the agent receives an inline, displayable
    /// image. Used by server-side fetch tools (e.g. `get_preview_image`) that
    /// return raw bytes rather than a URL.
    public static func image(base64: String, mimeType: String) -> CallToolContent {
        .other(.object([
            "type": .string("image"),
            "data": .string(base64),
            "mimeType": .string(mimeType),
        ]))
    }

    private enum CodingKeys: String, CodingKey {
        case type, text
    }
}

public struct CallToolResult: Codable, Sendable, Equatable {
    public let content: [CallToolContent]
    public let isError: Bool?

    public init(content: [CallToolContent], isError: Bool? = nil) {
        self.content = content
        self.isError = isError
    }
}
