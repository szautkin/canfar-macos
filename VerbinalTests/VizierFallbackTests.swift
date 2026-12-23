// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal
@testable import VerbinalKit

/// Coverage for the VizieR multi-mirror failover. The 2026-05-15 QA
/// report documented that the single hardcoded host
/// `tap.cds.unistra.fr` was DNS-unresolvable for the duration of a
/// 12-hour user session, blocking the entire `vizier_cone_search`
/// workflow. The fix is a mirror chain, since plan 58 the person's — these tests
/// pin its defaults, the failover predicate, and the error
/// surface so future changes can't silently regress to "one host or
/// nothing."
final class VizierFallbackTests: XCTestCase {

    // MARK: - The mirrors (plan 58: the person's list, CDS first)

    /// CDS's TAPVizieR is asked first while it answers: the list's head,
    /// and the cone search's first turn with nothing known of any mirror.
    func testCDSIsAskedFirst() {
        let first = CatalogueMirror.defaults.first
        XCTAssertEqual(first?.coneHost, "tapvizier.cds.unistra.fr")
        XCTAssertEqual(first?.tapSyncURL?.contains("TAPVizieR"), true,
                       "primary must be TAPVizieR — tap.cds.unistra.fr/tap/sync is DNS-dead")
        let client = VizierClient(tap: TAPClient(), mirrors: { CatalogueMirror.defaults }, state: { _ in .unknown })
        XCTAssertEqual(client.order().map(\.id), ["cds-unistra", "cds-u-strasbg", "cfa", "idia"],
                       "NAOJ is off until it answers")
    }

    /// Only HTTPS: Apple platforms refuse plain HTTP, so China-VO's plain
    /// address is not offered (QA M8).
    func testOnlyHTTPSMirrors() {
        for mirror in CatalogueMirror.defaults {
            for url in [mirror.tap, mirror.asu, mirror.sesame].compactMap({ $0 }) {
                XCTAssertTrue(url.hasPrefix("https://"), url)
            }
        }
        XCTAssertEqual(CatalogueMirror.defaults.first?.availabilityURL,
                       "https://tapvizier.cds.unistra.fr/TAPVizieR/tap/availability")
    }

    /// The health check probes the mirrors cone searches use, and no others.
    func testTheHealthCheckProbesTheSameMirrors() {
        let client = VizierClient(tap: TAPClient(), mirrors: { CatalogueMirror.defaults }, state: { _ in .unknown })
        XCTAssertEqual(GetServiceHealthTool.vizierMirrors().map(\.host), client.order().compactMap(\.coneHost))
    }

    /// The mirror hostnames must be distinct — otherwise the
    /// "rotate to the next host" semantics degenerates.
    func testMirrorHostsAreDistinct() {
        let hosts = CatalogueMirror.defaults.compactMap(\.coneHost)
        XCTAssertEqual(Set(hosts).count, hosts.count, "mirrors must have distinct hostnames")
    }

    /// TAP's `/sync` is where a query is posted; a typo would surface as a
    /// runtime 404, well after budget was spent rotating to it.
    func testEverySyncURLEndsWithSync() {
        for sync in CatalogueMirror.defaults.compactMap(\.tapSyncURL) {
            XCTAssertTrue(sync.hasSuffix("/sync"), sync)
        }
    }

    // MARK: - Failover predicate

