// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Service for resolving astronomical target names to coordinates.
/// Wraps TAPClient.resolveTarget with caching. When CADC's
/// resolver cannot place a name — it consults SIMBAD, NED and VizieR, and
/// degrades with CDS — Sesame at the person's mirrors is asked, and the
/// answer says so (plan 58 C, the person's D4). The Search box and
/// `resolve_target` both come here.
actor TargetResolverService {
    private let tapClient: TAPClient
    private let mirrors: LiveMirrors
    private let session: URLSession
    private var cache: [String: ResolverResult] = [:]
    /// Oldest first, for the cap.
    private var cacheOrder: [String] = []
    private static let cacheCapacity = 200

    init(tapClient: TAPClient, mirrors: LiveMirrors = .shared, session: URLSession = TAPClient.boundedSession) {
        self.tapClient = tapClient
        self.mirrors = mirrors
        self.session = session
    }

    /// Resolve a target name, using cache when available. A transient
    /// designation that finds nothing is tried in the spellings the
    /// services know (``TransientName``); a miss says what was tried.
    func resolve(target: String, service: ResolverValue) async throws -> ResolverResult {
        let cacheKey = "\(target.lowercased())|\(service.rawValue)"
        if let cached = cache[cacheKey] {
            return cached
        }

        let serviceName = service == .all ? "all" : service.rawValue.lowercased()
        let spellings = [target] + (TransientName(target)?.alternates(to: target) ?? [])
        var firstError: Error?
        for name in spellings {
            do {
                let result = try await tapClient.resolveTarget(name: name, service: serviceName)
                keep(result, as: cacheKey)
                return result
            } catch {
                // A lookup that was stopped asks nobody else.
                try Task.checkCancellation()
                firstError = firstError ?? error
            }
        }
        // Sesame resolves through SIMBAD, NED and VizieR: asked for those, not for NED alone.
        if service == .all || service == .simbad || service == .vizier {
            for name in spellings {
                let (answered, found) = try await sesame(name)
                if let found {
                    keep(found, as: cacheKey)
                    return found
                }
                // No mirror answered: another spelling would only wait again.
                if !answered { break }
            }
        }
        // Not answering is said as that, not as a name nobody knows.
        if let firstError, case SearchError.queryError = firstError { throw firstError }
        guard spellings.count > 1 else { throw firstError ?? SearchError.networkError("Target resolution failed") }
        throw SearchError.networkError(
            "\"\(target)\" was not found as \(spellings.map { "\"\($0)\"" }.joined(separator: ", ")) by NED, SIMBAD or VizieR")
    }

    /// Sesame at the mirrors, in their order: the first answer that places the
    /// name. An answer that finds nothing ends it — every mirror reads the
    /// same SIMBAD; a mirror that does not answer hands on. `answered` is
    /// false when none did.
    private func sesame(_ name: String) async throws -> (answered: Bool, found: ResolverResult?) {
        let stats = RequestLedger.shared.stats()
        let turn = MirrorOrder.order(mirrors.current.filter { $0.sesame != nil }) { mirror in
            MirrorState(stats.first {
                $0.service.id == (mirror.sesameHost == mirror.coneHost ? mirror.coneServiceID : mirror.sesameServiceID)
            })
        }
        for (index, mirror) in turn.enumerated() {
            guard let base = mirror.sesame, let url = Sesame.url(base: base, name: name) else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = index == turn.count - 1 ? RequestTimeout.standard : VizierClient.quickWait
            let reply = try? await session.recordedData(for: request, anonymous: true)
            try Task.checkCancellation()
            guard let (data, response) = reply, (response as? HTTPURLResponse)?.statusCode == 200 else { continue }
            let xml = String(decoding: data, as: UTF8.self)
            guard xml.contains("<Sesame") else { continue }
            guard let found = Sesame.parse(xml) else { return (true, nil) }
            return (true, ResolverResult(target: name, service: "Sesame at \(mirror.name), by \(found.resolver)",
                                         coordsRA: String(found.raDeg), coordsDec: String(found.decDeg),
                                         coordsys: "ICRS", objectType: found.objectType))
        }
        return (false, nil)
    }

    private func keep(_ result: ResolverResult, as key: String) {
        if cache.updateValue(result, forKey: key) == nil { cacheOrder.append(key) }
        if cacheOrder.count > Self.cacheCapacity { cache[cacheOrder.removeFirst()] = nil }
    }

    func clearCache() {
        cache.removeAll()
        cacheOrder.removeAll()
    }
}
