// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// VizieR's own cone search (ASU), as the CfA mirror answered it on
/// 2026-11-11 (plan 58): the fixtures are its answers, cut of their long
/// INFO preamble only where it says nothing to the reader.
final class VizierASUTests: XCTestCase {
    static let preamble = """
    #
    #   VizieR Astronomical Server vizier.cfa.harvard.edu
    #    Date: 2026-11-11T13:58:41 [V7.6.1]
    #   In case of problem, please report to:\tcds-question@unistra.fr
    #
    #
    #Coosys\tJ2000:\teq_FK5 J2000
    #INFO\tservice_protocol=ASU\t  IVOID of the protocol through which the data was retrieved
    #INFO\tpublisher=CDS\t  Data centre that produced the VOTable
    #INFO\t-c=279.234700+38.783700,rs=60.\t
    #Constraint -oc.form=d

    """

    static let header = """
    #RESOURCE=yCat_5050
    #Name: V/50
    #Title: Bright Star Catalogue, 5th Revised Ed. (Hoffleit+, 1991)
    #Coosys\tJ2000_2000.000:\teq_FK5 J2000
    #Table\tV_50_catalog:
    #Name: V/50/catalog
    #Title: The main part of the Catalogue
    #Column\tHR\t(I4)\t[1/9110]+ Harvard Revised Number = Bright Star Number\t[ucd=meta.id;meta.main]
    #Column\tName\t(a10)\tName, generally Bayer and/or Flamsteed name\t[ucd=meta.id]
    #Column\tRAJ2000\t(A10)\t?Hours RA, equinox J2000, epoch 2000.0 (1)\t[ucd=pos.eq.ra;meta.main]
    #Column\tDEJ2000\t(A9)\t?Sign Dec, equinox J2000, epoch 2000.0 (1)\t[ucd=pos.eq.dec;meta.main]
    #Column\te_Vmag\t(F4.2)\tMean error on Vmag, a column whose words say error\t[ucd=stat.error]

    """

    static let chosen = preamble + header + """
    HR\tName\tRAJ2000\tDEJ2000
     \t \t"h:m:s"\t"d:m:s"
    ----\t----------\t----------\t---------
    7001\t  3Alp Lyr\t18 36 56.3\t+38 47 01

    """

    static let all = preamble + header + """
    HR\tName\tHD\tADS\tVarID\tRAJ2000\tDEJ2000\tVmag\tB-V\tSpType\tNoteFlag
     \t \t \t \t \t"h:m:s"\t"d:m:s"\tmag\tmag\t \t
    ----\t----------\t------\t-----\t---------\t----------\t---------\t-----\t-----\t--------------------\t-
    7001\t  3Alp Lyr\t172167\t11510\tAlp Lyr  \t18 36 56.3\t+38 47 01\t 0.03\t 0.00\t  A0Va              \t*

    """

    static let missing = preamble.replacingOccurrences(of: "#Constraint -oc.form=d\n", with: "")
        + "#INFO\tError=Table or Catalog not found: V/99999/nothing\t\n"

    static let empty = preamble + header

    private func vega(columns: [String]? = ["HR", "Name"]) -> VizierASU.Cone {
        VizierASU.Cone(catalogue: "V/50/catalog", raDeg: 279.2347, decDeg: 38.7837, radiusDeg: 60 / 3600,
                       raColumn: "RAJ2000", decColumn: "DEJ2000", columns: columns, maxRec: 5)
    }

    func testTheRequestIsTheConeInDegrees() throws {
        let url = try XCTUnwrap(VizierASU.url(base: "https://vizier.cfa.harvard.edu/viz-bin", cone: vega()))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let value = { (name: String) in items.first { $0.name == name }?.value }
        XCTAssertEqual(url.path, "/viz-bin/asu-tsv")
        XCTAssertEqual(value("-source"), "V/50/catalog")
        XCTAssertEqual(value("-c"), "279.2347 +38.7837")
        XCTAssertEqual(value("-c.rs"), "60.0")
        XCTAssertEqual(value("-out"), "HR,Name,RAJ2000,DEJ2000", "the position columns, for the separation")
        XCTAssertEqual(value("-out.max"), "5")
        XCTAssertEqual(value("-sort"), "_r")
        let south = try XCTUnwrap(VizierASU.url(base: "https://x.org/viz-bin/", cone: VizierASU.Cone(
            catalogue: "c", raDeg: 1, decDeg: -5.5, radiusDeg: 0.01, raColumn: "RAJ2000", decColumn: "DEJ2000", columns: nil, maxRec: 1)))
        XCTAssertTrue(south.absoluteString.contains("-out.all"), "every column when none are named")
        XCTAssertTrue(south.absoluteString.contains("1.0%20-5.5"), south.absoluteString)
    }

    func testTheAnswerHasTAPsShape() throws {
        let table = try VizierASU.table(Self.chosen, cone: vega())
        XCTAssertEqual(table.headers, ["HR", "Name", "sep_arcsec"], "the columns asked for, and the separation")
        XCTAssertEqual(table.rows.count, 1)
        XCTAssertEqual(table.rows.first?.count, 3)
        XCTAssertEqual(table.rows[0][0], "7001")
        XCTAssertEqual(table.rows[0][1], "3Alp Lyr")
        let sep = try XCTUnwrap(Double(table.rows[0][2]))
        // 0.000117° of RA at cos 38.78° and 0.000089° of Dec: 0.327″ and 0.320″.
        XCTAssertEqual(sep, 0.459, accuracy: 0.01)
        XCTAssertLessThan(sep, 1, "Vega, at the centre")
    }

