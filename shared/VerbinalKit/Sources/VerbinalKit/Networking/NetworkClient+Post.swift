// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// POSTs: a form, or a document.
extension NetworkClient {
    public func post(
        _ urlString: String,
        formData: [String: String],
        headers: [String: String]? = nil,
        timeout: TimeInterval = RequestTimeout.standard,
        allowAuthRetry: Bool = true
    ) async throws -> (Data, HTTPURLResponse) {
        try await post(
            urlString,
            formPairs: formData.map { ($0.key, $0.value) },
            headers: headers,
            timeout: timeout,
            allowAuthRetry: allowAuthRetry
        )
    }

    /// POST with ordered `(key, value)` pairs — duplicate keys allowed.
    /// Skaha headless launches require multi-value form fields (e.g.
    /// `env=KEY1=VAL1` repeated per environment variable, matching the
    /// canonical Python `canfar` client). The dictionary variant above
    /// can't express that; this one is the single source of truth and
    /// the dictionary form delegates to it.
    public func post(
        _ urlString: String,
        formPairs: [(String, String)],
        headers: [String: String]? = nil,
        timeout: TimeInterval = RequestTimeout.standard,
        allowAuthRetry: Bool = true
    ) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest(urlString, method: "POST", timeout: timeout)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        let body = formPairs
            .map { key, value in
                "\(Self.formEncode(key))=\(Self.formEncode(value))"
            }
            .joined(separator: "&")
        request.httpBody = body.data(using: .utf8)

        if let headers {
            for (key, value) in headers {
                request.setValue(value, forHTTPHeaderField: key)
            }
        }

        return try await execute(request, allowAuthRetry: allowAuthRetry)
    }

    /// Stricter than `.urlQueryAllowed`: also encodes `&`, `=`, `+`, `?`, `;`
    /// so they survive transit through a form-encoded body. Without this
    /// an env value like `FOO=bar&baz` would get parsed by the server as
    /// two separate fields.
    private static let formAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.subtract(CharacterSet(charactersIn: "&=+?;"))
        return set
    }()

    private static func formEncode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? s
    }

    /// POST with a raw body (e.g. VOSpace setNode XML documents — the
    /// UpdateNodeAction is a POST, unlike CreateNodeAction's PUT).
    public func post(
        _ urlString: String,
        body: Data,
        contentType: String,
        timeout: TimeInterval = RequestTimeout.standard
    ) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest(urlString, method: "POST", timeout: timeout)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await execute(request)
    }
}
