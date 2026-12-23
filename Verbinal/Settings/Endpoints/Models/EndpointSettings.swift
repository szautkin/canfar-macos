// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// One editable service endpoint. Raw values double as persistence keys
/// and as the `APIEndpoints` field names they map onto.
enum EndpointField: String, CaseIterable, Identifiable, Codable, Sendable {
    case loginBaseURL
    case skahaBaseURL
    case acBaseURL
    case storageBaseURL
    case archiveBaseURL
    case externalBaseURL
    case registryBaseURL

    var id: String { rawValue }

    var title: String {
        switch self {
        case .loginBaseURL: return String(localized: "Login (CADC AC)")
        case .skahaBaseURL: return String(localized: "Science Platform (Skaha)")
        case .acBaseURL: return String(localized: "Account (Science Platform AC)")
        case .storageBaseURL: return String(localized: "Storage (VOSpace nodes)")
        case .archiveBaseURL: return String(localized: "Archive (TAP / DataLink)")
        case .externalBaseURL: return String(localized: "External web (browser)")
        case .registryBaseURL: return String(localized: "IVOA registry (reg)")
        }
    }

    /// Hardcoded CANFAR default — read from `APIEndpoints()` so the
    /// Settings UI can never drift from what the app actually falls
    /// back to.
    var defaultValue: String {
        let defaults = APIEndpoints()
        switch self {
        case .loginBaseURL: return defaults.loginBaseURL
        case .skahaBaseURL: return defaults.skahaBaseURL
        case .acBaseURL: return defaults.acBaseURL
        case .storageBaseURL: return defaults.storageBaseURL
        case .archiveBaseURL: return defaults.archiveBaseURL
        case .externalBaseURL: return defaults.externalBaseURL
        case .registryBaseURL: return defaults.registryBaseURL
        }
    }

    /// The `ivo://` resource ID whose capabilities document locates this
    /// service, when the registry can resolve it. `nil` for endpoints the
    /// registry doesn't describe (browser URLs and the registry itself).
    var resourceID: String? {
        switch self {
        case .loginBaseURL: return "ivo://cadc.nrc.ca/gms"
        case .skahaBaseURL: return "ivo://cadc.nrc.ca/skaha"
        case .storageBaseURL: return "ivo://cadc.nrc.ca/arc"
        case .archiveBaseURL: return "ivo://cadc.nrc.ca/argus"
        case .acBaseURL: return "ivo://cadc.nrc.ca/ums"
        case .externalBaseURL, .registryBaseURL: return nil
        }
    }
}

/// User-entered endpoint overrides. An absent entry means "use the
/// resolved/default value"; values are normalized on write (trimmed,
/// trailing slash dropped) so computed path suffixes concatenate cleanly.
struct EndpointOverrides: Codable, Equatable, Sendable {
    private(set) var values: [EndpointField: String] = [:]

    var isEmpty: Bool { values.isEmpty }

    subscript(field: EndpointField) -> String? { values[field] }

    /// Set (or clear, when nil/blank) an override. Returns true when the
    /// stored value actually changed.
    @discardableResult
    mutating func set(_ value: String?, for field: EndpointField) -> Bool {
        let normalized = value.flatMap(Self.normalize)
        guard values[field] != normalized else { return false }
        values[field] = normalized
        return true
    }

    /// Trim whitespace and drop a trailing "/"; blank collapses to nil.
    static func normalize(_ value: String) -> String? {
        var trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed = String(trimmed.dropLast()) }
        return trimmed.isEmpty ? nil : trimmed
    }

    /// A usable endpoint base: http(s) scheme plus a host, and no query or
    /// fragment, which the paths added to it would land in.
    static func isValidBase(_ value: String) -> Bool {
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty,
              url.query == nil, url.fragment == nil else { return false }
        return true
    }
}

/// Snapshot of what the IVOA registry said the service locations are.
/// Persisted to disk so later launches start from the last-known-good
/// resolution even when offline.
struct ResolvedEndpoints: Codable, Equatable, Sendable {
    /// Resolved base URLs, keyed by the endpoint field they replace.
    /// Only resolvable fields ever appear here.
    var values: [EndpointField: String] = [:]
    /// Raw per-resource service roots, for the Settings status UI.
    var perService: [String: String] = [:]
    /// Each URL as its service published it, by capability (plan 53 B).
    /// Optional, so a cache written before it still loads.
    var capabilities: [ServiceCapability: String]? = nil
    /// Non-fatal oddities found during resolution (e.g. archive services
    /// disagreeing on a common host root). Shown in the Settings tab.
    var warnings: [String] = []
    var fetchedAt: Date
    /// Which registry produced this snapshot — a stale cache from a
    /// different registry must not silently apply after the user points
    /// the app elsewhere.
    var registryBaseURL: String
}

/// Where an endpoint's effective value came from.
enum EndpointSource: String, Sendable {
    case override
    case resolved
    case defaultValue
}

/// Pure precedence engine: user override > cached registry resolution >
/// hardcoded CANFAR default, decided per field.
enum EndpointResolution {

    static func effectiveValue(
        for field: EndpointField,
        overrides: EndpointOverrides,
        resolved: ResolvedEndpoints?
    ) -> String {
        if let value = overrides[field] { return value }
        if let value = resolved?.values[field] { return value }
        return field.defaultValue
    }

    static func source(
        for field: EndpointField,
        overrides: EndpointOverrides,
        resolved: ResolvedEndpoints?
    ) -> EndpointSource {
        if overrides[field] != nil { return .override }
        if resolved?.values[field] != nil { return .resolved }
        return .defaultValue
    }

    static func effective(
        overrides: EndpointOverrides,
        resolved: ResolvedEndpoints?
    ) -> APIEndpoints {
        func value(_ field: EndpointField) -> String {
            effectiveValue(for: field, overrides: overrides, resolved: resolved)
        }
        // A field the person overrode drops its service's published URLs:
        // the override wins (plan 53 B2).
        let published = (resolved?.capabilities ?? [:]).filter { overrides[$0.key.field] == nil }
        let roots = (resolved?.perService ?? [:]).filter { id, _ in
            EndpointField.of(resource: id).map { overrides[$0] == nil } ?? true
        }
        return APIEndpoints(
            loginBaseURL: value(.loginBaseURL),
            skahaBaseURL: value(.skahaBaseURL),
            acBaseURL: value(.acBaseURL),
            storageBaseURL: value(.storageBaseURL),
            registryBaseURL: value(.registryBaseURL),
            archiveBaseURL: value(.archiveBaseURL),
            externalBaseURL: value(.externalBaseURL),
            capabilityURLs: published,
            serviceRoots: roots
        )
    }
}

extension EndpointField {
    /// The field a registry resource backs: an override of it sets aside
    /// what the registry said about that resource.
    static func of(resource id: String) -> EndpointField? {
        allCases.first { $0.resourceID == id } ?? ServiceCapability.allCases.first { $0.resourceID == id }?.field
    }
}

extension ServiceCapability {
    /// The endpoint field whose service publishes it: an override of that
    /// field sets aside what the registry said for it.
    var field: EndpointField {
        switch self {
        case .login, .whoami, .users: .loginBaseURL
        case .sessions, .images, .context, .repository: .skahaBaseURL
        case .nodes: .storageBaseURL
        case .tap, .datalink, .meta, .pkg, .resolver, .files: .archiveBaseURL
        }
    }
}