    /// A server that ends its lines in CRLF gives the same table (CfA ends
    /// them in LF; a proxy or another mirror may not).
    func testLinesEndedInCRLFReadTheSame() throws {
        let crlf = Self.chosen.replacingOccurrences(of: "\n", with: "\r\n")
        let table = try VizierASU.table(crlf, cone: vega())
        XCTAssertEqual(table.rows.count, 1, "the row after the dashes, not an empty line")
        XCTAssertEqual(table.rows.first?[1], "3Alp Lyr")
    }

    func testEveryColumnWhenNoneAreNamed() throws {
        let table = try VizierASU.table(Self.all, cone: vega(columns: nil))
        XCTAssertEqual(table.headers.first, "HR")
        XCTAssertEqual(table.headers.last, "sep_arcsec")
        XCTAssertTrue(table.headers.contains("SpType"))
        XCTAssertEqual(table.rows.first?[try XCTUnwrap(table.headers.firstIndex(of: "SpType"))], "A0Va")
    }

    func testAColumnThatSaysErrorIsNoError() throws {
        XCTAssertNoThrow(try VizierASU.table(Self.chosen, cone: vega()), "e_Vmag's words are not VizieR's error")
    }

    func testAMissingCatalogueIsSaidSo() {
        XCTAssertThrowsError(try VizierASU.table(Self.missing, cone: vega())) { error in
            XCTAssertEqual(error as? VizierASU.Refusal, .noSuchCatalogue("Table or Catalog not found: V/99999/nothing"))
        }
    }

    func testNothingInTheConeIsNoRows() throws {
        let table = try VizierASU.table(Self.empty, cone: vega())
        XCTAssertEqual(table.rows, [])
        XCTAssertEqual(table.headers, ["HR", "Name", "sep_arcsec"])
    }

    /// An answer of VizieR's preamble alone — no table named, no error — is
    /// not "nothing in the cone": the next mirror is asked.
    func testAnAnswerCutShortIsNotNothingFound() {
        XCTAssertThrowsError(try VizierASU.table(Self.preamble, cone: vega())) { error in
            XCTAssertEqual(error as? VizierASU.Refusal, .unreadable("the answer holds no table"))
        }
    }

    func testAnAnswerThatIsNoTableIsTheHostsTrouble() {
        XCTAssertThrowsError(try VizierASU.table("<html>Bad gateway</html>", cone: vega())) { error in
            XCTAssertEqual(error as? VizierASU.Refusal, .unreadable("the answer is not VizieR's"), "the next mirror is asked")
        }
    }

    func testRowsBeyondTheConeAreLeftOutAndTheNearestKept() throws {
        let rows = """
        HR\tName\tRAJ2000\tDEJ2000
         \t \t"h:m:s"\t"d:m:s"
        ----\t----------\t----------\t---------
        2\tFar\t18 36 59.0\t+38 47 01
        1\tNear\t18 36 56.3\t+38 47 01
        3\tOutside\t18 40 00.0\t+38 47 01

        """
        var cone = vega()
        let within = try VizierASU.table(Self.preamble + Self.header + rows, cone: cone)
        XCTAssertEqual(within.rows.map { $0[1] }, ["Near", "Far"], "nearest first, within the cone")
        cone.maxRec = 1
        let table = try VizierASU.table(Self.preamble + Self.header + rows, cone: cone)
        XCTAssertEqual(table.rows.map { $0[1] }, ["Near"], "up to maxRec")
    }

    /// Positions in decimal degrees, as `-oc.form=d` asks; VizieR's own `_` columns are not the catalogue's,
    /// and a line with too few values is no row.
    func testDecimalDegreesPrivateColumnsAndShortLines() throws {
        let rows = """
        _r\tName\tRAJ2000\tDEJ2000
         \t \tdeg\tdeg
        ----\t----------\t----------\t---------
        0.46\tNear\t279.234583\t38.783611
        0.50\tCut

        """
        let table = try VizierASU.table(Self.preamble + Self.header + rows, cone: vega(columns: nil))
        XCTAssertEqual(table.headers, ["Name", "RAJ2000", "DEJ2000", "sep_arcsec"])
        XCTAssertEqual(table.rows.map { $0.first }, ["Near"])
        XCTAssertEqual(try XCTUnwrap(table.rows.first?.last.flatMap(Double.init)), 0.459, accuracy: 0.01)
    }

    func testAPositionColumnAskedForIsAskedOnce() throws {
        let url = try XCTUnwrap(VizierASU.url(base: "https://x.org/viz-bin", cone: vega(columns: ["RAJ2000", "Name"])))
        let out = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "-out" }?.value
        XCTAssertEqual(out, "RAJ2000,Name,DEJ2000")
    }

    /// A refusal is the query's, not the mirror's: no other mirror is asked.
    func testAQueryVizierRefusesIsSaidSo() {
        let error = Self.preamble.replacingOccurrences(of: "#Constraint -oc.form=d\n", with: "") + "#INFO\tError=Too many columns\t\n"
        XCTAssertThrowsError(try VizierASU.table(error, cone: vega())) {
            XCTAssertEqual($0 as? VizierASU.Refusal, .refused("Too many columns"))
        }
        var cone = vega()
        cone.raColumn = "RA_ICRS"
        XCTAssertThrowsError(try VizierASU.table(Self.chosen, cone: cone), "no such position column") {
            guard case .refused(let why) = $0 as? VizierASU.Refusal else { return XCTFail("\($0)") }
            XCTAssertTrue(why.contains("RA_ICRS"), why)
        }
    }
}
