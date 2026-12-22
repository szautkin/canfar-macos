// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// How a request to CADC or CANFAR failed, as NetworkClient says it.
public enum NetworkError: LocalizedError, Sendable {
    case invalidURL(String)
    case invalidResponse
    case unauthorized
    case httpError(Int, String)

    public var isUnauthorized: Bool {
        if case .unauthorized = self { return true }
        return false
    }

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url): return "Invalid URL: \(url)"
        case .invalidResponse: return "Invalid server response"
        case .unauthorized: return "Authentication required"
        case .httpError(let code, let body) where Self.isAnonymousRefusal(code, body):
            return "CANFAR took the request as anonymous: it could not confirm who you are. If it lasts, sign out and in again; CADC's account service may be unavailable."
        case .httpError(let code, let body): return "HTTP \(code): \(body)"
        }
    }

    /// Skaha's answer to a request it took as anonymous — no credential, or
    /// one it could not resolve: 400 "cannot get group memberships for anonymous".
    public static func isAnonymousRefusal(_ status: Int, _ body: Data) -> Bool {
        status == 400 && String(decoding: body.prefix(512), as: UTF8.self).contains("for anonymous")
    }

    /// The same, of an error's text: asked of every error described, so it
    /// copies nothing unless the status is the one.
    public static func isAnonymousRefusal(_ status: Int, _ body: String) -> Bool {
        status == 400 && String(decoding: body.utf8.prefix(512), as: UTF8.self).contains("for anonymous")
    }
}
