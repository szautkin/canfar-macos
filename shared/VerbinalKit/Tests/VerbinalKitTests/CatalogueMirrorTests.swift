// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// The mirrors of VizieR and Sesame, and the order they are asked in (plan 58).
final class CatalogueMirrorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func mirror(_ id: String) throws -> CatalogueMirror {
        try XCTUnwrap(CatalogueMirror.defaults.first { $0.id == id }, id)
    }

    func testTheDefaultsAreThePersonsOrderOverHTTPS() {
        let ids = CatalogueMirror.defaults.map(\.id)
        XCTAssertEqual(ids.prefix(4), ["cds-unistra", "cds-u-strasbg", "cfa", "idia"], "CfA and IDIA after CDS, the person's order")
        for mirror in CatalogueMirror.defaults {
            for url in [mirror.tap, mirror.asu, mirror.sesame].compactMap({ $0 }) {
                XCTAssertTrue(url.hasPrefix("https://"), url)
            }
            XCTAssertTrue(mirror.builtIn)
        }
        XCTAssertEqual(CatalogueMirror.defaults.first { $0.id == "naoj" }?.enabled, false, "NAOJ did not answer: off until it does")
    }

    func testAddressesAreBuiltFromTheBase() throws {
        let cds = try mirror("cds-unistra")
        XCTAssertEqual(cds.tapSyncURL, "https://tapvizier.cds.unistra.fr/TAPVizieR/tap/sync")
        XCTAssertEqual(cds.availabilityURL, "https://tapvizier.cds.unistra.fr/TAPVizieR/tap/availability")
        XCTAssertEqual(cds.coneHost, "tapvizier.cds.unistra.fr")
        let cfa = try mirror("cfa")
        XCTAssertNil(cfa.tapSyncURL)
        XCTAssertEqual(cfa.availabilityURL, "https://vizier.cfa.harvard.edu/viz-bin", "no TAP: its interface is the page")
        XCTAssertEqual(cfa.coneHost, "vizier.cfa.harvard.edu")
        XCTAssertEqual(cfa.coneServiceID, "vizier-cfa")
    }

    func testAPlainHTTPMirrorIsNotUsable() {
        let plain = CatalogueMirror(id: "x", name: "X", place: "", asu: "http://vizier.example.org/viz-bin")
        XCTAssertFalse(plain.isUsable)
        XCTAssertEqual(MirrorOrder.order([plain], state: { _ in .unknown }), [])
    }

    func testAnsweringGoesFirstFailingLastAndTheRestKeepTheirOrder() {
        let m = ["a", "b", "c", "d"].map { CatalogueMirror(id: $0, name: $0, place: "", asu: "https://\($0).example.org/viz-bin") }
        let states: [String: MirrorState] = ["a": .failing(since: t0), "b": .unknown, "c": .answering(since: t0), "d": .unknown]
        XCTAssertEqual(MirrorOrder.order(m, state: { states[$0.id]! }).map(\.id), ["c", "b", "d", "a"])
    }

    func testAmongFailingOnesTheOldestFailureComesFirst() {
        let m = ["a", "b"].map { CatalogueMirror(id: $0, name: $0, place: "", asu: "https://\($0).example.org/viz-bin") }
        let states: [String: MirrorState] = ["a": .failing(since: t0.addingTimeInterval(60)), "b": .failing(since: t0)]
        XCTAssertEqual(MirrorOrder.order(m, state: { states[$0.id]! }).map(\.id), ["b", "a"])
    }

    func testSwitchedOffIsNeverAsked() {
        var off = CatalogueMirror(id: "a", name: "a", place: "", asu: "https://a.example.org/viz-bin")
        off.enabled = false
        XCTAssertEqual(MirrorOrder.order([off], state: { _ in .answering(since: self.t0) }), [])
    }

    func testTheStateComesFromTheLedger() {
        let service = RequestService(id: "vizier-cfa", name: "CfA", host: "vizier.cfa.harvard.edu")
        XCTAssertEqual(MirrorState(nil), .unknown)
        let answered = RequestLedger.ServiceStats(service: service, calls: 2, failures: 0, medianSeconds: 0.5,
                                                  lastFailure: nil, lastAnswer: t0, isFailing: false)
        XCTAssertEqual(MirrorState(answered), .answering(since: t0))
        let failing = RequestLedger.ServiceStats(service: service, calls: 3, failures: 3, medianSeconds: 45,
                                                 lastFailure: nil, lastAnswer: nil, isFailing: true)
        XCTAssertEqual(MirrorState(failing), .failing(since: .distantPast))
    }

    /// Live, 2026-11-11: CDS timed out once and read "Not asked lately", and
    /// the next search waited for it again. Its last outcome is what counts.
    func testOneFailureWithNoAnswerSinceIsFailing() {
        let service = RequestService(id: "vizier-cds-unistra", name: "CDS", host: "tapvizier.cds.unistra.fr")
        let timedOut = RequestLedger.Record(id: 1, service: service, started: t0, timeout: 15, startedBy: .assistant,
                                            cause: Cause(why: nil, session: nil, call: nil))
        let once = RequestLedger.ServiceStats(service: service, calls: 1, failures: 1, medianSeconds: 15,
                                              lastFailure: timedOut, lastAnswer: nil, isFailing: false)
        XCTAssertEqual(MirrorState(once), .failing(since: t0))
        let answeredLater = RequestLedger.ServiceStats(service: service, calls: 2, failures: 1, medianSeconds: 8,
                                                       lastFailure: timedOut, lastAnswer: t0.addingTimeInterval(60), isFailing: false)
        XCTAssertEqual(MirrorState(answeredLater), .answering(since: t0.addingTimeInterval(60)))
        let failedLater = RequestLedger.ServiceStats(service: service, calls: 2, failures: 1, medianSeconds: 8,
                                                     lastFailure: timedOut, lastAnswer: t0.addingTimeInterval(-60), isFailing: false)
        XCTAssertEqual(MirrorState(failedLater), .failing(since: t0))
    }

    func testTheListRoundTrips() throws {
        let data = try JSONEncoder().encode(CatalogueMirror.defaults)
        XCTAssertEqual(try JSONDecoder().decode([CatalogueMirror].self, from: data), CatalogueMirror.defaults)
    }

    func testSeparationIsTheGreatCircle() {
        XCTAssertEqual(VizierASU.separationArcsec(10, 0, 10, 1), 3600, accuracy: 1e-6)
        XCTAssertEqual(VizierASU.separationArcsec(0, 60, 1, 60), 1800, accuracy: 0.1, "a degree of RA at 60° is half a degree")
        XCTAssertEqual(VizierASU.separationArcsec(359.999, 0, 0.001, 0), 7.2, accuracy: 1e-6, "across 0h")
    }

    func testWhatThePersonSavedStaysAndWhatShippedSinceAppears() throws {
        XCTAssertEqual(CatalogueMirror.merged(saved: nil), CatalogueMirror.defaults)
        var cfa = try mirror("cfa")
        cfa.enabled = false
        let mine = CatalogueMirror(id: "mine", name: "Mine", place: "", asu: "https://vizier.example.org/viz-bin")
        let merged = CatalogueMirror.merged(saved: [cfa, mine])
        XCTAssertEqual(merged.prefix(2).map(\.id), ["cfa", "mine"], "the person's order first")
        XCTAssertEqual(merged.first?.enabled, false, "their switch kept")
        XCTAssertEqual(Set(merged.map(\.id)), Set(CatalogueMirror.defaults.map(\.id) + ["mine"]), "the rest appear")
    }

    func testTheLiveListIsWhatWasLastSet() throws {
        let live = LiveMirrors()
        XCTAssertEqual(live.current, CatalogueMirror.defaults)
        live.update([try mirror("cfa")])
        XCTAssertEqual(live.current.map(\.id), ["cfa"])
    }
}
