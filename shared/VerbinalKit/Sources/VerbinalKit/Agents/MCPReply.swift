// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// The answers `MCPBridgeService` sends: a body encoded, and a tool's result as MCP's `tools/call`
/// result.
enum MCPReply {

    static func success<T: Encodable>(id: JSONRPCID, body: T) -> JSONRPCResponse {
        do {
            let bytes = try JSONEncoder().encode(body)
            return .success(id: id, result: bytes)
        } catch {
            return .failure(
                id: id,
                error: JSONRPCErrorPayload(
                    code: JSONRPCErrorCode.internalError,
                    message: "encode failed: \(error)"
                )
            )
        }
    }

    static func toolResult(id: JSONRPCID, result: ToolResult, note: CallTiming.Note? = nil) -> JSONRPCResponse {
        // The timing note is its own block after the reply's: the reply
        // stays byte for byte as it was.
        let timing: [CallToolContent] = note.map { [.text($0.json)] } ?? []
        switch result {
        case .data(let bytes):
            // Wrap raw JSON in a single text content block. Agents that
            // want structured content can parse the JSON.
            // A stray byte is one replacement character, not an empty answer.
            let text = String(decoding: bytes, as: UTF8.self)
            let payload = CallToolResult(content: [.text(text)] + timing, isError: false)
            return success(id: id, body: payload)

        case .proposed(let proposal):
            // Tell the agent what was queued — `proposalID`, as an applied
            // change says it (handout 31: this one said `proposalId`). They
            // can poll get_proposal_state by id.
            let summary = (try? JSONEncoder().encode(Waiting(proposalID: proposal.id, kind: proposal.kind, summary: proposal.summary)))
                .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            let payload = CallToolResult(content: [.text(summary)] + timing, isError: false)
            return success(id: id, body: payload)

        case .failed(let reason):
            let payload = CallToolResult(
                content: [.text(reason.description)] + timing,
                isError: true
            )
            return success(id: id, body: payload)

        case .image(let data, let mimeType, let caption):
            // Inline image block (base64) so the agent can display it, plus an
            // optional metadata text block.
            var blocks: [CallToolContent] = [.image(base64: data.base64EncodedString(), mimeType: mimeType)]
            if let caption, !caption.isEmpty { blocks.append(.text(caption)) }
            let payload = CallToolResult(content: blocks + timing, isError: false)
            return success(id: id, body: payload)
        }
    }

    /// What a change waiting in Pending answers.
    /// A change that waits for the person (plan 36 1.3): it says so, beside
    /// `applied: true` for one that did not wait.
    private struct Waiting: Encodable, Sendable {
        let proposalID: UUID
        let kind: String
        let summary: String
        var applied = false
        var pending = true
        var waitsFor = "the person, in Pending"
    }
}
