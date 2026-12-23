// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Whether a container registry takes a username and secret, by the Docker
/// Registry V2 token protocol: Harbor's, and any OCI registry's that follows
/// it (Docker Hub, Quay, GHCR). Asked as credentials are entered, before a
/// session that could not pull its image waits minutes in Pending.
enum OCIRegistryAuthProbe {

    /// Outcome of a credential test. Distinct cases let
    /// the UI render different icons / colours per state instead
    /// of one generic "failed" label.
    enum Outcome: Equatable, Sendable {
        /// Token endpoint returned 200 — Harbor confirms these
        /// credentials are valid. The associated message is a
        /// short human note ("Credentials valid.") for the UI to
        /// display.
        case success(message: String)
        /// Token endpoint returned 401 or 403 — credentials
        /// reached Harbor but Harbor rejected them. Most common
        /// cause: user entered their CADC password instead of
        /// the Harbor CLI secret, or the CLI secret has expired.
        case unauthorized
        /// One of `registryHost`, `username`, or the Keychain
        /// secret is missing. The reason is included so the UI
        /// can tell the user exactly which field to fix.
        case missingConfiguration(reason: String)
        /// Registry responded with `WWW-Authenticate` we couldn't
        /// parse, or didn't challenge at all. Surfaces in the
        /// UI as "registry behaving unexpectedly" — likely a
        /// non-Harbor host or a misconfigured one.
        case invalidChallenge(message: String)
        /// DNS, TLS, timeout, or an unexpected HTTP status that
        /// isn't 200/401/403. The wrapped message is the
        /// `URLError.localizedDescription` or a brief
        /// "HTTP NNN" string.
        case networkError(message: String)
    }

    /// Asks the registry at `host` whether it takes `user` and `secret`: no
    /// Keychain and no settings, so tests drive it with a
    /// `MockURLProtocol` session.
    ///
    ///   1. `GET https://<host>/v2/` with no credentials: a registry that wants
    ///      them answers 401 with
    ///      `WWW-Authenticate: Bearer realm="…", service="…"`.
    ///   2. The realm and service are read from that challenge.
    ///   3. `GET <realm>?service=<service>` with
    ///      `Authorization: Basic base64(user:secret)`: 200 when they are
    ///      valid; 401 or 403 when they are rejected.
    ///
    /// `host` is the bare hostname, with no scheme. A dead host is given up
    /// after `RequestTimeout.lookup`.
    static func test(
        host: String,
        user: String,
        secret: String,
        session: URLSession
    ) async -> Outcome {
        guard !host.isEmpty else {
            return .missingConfiguration(reason: "Registry host is empty.")
        }
        guard !user.isEmpty else {
            return .missingConfiguration(reason: "Username is empty.")
        }
        guard !secret.isEmpty else {
            return .missingConfiguration(reason: "No secret stored — paste your Harbor CLI secret and click Save Secret first.")
        }

        // Step 1: ping /v2/ to discover the auth realm.
        // A host and port alone: a path, "@", "?" or "#" would send the credentials elsewhere.
        guard let pingURL = URL(string: "https://\(host)/v2/"), pingURL.path == "/v2",
              pingURL.user == nil, pingURL.password == nil, pingURL.query == nil, pingURL.fragment == nil else {
            return .networkError(message: "Could not construct https://\(host)/v2/")
        }
        var pingRequest = URLRequest(url: pingURL)
        pingRequest.httpMethod = "GET"
        pingRequest.timeoutInterval = RequestTimeout.lookup
        let pingResponse: HTTPURLResponse
        do {
            let (_, raw) = try await session.recordedData(for: pingRequest)
            guard let http = raw as? HTTPURLResponse else {
                return .networkError(message: "Registry returned a non-HTTP response.")
            }
            pingResponse = http
        } catch {
            return .networkError(message: error.localizedDescription)
        }

        // Some registries return 200 here (no auth required) —
        // that's actually success: anyone can pull, no token
        // needed. Surface it as such so the user knows.
        if (200..<300).contains(pingResponse.statusCode) {
            return .success(message: "Registry is publicly accessible — no credentials needed for image pulls.")
        }

        // Anything other than 401 + WWW-Authenticate is unexpected.
        guard pingResponse.statusCode == 401,
              let challenge = pingResponse.value(forHTTPHeaderField: "WWW-Authenticate") else {
            return .networkError(message: "Unexpected HTTP \(pingResponse.statusCode) from \(host)/v2/")
        }

        // Step 2: parse the Bearer challenge.
        guard let parsed = parseBearerChallenge(challenge) else {
            return .invalidChallenge(message: "Could not parse WWW-Authenticate: \(challenge)")
        }
        guard let realm = parsed.realm, let realmURL = URL(string: realm) else {
            return .invalidChallenge(message: "Bearer challenge missing or malformed realm.")
        }
        // The secret goes to the realm: never in the clear.
        guard realmURL.scheme?.lowercased() == "https", realmURL.host?.isEmpty == false else {
            return .invalidChallenge(message: "The realm is not an https address: \(realm)")
        }

        // Step 3: GET <realm>?service=<service> with Basic auth.
        var components = URLComponents(url: realmURL, resolvingAgainstBaseURL: false)
        var queryItems: [URLQueryItem] = components?.queryItems ?? []
        if let service = parsed.service {
            queryItems.append(URLQueryItem(name: "service", value: service))
        }
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let tokenURL = components?.url else {
            return .invalidChallenge(message: "Could not construct token URL from realm \(realm)")
        }

        var tokenRequest = URLRequest(url: tokenURL)
        tokenRequest.httpMethod = "GET"
        tokenRequest.timeoutInterval = RequestTimeout.lookup
        let basicAuth = "\(user):\(secret)"
        guard let basicData = basicAuth.data(using: .utf8) else {
            return .networkError(message: "Could not UTF-8 encode credentials.")
        }
        tokenRequest.setValue(
            "Basic \(basicData.base64EncodedString())",
            forHTTPHeaderField: "Authorization"
        )

        do {
            let (_, raw) = try await session.recordedData(for: tokenRequest)
            guard let http = raw as? HTTPURLResponse else {
                return .networkError(message: "Token endpoint returned a non-HTTP response.")
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return .unauthorized
            }
            if (200..<300).contains(http.statusCode) {
                return .success(message: "Credentials valid. Harbor issued an auth token successfully.")
            }
            return .networkError(message: "Token endpoint returned HTTP \(http.statusCode).")
        } catch {
            return .networkError(message: error.localizedDescription)
        }
    }