    /// DNS-level "host could not be found" is the exact failure
    /// mode the QA report observed — it MUST trigger fallover.
    func testURLErrorCannotFindHostIsFailoverWorthy() {
        let err = URLError(.cannotFindHost)
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(err))
    }

    /// "Cannot connect to host" (firewall, refused) is similarly
    /// host-specific.
    func testURLErrorCannotConnectIsFailoverWorthy() {
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(URLError(.cannotConnectToHost)))
    }

    /// Wall-clock timeout on a single host — give the next mirror a
    /// turn.
    func testURLErrorTimedOutIsFailoverWorthy() {
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(URLError(.timedOut)))
    }

    /// 5xx from the server means *this* host is sick — others may
    /// be fine. Failover.
    func testServerErrorIsFailoverWorthy() {
        let err = NetworkError.httpError(503, "service unavailable")
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(err))
    }

    /// 502 (bad gateway) — load balancer can't talk to its
    /// upstream. Same host-specific shape.
    func testBadGatewayIsFailoverWorthy() {
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(NetworkError.httpError(502, "bad gateway")))
    }

    /// 400 (bad request) means the ADQL or catalogue id is wrong.
    /// Every mirror will give the same answer; trying further
    /// hosts just burns budget. Must NOT trigger failover.
    func testBadRequestIsNotFailoverWorthy() {
        XCTAssertFalse(TAPClient.isHostFailoverWorthy(NetworkError.httpError(400, "bad ADQL")))
    }

    /// 404 (catalogue not found) — same logic as 400. The mirror
    /// is fine; the user's request is the problem.
    func testCatalogueNotFoundIsNotFailoverWorthy() {
        XCTAssertFalse(TAPClient.isHostFailoverWorthy(NetworkError.httpError(404, "no such catalogue")))
    }

    /// 401 is auth — VizieR mirrors don't require auth, so this
    /// would be a server config issue, not a host-rotation case.
    func testUnauthorizedIsNotFailoverWorthy() {
        XCTAssertFalse(TAPClient.isHostFailoverWorthy(NetworkError.httpError(401, "unauthorized")))
    }

    /// SearchError messages from `tapQueryAt` wrap the underlying
    /// transport reason as text. The predicate must recognise
    /// transport markers so failover still works when the error
    /// has been re-typed.
    func testSearchErrorWithDNSMarkerIsFailoverWorthy() {
        let err = SearchError.networkError("A server with the specified hostname could not be found.")
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(err))
    }

    func testSearchErrorWithConnectMarkerIsFailoverWorthy() {
        let err = SearchError.networkError("Could not connect to the server.")
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(err))
    }

    func testSearchErrorWithTimeoutMarkerIsFailoverWorthy() {
        let err = SearchError.networkError("The request timed out.")
        XCTAssertTrue(TAPClient.isHostFailoverWorthy(err))
    }

    /// A SearchError wrapping a 4xx (no transport marker) must
    /// NOT trigger failover — the body would be the same on every
    /// mirror.
    func testSearchErrorWithoutTransportMarkerIsNotFailoverWorthy() {
        let err = SearchError.networkError("TAP query failed (HTTP 400): syntax error near 'FORM'")
        XCTAssertFalse(TAPClient.isHostFailoverWorthy(err))
    }

    /// Generic errors with no recognisable shape: assume the safe
    /// "don't rotate" default. Over-rotating wastes budget; under-
    /// rotating just surfaces the original error.
    func testGenericErrorIsNotFailoverWorthy() {
        struct GenericError: Error {}
        XCTAssertFalse(TAPClient.isHostFailoverWorthy(GenericError()))
    }
    /// A search that was stopped asks no other host.
    func testCancelledRequestsAreNotFailoverWorthy() {
        XCTAssertFalse(TAPClient.isHostFailoverWorthy(URLError(.cancelled)))
        XCTAssertFalse(TAPClient.isHostFailoverWorthy(URLError(.badURL)))
    }

    func testACancelledRequestAsksNoOtherMirror() async {
        let asked = Locked(0)
        MockURLProtocol.requestHandler = { _ in
            asked.increment()
            throw URLError(.cancelled)
        }
        defer { MockURLProtocol.requestHandler = nil }
        var client = VizierClient(tap: TAPClient(session: MockURLProtocol.mockSession()),
                                  mirrors: { CatalogueMirror.defaults }, state: { _ in .unknown })
        client.session = MockURLProtocol.mockSession()
        do {
            _ = try await client.cone(.init(catalogue: "V/50/catalog", raDeg: 1, decDeg: 2, radiusDeg: 0.1,
                                            raColumn: "RAJ2000", decColumn: "DEJ2000", columns: nil, maxRec: 5))
            XCTFail("nothing answered")
        } catch {}
        XCTAssertEqual(asked.value, 1)
    }
}
