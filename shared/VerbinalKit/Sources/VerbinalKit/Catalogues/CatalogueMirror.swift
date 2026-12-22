// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os

/// One address of VizieR and Sesame (plan 58). A mirror serves the same
/// catalogues as CDS; what it offers differs: CDS's TAP, or only VizieR's own
/// query interface (ASU, under `/viz-bin`), and Sesame or not.
public struct CatalogueMirror: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// Where it is, as the person reads it: "CfA, Harvard, USA".
    public var place: String
    /// TAP's base, `…/TAPVizieR/tap`; nil when the mirror has none.
    public var tap: String?
    /// VizieR's own interface, `…/viz-bin`; nil when none.
    public var asu: String?
    /// Sesame, `…/nph-sesame`; nil when none.
    public var sesame: String?
    public var enabled: Bool
    /// Shipped with the app, not added by the person.
    public var builtIn: Bool

    public init(id: String, name: String, place: String, tap: String? = nil, asu: String? = nil, sesame: String? = nil,
                enabled: Bool = true, builtIn: Bool = false) {
        self.id = id
        self.name = name
        self.place = place
        self.tap = Self.given(tap)
        self.asu = Self.given(asu)
        self.sesame = Self.given(sesame)
        self.enabled = enabled
        self.builtIn = builtIn
    }

    /// A saved list is read through `init`, so a blank address is none.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: c.decode(String.self, forKey: .id), name: c.decode(String.self, forKey: .name),
                      place: c.decode(String.self, forKey: .place), tap: c.decodeIfPresent(String.self, forKey: .tap),
                      asu: c.decodeIfPresent(String.self, forKey: .asu), sesame: c.decodeIfPresent(String.self, forKey: .sesame),
                      enabled: c.decode(Bool.self, forKey: .enabled), builtIn: c.decode(Bool.self, forKey: .builtIn))
    }

    private static func given(_ address: String?) -> String? {
        let trimmed = address?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    /// The service id the request ledger names its requests by, one per host:
    /// `vizier-cfa` for the cone, `sesame-cfa` for names; CDS's keep the
    /// names they had before mirrors were the person's (`vizier-cds-unistra`).
    public var coneServiceID: String { "vizier-\(id)" }
    public var sesameServiceID: String { "sesame-\(id)" }

    /// The host a cone search goes to: TAP's when it has TAP, else ASU's.
    public var coneHost: String? { URL(string: tap ?? asu ?? "")?.host?.lowercased() }
    public var sesameHost: String? { URL(string: sesame ?? "")?.host?.lowercased() }

    /// TAP's `/sync`, where a query is posted.
    public var tapSyncURL: String? { tap.map { $0.hasSuffix("/") ? $0 + "sync" : $0 + "/sync" } }

    /// The page that says whether the cone search answers: TAP's own
    /// availability, else VizieR's interface itself.
    public var availabilityURL: String? {
        if let tap { return (tap.hasSuffix("/") ? String(tap.dropLast()) : tap) + "/availability" }
        return asu
    }

    /// Whether Verbinal may ask it: a cone or names, and every address it
    /// gives an HTTPS one with a host.
    public var isUsable: Bool {
        let addresses = [tap, asu, sesame].compactMap { $0 }
        return !addresses.isEmpty && addresses.allSatisfy { address in
            guard let url = URL(string: address), url.scheme?.lowercased() == "https" else { return false }
            return url.host?.isEmpty == false
        }
    }

    /// Shipped with the app: CDS first, then the mirrors that answered from a
    /// CANFAR session during CDS's incident of 2026-11-11 (CfA, IDIA), in the
    /// person's order. NAOJ did not answer then: listed, off, until it does.
    public static let defaults: [CatalogueMirror] = [
        CatalogueMirror(id: "cds-unistra", name: "CDS", place: "Strasbourg, France",
                        tap: "https://tapvizier.cds.unistra.fr/TAPVizieR/tap", asu: "https://vizier.cds.unistra.fr/viz-bin",
                        sesame: "https://cds.unistra.fr/cgi-bin/nph-sesame", builtIn: true),
        CatalogueMirror(id: "cds-u-strasbg", name: "CDS (second address)", place: "Strasbourg, France",
                        tap: "https://tapvizier.u-strasbg.fr/TAPVizieR/tap", builtIn: true),
        CatalogueMirror(id: "cfa", name: "CfA", place: "Harvard, USA",
                        asu: "https://vizier.cfa.harvard.edu/viz-bin", sesame: "https://vizier.cfa.harvard.edu/viz-bin/nph-sesame",
                        builtIn: true),
        CatalogueMirror(id: "idia", name: "IDIA", place: "Cape Town, South Africa",
                        asu: "https://vizier.idia.ac.za/viz-bin", sesame: "https://vizier.idia.ac.za/viz-bin/nph-sesame",
                        builtIn: true),
        CatalogueMirror(id: "naoj", name: "NAOJ", place: "Tokyo, Japan",
                        asu: "https://vizier.nao.ac.jp/viz-bin", enabled: false, builtIn: true),
    ]
}

