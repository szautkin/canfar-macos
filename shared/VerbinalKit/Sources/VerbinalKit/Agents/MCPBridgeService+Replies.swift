// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// The bridge's plain answers: the resources it has none of, and its refusals.
extension MCPBridgeService {

    // MARK: - resources/list, resources/read

    /// canfar-mac doesn't expose any MCP resources today (the read tools
    /// already cover the surface). Returning an empty list satisfies
    /// clients that gate registration on a successful `resources/list`
    /// after they see `resources` in the capabilities advertisement.
    func handleResourcesList(_ request: JSONRPCRequest) -> JSONRPCResponse {
        guard initialized else { return notInitialized(id: request.id) }
        return MCPReply.success(id: request.id, body: ListResourcesResult(resources: []))
    }

    func handleResourcesRead(_ request: JSONRPCRequest) -> JSONRPCResponse {
        guard initialized else { return notInitialized(id: request.id) }
        // No URI is registered, so any read is invalid.
        return .failure(id: request.id, error: JSONRPCErrorPayload(
            code: JSONRPCErrorCode.invalidParams,
            message: "No resources are exposed by this server."
        ))
    }

    // MARK: - Helpers

    /// Every reply names its session in `_meta`, so it can be matched to the
    /// session's log (plan 25 S).
    func stamped(_ response: JSONRPCResponse) -> JSONRPCResponse {
        guard let result = response.result else { return response }
        return .success(id: response.id, result: MCPProtocol.withMeta(result, AgentSession.metaKey, session.uuidString))
    }

    func notInitialized(id: JSONRPCID) -> JSONRPCResponse {
        .failure(id: id, error: JSONRPCErrorPayload(
            code: JSONRPCErrorCode.serverNotInitialized,
            message: "Server has not been initialized."
        ))
    }

    func notApproved(id: JSONRPCID) -> JSONRPCResponse {
        .failure(id: id, error: JSONRPCErrorPayload(
            code: JSONRPCErrorCode.sessionNotApproved,
            message: "Client not approved by user."
        ))
    }

    func invalidParams(_ msg: String) -> JSONRPCErrorPayload {
        JSONRPCErrorPayload(code: JSONRPCErrorCode.invalidParams, message: msg)
    }

    /// Marker used as the `result` body for methods that succeed but
    /// have nothing to report (`logging/setLevel`, `ping`).
    struct EmptyObject: Encodable, Sendable {}
}