    /// Parse a Docker Registry V2 `WWW-Authenticate: Bearer …`
    /// challenge into its `realm` + `service` parameters.
    ///
    /// Tolerates:
    ///   * `Bearer realm="x", service="y"` (standard form)
    ///   * additional parameters (`scope`, `error`, etc.) which
    ///     we ignore
    ///   * single OR double quotes around values, commas inside them
    ///   * other schemes' challenges before or after it
    ///   * stray whitespace
    ///
    /// Returns `nil` when the header has no `Bearer` challenge.
    static func parseBearerChallenge(
        _ challenge: String
    ) -> (realm: String?, service: String?)? {
        // Cut at the commas outside quotes. A quote opens only a value, after its "=".
        var items = [""]
        var quote: Character?
        for character in challenge {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'",
                      items[items.count - 1].last(where: { !$0.isWhitespace }) == "=" {
                quote = character
            } else if character == "," {
                items.append("")
                continue
            }
            items[items.count - 1].append(character)
        }

        var scheme = ""
        var sawBearer = false
        var realm: String?
        var service: String?

        for item in items {
            var parameter = item.trimmingCharacters(in: .whitespaces)
            let head = parameter.prefix { !$0.isWhitespace && $0 != "=" }
            let rest = parameter.dropFirst(head.count).trimmingCharacters(in: .whitespaces)
            // A word not followed by "=" starts the next challenge.
            if !rest.hasPrefix("=") {
                scheme = head.lowercased()
                if scheme == "bearer" { sawBearer = true }
                parameter = rest
            }
            guard scheme == "bearer", let eq = parameter.firstIndex(of: "=") else { continue }
            let key = parameter[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
            var value = parameter[parameter.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            // Strip surrounding quotes (either ' or ").
            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            } else if value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            switch key {
            case "realm":   realm = value
            case "service": service = value
            default: break
            }
        }

        return sawBearer ? (realm, service) : nil
    }
}