/// How a mirror has been answering, from the requests Verbinal already made
/// to it (`RequestLedger`), not from a second set of books.
public enum MirrorState: Sendable, Equatable {
    /// Not asked lately.
    case unknown
    case answering(since: Date)
    /// Its last request failed, with no answer since: one timeout is enough
    /// to ask it last, so the next search does not wait for it again.
    case failing(since: Date)

    /// What the ledger says of the service: its last outcome, an answer or a
    /// failure; nothing when it was not asked lately.
    public init(_ stats: RequestLedger.ServiceStats?) {
        guard let stats else { self = .unknown; return }
        let failed = stats.lastFailure.map { $0.finished ?? $0.started }
        if stats.isFailing {
            self = .failing(since: failed ?? .distantPast)
        } else if let answered = stats.lastAnswer, failed.map({ answered >= $0 }) ?? true {
            self = .answering(since: answered)
        } else if let failed {
            self = .failing(since: failed)
        } else {
            self = .unknown
        }
    }

    var rank: Int {
        switch self {
        case .answering: 0
        case .unknown: 1
        case .failing: 2
        }
    }
}

public enum MirrorOrder {
    /// The mirrors to ask, in turn: the person's order, the ones switched on,
    /// answering before unknown before failing, and among failing ones the
    /// one that failed longest ago first, as the likeliest to be back.
    public static func order(_ mirrors: [CatalogueMirror], state: (CatalogueMirror) -> MirrorState) -> [CatalogueMirror] {
        let ranked = mirrors.enumerated().filter { $0.element.enabled && $0.element.isUsable }
            .map { (index: $0.offset, mirror: $0.element, state: state($0.element)) }
        return ranked.sorted { a, b in
            if a.state.rank != b.state.rank { return a.state.rank < b.state.rank }
            if case .failing(let x) = a.state, case .failing(let y) = b.state, x != y { return x < y }
            return a.index < b.index
        }
        .map(\.mirror)
    }
}

extension CatalogueMirror {
    /// The person's saved list, with any mirror the app has shipped since put
    /// at its end, as shipped: what they changed stays; what is new appears.
    public static func merged(saved: [CatalogueMirror]?) -> [CatalogueMirror] {
        guard let saved, !saved.isEmpty else { return defaults }
        let known = Set(saved.map(\.id))
        return saved + defaults.filter { !known.contains($0.id) }
    }
}

/// The mirrors in use, read on every request; Settings updates them, and the
/// next cone search follows (plan 58, as `LiveEndpoints` for CADC's services).
public final class LiveMirrors: Sendable {
    /// The app's list: Settings writes it, every client reads it (as the
    /// request ledger is one for the app).
    public static let shared = LiveMirrors(namesHosts: true)

    private let value: OSAllocatedUnfairLock<[CatalogueMirror]>
    /// Only the app's list names hosts in the process's ledger; another
    /// list (a test's, a preview's) leaves it alone.
    private let namesHosts: Bool

    public init(_ mirrors: [CatalogueMirror] = CatalogueMirror.defaults, namesHosts: Bool = false) {
        value = OSAllocatedUnfairLock(initialState: mirrors)
        self.namesHosts = namesHosts
        if namesHosts { Self.nameInLedger(mirrors) }
    }

    public var current: [CatalogueMirror] { value.withLock { $0 } }

    public func update(_ mirrors: [CatalogueMirror]) {
        value.withLock { $0 = mirrors }
        if namesHosts { Self.nameInLedger(mirrors) }
    }

    /// Names each mirror's hosts in the request ledger, so the session log
    /// and the health check say "the VizieR mirror at CfA", by one id.
    public static func nameInLedger(_ mirrors: [CatalogueMirror]) {
        for mirror in mirrors {
            // A cone goes to TAP's host, or to the interface's own.
            let asuHost = URL(string: mirror.asu ?? "")?.host?.lowercased()
            for host in Set([mirror.coneHost, asuHost].compactMap { $0 }) {
                RequestService.register(host: host, id: mirror.coneServiceID, name: "the VizieR mirror at \(mirror.name) (\(host))")
            }
            if let host = mirror.sesameHost, host != mirror.coneHost, host != asuHost {
                RequestService.register(host: host, id: mirror.sesameServiceID, name: "Sesame at \(mirror.name) (\(host))")
            }
        }
    }
}
