// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// VizieR's cone search from whichever mirror answers (plan 58): the person's
/// list (Settings ▸ Endpoints ▸ Catalogues), in their order, answering
/// mirrors before unknown ones before failing ones. TAP where a mirror offers
/// it, VizieR's own interface (ASU) where it does not; the answer has one
/// shape either way, and says which mirror gave it.
struct VizierClient: Sendable {
    /// The cone, nearest first, `sep_arcsec` last.
    struct Answer: Sendable {
        let headers: [String]
        let rows: [[String]]
        /// The mirror that answered: "CfA (vizier.cfa.harvard.edu)".
        let servedBy: String
        /// Each mirror asked before it, and why it was passed over.
        let tried: [String]
    }

    /// While other mirrors remain, each gets this long (D2); the last gets
    /// the whole standard wait.
    static let quickWait: TimeInterval = 15

    let tap: TAPClient
    /// The person's list as it is now.
    let mirrors: @Sendable () -> [CatalogueMirror]
    /// How each has been answering, from the request ledger.
    var state: @Sendable (CatalogueMirror) -> MirrorState = { VizierClient.ledgerState($0) }
    var session: URLSession = TAPClient.boundedSession

    static func ledgerState(_ mirror: CatalogueMirror,
                            in stats: [RequestLedger.ServiceStats] = RequestLedger.shared.stats()) -> MirrorState {
        MirrorState(stats.first { $0.service.id == mirror.coneServiceID })
    }

    /// The mirrors a cone search asks, in turn.
    func order() -> [CatalogueMirror] {
        MirrorOrder.order(mirrors().filter { $0.tapSyncURL != nil || $0.asu != nil }, state: state)
    }

    func cone(_ cone: VizierASU.Cone) async throws -> Answer {
        let turn = order()
        guard !turn.isEmpty else {
            throw SearchError.networkError("No VizieR mirror is switched on: Settings ▸ Endpoints ▸ Catalogues lists them.")
        }
        var tried: [String] = []
        for (index, mirror) in turn.enumerated() {
            let last = index == turn.count - 1
            let wait = last ? RequestTimeout.standard : Self.quickWait
            let label = "\(mirror.name) (\(mirror.coneHost ?? "?"))"
            do {
                let (headers, rows) = try await ask(mirror, cone, wait: wait)
                return Answer(headers: headers, rows: rows, servedBy: label, tried: tried)
            } catch let unavailable as MirrorUnavailable {
                tried.append("\(label): \(unavailable.why)")
            } catch let refusal as VizierASU.Refusal {
                switch refusal {
                case .noSuchCatalogue(let why) where !mirror.id.hasPrefix("cds"):
                    // Large catalogues are not on every mirror (D5); CDS has them all.
                    tried.append("\(label): \(why)")
                case .unreadable(let why):
                    tried.append("\(label): \(why)")
                default:
                    throw SearchError.networkError("\(label) refused the query: \(refusal.localizedDescription)")
                }
            } catch {
                // Stopped: no other mirror is asked, and no mirror refused.
                if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { throw error }
                guard TAPClient.isHostFailoverWorthy(error) else {
                    let reason = error.localizedDescription
                    let missing = [cone.raColumn, cone.decColumn].filter { reason.contains("\"\($0)\"") }
                    let hint = missing.isEmpty ? "" : "\(cone.catalogue) has no \(missing.joined(separator: " or ")) column: pass raColumn and decColumn (TAP_SCHEMA lists its columns), or it holds no positions. "
                    throw SearchError.networkError("\(hint)\(label) refused the query: \(reason)")
                }
                tried.append("\(label): \(error.localizedDescription)")
            }
        }
        throw SearchError.networkError(
            "No VizieR mirror answered — \(tried.joined(separator: "; ")). Try again later; Settings ▸ Endpoints ▸ Catalogues lists the mirrors, and you can add one.")
    }

    // MARK: - Check Now

    /// One mirror's check: a known cone through the very path a search takes.
    struct Check: Sendable, Equatable {
        let id: String
        let name: String
        let answered: Bool
        let seconds: Double?
        /// What went wrong, in the service's words; nil when Vega came back.
        let problem: String?
    }

    /// Settings ▸ Endpoints ▸ Catalogues ▸ Check Now, and check_catalogue_mirrors:
    /// Vega in the Bright Star Catalogue from each mirror switched on, at once.
    static func check(_ mirrors: [CatalogueMirror], tap: TAPClient = TAPClient(),
                      session: URLSession = TAPClient.boundedSession) async -> [Check] {
        let asked = mirrors.filter { $0.enabled && ($0.tapSyncURL != nil || $0.asu != nil) }
        let vega = VizierASU.Cone(catalogue: "V/50/catalog", raDeg: 279.2347, decDeg: 38.7837, radiusDeg: 60.0 / 3600,
                                  raColumn: "RAJ2000", decColumn: "DEJ2000", columns: ["HR", "Name"], maxRec: 5)
        let found = await withTaskGroup(of: Check.self) { group in
            for mirror in asked {
                group.addTask {
                    var client = VizierClient(tap: tap, mirrors: { [mirror] })
                    client.session = session
                    let start = ContinuousClock.now
                    do {
                        let answer = try await client.cone(vega)
                        let seconds = (ContinuousClock.now - start) / .seconds(1)
                        return Check(id: mirror.id, name: mirror.name, answered: !answer.rows.isEmpty, seconds: seconds,
                                     problem: answer.rows.isEmpty ? "answered, but without Vega" : nil)
                    } catch {
                        return Check(id: mirror.id, name: mirror.name, answered: false, seconds: nil,
                                     problem: error.localizedDescription)
                    }
                }
            }
            var all: [Check] = []
            for await check in group { all.append(check) }
            return all
        }
        // In the person's order, as the list shows them.
        return asked.compactMap { mirror in found.first { $0.id == mirror.id } }
    }

    /// A mirror whose cone search is not there, or not working: the next is asked.
    struct MirrorUnavailable: Error, LocalizedError {
        let why: String
        var errorDescription: String? { why }
    }

    private func ask(_ mirror: CatalogueMirror, _ cone: VizierASU.Cone, wait: TimeInterval) async throws -> (headers: [String], rows: [[String]]) {
        if let sync = mirror.tapSyncURL {
            let adql = TAPClient.vizierConeADQL(catalogue: cone.catalogue, raDeg: cone.raDeg, decDeg: cone.decDeg,
                                                radiusDeg: cone.radiusDeg, raColumn: cone.raColumn, decColumn: cone.decColumn,
                                                columns: cone.columns)
            let csv = try await tap.tapQueryAt(endpoint: sync, adql: adql, maxRec: cone.maxRec, timeout: wait)
            return CSVParser.parse(csv)
        }
        guard let base = mirror.asu, let url = VizierASU.url(base: base, cone: cone) else {
            throw VizierASU.Refusal.unreadable("no address for its cone search")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = wait
        let (data, response) = try await session.recordedData(for: request, anonymous: true)
        guard let http = response as? HTTPURLResponse else { throw NetworkError.invalidResponse }
        guard http.statusCode == 200 else {
            // Its interface not there, or the host in trouble: the next mirror may answer.
            throw MirrorUnavailable(why: "its cone search answered HTTP \(http.statusCode)")
        }
        return try VizierASU.table(String(decoding: data, as: UTF8.self), cone: cone)
    }
}
