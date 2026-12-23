// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The cone search from whichever mirror answers (plan 58), against stubbed
/// hosts: CDS down, as in its incident of 2026-11-11, and CfA answering with
/// the very text it gave that day.
final class VizierClientTests: XCTestCase {
    private static let vega = """
    #
    #   VizieR Astronomical Server vizier.cfa.harvard.edu
    #INFO\tservice_protocol=ASU\t  IVOID of the protocol through which the data was retrieved
    #INFO\t-c=279.234700+38.783700,rs=60.\t

    #RESOURCE=yCat_5050
    #Table\tV_50_catalog:
    #Column\tHR\t(I4)\t[1/9110]+ Harvard Revised Number = Bright Star Number\t[ucd=meta.id;meta.main]
    HR\tName\tRAJ2000\tDEJ2000
     \t \t"h:m:s"\t"d:m:s"
    ----\t----------\t----------\t---------
    7001\t  3Alp Lyr\t18 36 56.3\t+38 47 01

    """

    private static let missing = """
    #
    #   VizieR Astronomical Server vizier.idia.ac.za
    #INFO\tError=Table or Catalog not found: V/50/catalog\t

    """

    private let cone = VizierASU.Cone(catalogue: "V/50/catalog", raDeg: 279.2347, decDeg: 38.7837, radiusDeg: 60.0 / 3600,
                                      raColumn: "RAJ2000", decColumn: "DEJ2000", columns: ["HR", "Name"], maxRec: 5)

    private final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var _hosts: [String] = []
        var hosts: [String] { lock.withLock { _hosts } }
        func add(_ host: String) { lock.withLock { _hosts.append(host) } }
    }

    private func client(_ mirrors: [CatalogueMirror], state: @escaping @Sendable (CatalogueMirror) -> MirrorState = { _ in .unknown })
        -> VizierClient {
        var client = VizierClient(tap: TAPClient(session: MockURLProtocol.mockSession()), mirrors: { mirrors }, state: state)
        client.session = MockURLProtocol.mockSession()
        return client
    }

    private func answer(_ request: URLRequest, _ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testWhenCDSDoesNotAnswerAMirrorDoesAndSaysSo() async throws {
        let asked = Asked()
        MockURLProtocol.requestHandler = { [self] request in
            let host = request.url?.host ?? ""
            asked.add(host)
            if host.contains("unistra") || host.contains("u-strasbg") { throw URLError(.timedOut) }
            return answer(request, 200, Self.vega)
        }
        let result = try await client(CatalogueMirror.defaults).cone(cone)
        XCTAssertEqual(result.servedBy, "CfA (vizier.cfa.harvard.edu)")
        XCTAssertEqual(result.tried.count, 2, "the two CDS addresses were passed over: \(result.tried)")
        XCTAssertEqual(result.headers, ["HR", "Name", "sep_arcsec"])
        XCTAssertEqual(result.rows.first?.prefix(2), ["7001", "3Alp Lyr"])
        XCTAssertEqual(asked.hosts, ["tapvizier.cds.unistra.fr", "tapvizier.u-strasbg.fr", "vizier.cfa.harvard.edu"])
    }

    func testAMirrorFailingLatelyIsAskedLast() async throws {
        let asked = Asked()
        MockURLProtocol.requestHandler = { [self] request in
            asked.add(request.url?.host ?? "")
            return answer(request, 200, Self.vega)
        }
        let cfa = try CatalogueMirror.builtIn("cfa"), idia = try CatalogueMirror.builtIn("idia")
        let failing: @Sendable (CatalogueMirror) -> MirrorState = { $0.id == "cfa" ? .failing(since: .distantPast) : .unknown }
        let result = try await client([cfa, idia], state: failing).cone(cone)
        XCTAssertEqual(result.servedBy, "IDIA (vizier.idia.ac.za)")
        XCTAssertEqual(asked.hosts, ["vizier.idia.ac.za"], "the failing one was not needed")
    }

    func testAQueryCDSRefusesIsNotAskedElsewhere() async {
        let asked = Asked()
        MockURLProtocol.requestHandler = { [self] request in
            asked.add(request.url?.host ?? "")
            return answer(request, 400, #"<INFO name="QUERY_STATUS" value="ERROR">Incorrect ADQL query</INFO>"#)
        }
        do {
            _ = try await client(CatalogueMirror.defaults).cone(cone)
            XCTFail("refused")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("refused the query"), error.localizedDescription)
            XCTAssertEqual(asked.hosts, ["tapvizier.cds.unistra.fr"], "every mirror would say the same")
        }
    }

    func testAMirrorWithoutTheCatalogueHandsOn() async throws {
        MockURLProtocol.requestHandler = { [self] request in
            request.url?.host == "vizier.idia.ac.za" ? answer(request, 200, Self.missing) : answer(request, 200, Self.vega)
        }
        let idia = try CatalogueMirror.builtIn("idia"), cfa = try CatalogueMirror.builtIn("cfa")
        let result = try await client([idia, cfa]).cone(cone)
        XCTAssertEqual(result.servedBy, "CfA (vizier.cfa.harvard.edu)")
        XCTAssertTrue(result.tried.first?.contains("not found") == true, "\(result.tried)")
    }

    func testAMirrorWhoseInterfaceIsGoneHandsOn() async throws {
        MockURLProtocol.requestHandler = { [self] request in
            request.url?.host == "vizier.cds.unistra.fr" ? answer(request, 404, "Not Found") : answer(request, 200, Self.vega)
        }
        let cdsASU = CatalogueMirror(id: "cds-asu", name: "CDS", place: "", asu: "https://vizier.cds.unistra.fr/viz-bin")
        let result = try await client([cdsASU, try CatalogueMirror.builtIn("cfa")]).cone(cone)
        XCTAssertEqual(result.servedBy, "CfA (vizier.cfa.harvard.edu)")
        XCTAssertTrue(result.tried.first?.contains("HTTP 404") == true, "\(result.tried)")
    }

    func testNoMirrorAnsweringSaysWhereToLook() async throws {
        MockURLProtocol.requestHandler = { _ in throw URLError(.cannotConnectToHost) }
        do {
            _ = try await client([try CatalogueMirror.builtIn("cfa"), try CatalogueMirror.builtIn("idia")]).cone(cone)
            XCTFail("no answer")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("No VizieR mirror answered"), message)
            XCTAssertTrue(message.contains("CfA") && message.contains("IDIA"), message)
            XCTAssertTrue(message.contains("Settings ▸ Endpoints ▸ Catalogues"), message)
        }
    }

    func testNoMirrorSwitchedOnIsSaid() async throws {
        var off = try CatalogueMirror.builtIn("cfa")
        off.enabled = false
        do {
            _ = try await client([off]).cone(cone)
            XCTFail("none on")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("No VizieR mirror is switched on"), error.localizedDescription)
        }
    }
}
