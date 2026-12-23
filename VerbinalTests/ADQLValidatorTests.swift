// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
import VerbinalKit
@testable import Verbinal

final class ADQLValidatorTests: XCTestCase {

    /// A CADC-shaped slice of TAP_SCHEMA.
    private let schema: TapSchema = {
        func col(_ n: String) -> TapSchema.Column { .init(name: n, datatype: "char", description: "", unit: "", ucd: "") }
        return TapSchema(
            tables: [
                .init(name: "caom2.Observation", description: "", columns: ["obsID", "observationID", "collection"].map(col)),
                .init(name: "caom2.Plane", description: "", columns: ["obsID", "planeID", "calibrationLevel"].map(col)),
            ],
            keys: [])
    }()

    /// The columns of CADC's two tables the search form reads and filters on,
    /// written down: a name misspelled in the builder is not one of them. A
    /// column the form starts to use is added here once CADC is seen to have it.
    private static let cadcColumns: TapSchema = {
        func table(_ name: String, _ columns: String) -> TapSchema.Table {
            .init(name: name, description: "", columns: columns.split(whereSeparator: \.isWhitespace).map {
                .init(name: String($0), datatype: "char", description: "", unit: "", ucd: "")
            })
        }
        return TapSchema(tables: [
            table("caom2.Observation", """
                obsID observationID observationURI collection sequenceNumber target_name target_type target_standard
                target_keywords target_moving instrument_name instrument_keywords type intent algorithm_name
                proposal_id proposal_pi proposal_title proposal_keywords proposal_project requirements_flag
                """),
            table("caom2.Plane", """
                obsID publisherID productID position_bounds position_sampleSize position_resolution time_bounds_lower
                time_bounds_upper time_bounds_width time_bounds_samples time_exposure energy_bandpassName
                energy_bounds_lower energy_bounds_upper energy_bounds_width energy_sampleSize energy_resolvingPower
                energy_restwav energy_emBand energy_transition_species energy_transition_transition calibrationLevel
                dataRelease dataProductType quality_flag provenance_name provenance_version provenance_project
                provenance_runID provenance_lastExecuted
                """),
        ], keys: [])
    }()

    private func problems(_ adql: String, schema: TapSchema? = nil) -> [ADQLProblem] {
        ADQLValidator.problems(in: adql, schema: schema ?? self.schema)
    }

    func testAGoodJoinWithAliasesHasNoProblems() {
        XCTAssertEqual(problems("SELECT TOP 10 o.observationID FROM caom2.Observation AS o JOIN caom2.Plane AS p ON p.obsID = o.obsID WHERE p.calibrationLevel = 2"), [])
    }

    /// CADC: "Column [obsID] is ambiguous".
    func testABareTableQualifierOnASharedColumnIsAmbiguous() throws {
        let adql = "SELECT Observation.observationID FROM caom2.Observation JOIN caom2.Plane ON Plane.obsID = Observation.obsID"
        let found = problems(adql)
        XCTAssertEqual(found.count, 2)
        let first = try XCTUnwrap(found.first)
        XCTAssertEqual(first.text(in: adql), "Plane.obsID")
        XCTAssertEqual(first.fix, "caom2.Plane.obsID")
        // A column only one table has may be qualified by the bare name.
        XCTAssertFalse(found.contains { $0.text(in: adql) == "Observation.observationID" })
    }

    func testAnUnknownColumnSuggestsTheOneThatExists() throws {
        let adql = "SELECT p.calibrationlev FROM caom2.Plane AS p"
        let problem = try XCTUnwrap(problems(adql).first)
        XCTAssertEqual(problem.message, "caom2.Plane has no column \"calibrationlev\"")
        XCTAssertEqual(problem.fix, "p.calibrationLevel")
    }

    func testAnUnknownTableSuggestsItsQualifiedName() throws {
        let problem = try XCTUnwrap(problems("SELECT * FROM Plane").first)
        XCTAssertEqual(problem.message, "no table \"Plane\" in this service")
        XCTAssertEqual(problem.fix, "caom2.Plane")
    }

    /// No `adql`: the editor's text is checked, as the editor checks it. A form's
    /// query of 2885 characters was not sent back to be checked (QA 76 S8).
    func testTheToolChecksTheEditorWhenGivenNoQuery() async throws {
        final class Editor: @unchecked Sendable { var text = "SELECT * FROM caom2.Plane LIMIT 5" }
        let editor = Editor()
        let schema = self.schema
        let tool = ValidateADQLQueryTool(schema: { schema }, editorText: { editor.text })
        let ctx = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        guard case .data(let body) = await tool.invoke(arguments: Data("{}".utf8), context: ctx) else { return XCTFail("data") }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["editor"] as? Bool, true)
        XCTAssertEqual(json["valid"] as? Bool, false)
        let first = try XCTUnwrap((json["problems"] as? [[String: Any]])?.first)
        XCTAssertEqual(first["text"] as? String, "LIMIT 5")

        guard case .data(let given) = await tool.invoke(arguments: Data(#"{"adql":"SELECT TOP 5 * FROM caom2.Plane"}"#.utf8), context: ctx)
        else { return XCTFail("data") }
        let read = try XCTUnwrap(JSONSerialization.jsonObject(with: given) as? [String: Any])
        XCTAssertNil(read["editor"], "a query given is that query")
        XCTAssertEqual(read["valid"] as? Bool, true)

        editor.text = "  "
        guard case .failed(let why) = await tool.invoke(arguments: Data("{}".utf8), context: ctx) else { return XCTFail("refused") }
        XCTAssertTrue("\(why)".contains("the ADQL editor is empty"), "\(why)")
    }

    func testLimitIsFlaggedEvenWithoutASchema() throws {
        let adql = "SELECT * FROM caom2.Plane LIMIT 5"
        let problem = try XCTUnwrap(ADQLValidator.problems(in: adql, schema: nil).first)
        XCTAssertEqual(problem.text(in: adql), "LIMIT 5")
        XCTAssertEqual(problem.fix, "SELECT TOP 5")
    }

    /// Literals and comments are not code.
    func testLiteralsAndCommentsAreIgnored() {
        XCTAssertEqual(problems("SELECT o.obsID FROM caom2.Observation AS o WHERE o.collection = 'p.nothing LIMIT 3' -- p.nope"), [])
    }

    /// Anything it cannot resolve is left alone.
    func testSubqueriesAndFunctionsAreNotGuessedAt() {
        XCTAssertEqual(problems("SELECT t.x FROM (SELECT obsID AS x FROM caom2.Plane) AS t"), [])
        XCTAssertEqual(problems("SELECT COUNT(*) FROM caom2.Plane"), [])
    }

    func testNoSchemaMeansOnlyDialectRules() {
        XCTAssertEqual(ADQLValidator.problems(in: "SELECT q.x FROM nowhere.T AS q", schema: nil), [])
    }

    // MARK: - Schema assembly

    func testSchemaIsReadByFieldNameInAnyOrderOrCase() {
        let schema = TapSchema.build(
            tables: (headers: ["description", "TABLE_NAME"], rows: [["Planes", "caom2.Plane"]]),
            columns: (headers: ["column_name", "table_name", "unit", "datatype"], rows: [["obsID", "caom2.Plane", "", "char"],
                                                                                         ["x", "orphan.T", "deg", "double"]]),
            keys: (headers: [], rows: []))
        XCTAssertEqual(schema.table("CAOM2.PLANE")?.description, "Planes")
        XCTAssertEqual(schema.table("caom2.Plane")?.columns.map(\.name), ["obsID"])
        XCTAssertEqual(schema.table("orphan.T")?.column("X")?.unit, "deg", "a column of an unlisted table is kept")
    }

    @MainActor
    func testTheSchemaIsFetchedOnceAndCachedForAnHour() async throws {
        let calls = Locked(0)
        let clock = Locked(Date(timeIntervalSince1970: 0))
        let service = TapSchemaService(
            query: { adql, _ in
                calls.increment()
                return adql.contains("TAP_SCHEMA.tables")
                    ? (headers: ["table_name", "description"], rows: [["caom2.Plane", ""]])
                    : (headers: [], rows: [])
            },
            now: { clock.value })
        XCTAssertNil(service.cached)
        _ = try await service.schema()
        let perFetch = calls.value
        _ = try await service.schema()
        XCTAssertEqual(calls.value, perFetch, "served from the cache")

        clock.set(Date(timeIntervalSince1970: 3599))
        XCTAssertNotNil(service.cached)
        clock.set(Date(timeIntervalSince1970: 3601))
        XCTAssertNil(service.cached, "an hour old is stale")
        _ = try await service.schema()
        XCTAssertEqual(calls.value, 2 * perFetch, "fetched again")
    }

    // MARK: - A bare column two joined tables share (plan 15 R2, QA M16)

    func testABareSharedColumnInAJoinIsAmbiguous() throws {
        let adql = "SELECT TOP 5 obsID FROM caom2.Plane AS p JOIN caom2.Observation AS o ON p.obsID = o.obsID"
        let found = problems(adql)
        let problem = try XCTUnwrap(found.first)
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(problem.text(in: adql), "obsID")
        XCTAssertEqual(problem.kind, .ambiguous(reference: "obsID", column: "obsID", tables: ["caom2.Plane", "caom2.Observation"]))
    }

    // MARK: - A bare column no table has (plan 39, QA 2026-10-15 4.7)

    func testABareColumnTheTableDoesNotHaveIsUnknown() throws {
        let adql = "SELECT TOP 5 calibrationlev FROM caom2.Plane"
        let problem = try XCTUnwrap(problems(adql).first)
        XCTAssertEqual(problems(adql).count, 1)
        XCTAssertEqual(problem.text(in: adql), "calibrationlev")
        XCTAssertEqual(problem.message, "caom2.Plane has no column \"calibrationlev\"")
        XCTAssertEqual(problem.fix, "calibrationLevel")
    }

    func testABareColumnNoTableHasIsUnknownInWhereAndInAJoin() {
        XCTAssertEqual(problems("SELECT planeID FROM caom2.Plane AS p WHERE nosuch > 1").map(\.message),
                       ["caom2.Plane has no column \"nosuch\""])
        XCTAssertEqual(problems("SELECT TOP 5 nosuch FROM caom2.Plane AS p JOIN caom2.Observation AS o ON p.obsID = o.obsID").map(\.message),
                       ["no table here has a column \"nosuch\""])
    }

    /// A table whose columns are not listed cannot say what it lacks.
    func testATableWithoutItsColumnsIsNotJudged() {
        let bare = TapSchema(tables: [.init(name: "ivoa.ObsCore", description: "", columns: [])], keys: [])
        XCTAssertEqual(problems("SELECT s_ra FROM ivoa.ObsCore", schema: bare), [])
    }

    /// The check refuses the query — from the editor, an assistant or a
    /// saved query — so a mark on a good one stops it running. Every one of
    /// these runs on CADC.
    func testWhatIsNotABareColumnIsLeftAlone() {
        for adql in [
            "SELECT TOP 10 * FROM caom2.Plane",
            "SELECT COUNT(*) AS n FROM caom2.Plane",
            "SELECT DISTINCT calibrationLevel FROM caom2.Plane ORDER BY calibrationLevel DESC",
            "SELECT CAST(calibrationLevel AS DOUBLE PRECISION) AS level FROM caom2.Plane ORDER BY level",
            "SELECT planeID p_id, COUNT(*) n FROM caom2.Plane GROUP BY planeID HAVING COUNT(*) > 1 ORDER BY n",
            "SELECT Plane.* FROM caom2.Plane AS Plane",
            "SELECT planeID FROM caom2.Plane WHERE calibrationLevel IS NOT NULL AND calibrationLevel BETWEEN 1 AND 3",
            "select planeid from caom2.plane where calibrationlevel in (1, 2) order by planeid asc",
            "SELECT CASE WHEN calibrationLevel > 2 THEN 'high' ELSE 'low' END AS grade FROM caom2.Plane",
            "SELECT TOP 5 obsID FROM caom2.Plane WHERE 1 = CONTAINS(POINT('ICRS', 10, 20), CIRCLE('ICRS', 10, 20, 1))",
            "SELECT planeID AS \"Plane ID\", calibrationLevel AS \"Cal. Lev.\" FROM caom2.Plane ORDER BY \"Cal. Lev.\"",
            "SELECT \"planeID\" FROM caom2.Plane",
            "SELECT planeID FROM caom2.Plane WHERE obsID = 'nosuch AND other' -- nosuch",
            "SELECT planeID FROM caom2.Plane /* nosuch */",
            "SELECT planeID FROM caom2.Plane WHERE obsID IN (SELECT obsID FROM caom2.Observation WHERE nosuch = 1)",
            "SELECT TOP 5 p.planeID FROM caom2.Plane AS p JOIN caom2.Observation AS o USING (obsID)",
            "SELECT 'x' AS label, 1 one FROM caom2.Plane",
        ] {
            XCTAssertEqual(problems(adql), [], adql)
        }
    }

    /// The query the search form writes is never refused by the check: its
    /// names are quoted (`AS "Cal. Lev."`), its columns written with their
    /// table, its frames in literals.
    @MainActor
    func testTheSearchFormsQueryPassesTheCheck() throws {
        let state = SearchFormState()
        state.target = "M31"
        state.observationID = "ia5q06010"
        state.piName = "Abraham"
        state.proposalID = "1234"
        state.proposalTitle = "galaxies"
        state.proposalKeywords = "dust"
        state.publicOnly = true
        state.intent = .science
        state.searchRadius = "0.1"
        state.pixelScale = "0.5"
        state.observationDate = "2020-01-01"
        state.integrationTime = "100"
        state.timeSpan = "1"
        state.spectralCoverage = "500nm"
        state.spectralSampling = "1nm"
        state.resolvingPower = "1000"
        state.bandpassWidth = "10nm"
        state.restFrameEnergy = "21cm"
        state.selectedBands = ["Optical"]
        state.selectedCollections = ["JWST", "HST"]
        state.selectedInstruments = ["NIRSpec"]
        state.selectedFilters = ["F200W"]
        state.selectedCalLevels = ["2"]
        state.selectedDataTypes = ["image"]
        state.selectedObsTypes = ["OBJECT"]
        for coordinates in [nil, (ra: "10.68", dec: "41.27")] as [(ra: String, dec: String)?] {
            let adql = ADQLBuilder.buildQuery(formState: state, resolverCoords: coordinates)
            XCTAssertEqual(problems(adql, schema: Self.cadcColumns).map(\.summary), [], adql)
        }
    }

    /// Only what it is sure of: these all run on CADC.
    func testABareColumnItCannotBeSureOfIsLeftAlone() {
        for adql in [
            "SELECT TOP 5 calibrationLevel FROM caom2.Plane AS p JOIN caom2.Observation AS o ON p.obsID = o.obsID",
            "SELECT TOP 5 obsID FROM caom2.Plane",
            "SELECT TOP 5 o.obsID AS obsID FROM caom2.Plane AS p JOIN caom2.Observation AS o ON p.obsID = o.obsID ORDER BY obsID",
            "SELECT TOP 5 p.planeID FROM caom2.Plane AS p JOIN caom2.Observation AS o USING (obsID)",
            "SELECT TOP 5 p.planeID FROM caom2.Plane AS p WHERE p.obsID IN (SELECT obsID FROM caom2.Observation AS o WHERE o.collection = 'JWST')",
            "SELECT TOP 5 COUNT(p.planeID) FROM caom2.Plane AS p JOIN caom2.Observation AS o ON p.obsID = o.obsID",
        ] {
            XCTAssertEqual(problems(adql), [], adql)
        }
    }

    // MARK: - Plan 74 track S

    /// "SELECT … ; DROP TABLE x" was read as a column "DROP" (S-B6): what follows `;` is
    /// refused as itself, and not read as this query's.
    func testASecondStatementIsRefusedAsOne() throws {
        let adql = "SELECT TOP 1 Plane.planeID FROM caom2.Plane; DROP TABLE x"
        let found = problems(adql)
        XCTAssertEqual(found.map(\.kind), [.secondStatement], "\(found.map(\.summary))")
        XCTAssertEqual(try XCTUnwrap(found.first).text(in: adql), "DROP TABLE x")
        XCTAssertEqual(ADQLValidator.problems(in: adql, schema: nil).map(\.kind), [.secondStatement], "without the schema too")
        XCTAssertEqual(problems("SELECT TOP 1 Plane.planeID FROM caom2.Plane;"), [], "a ; that ends it is left")
        XCTAssertEqual(problems("SELECT TOP 1 Plane.planeID FROM caom2.Plane WHERE Plane.planeID = 'a;b'"), [], "nor one in a literal")
    }

    /// A radius CADC refuses — it answered HTTP 500 and was asked again three times (S-B3) —
    /// in a CIRCLE written out, in degrees.
    func testACircleRadiusCADCRefusesIsCaught() throws {
        func radius(_ r: String) -> [ADQLProblem.Kind] {
            ADQLValidator.problems(in: "SELECT TOP 2 Plane.planeID FROM caom2.Plane WHERE 1 = INTERSECTS(CIRCLE('ICRS', 10.68479292, 41.269065, \(r)), Plane.position_bounds)",
                                   schema: nil).map(\.kind)
        }
        XCTAssertEqual(radius("0.0"), [.circleRadius("0.0")])
        XCTAssertEqual(radius("-1"), [.circleRadius("-1")])
        XCTAssertEqual(radius("180"), [.circleRadius("180")])
        XCTAssertEqual(radius("1e-3"), [])
        XCTAssertEqual(radius("0.05"), [])
        XCTAssertEqual(radius("90"), [], "CADC's widest")
        XCTAssertEqual(radius("0.5/60"), [], "an expression is left alone")
        XCTAssertEqual(radius("Plane.size"), [], "and a column")
        XCTAssertEqual(ADQLValidator.problems(in: "SELECT TOP 2 a FROM t WHERE 1 = CONTAINS(POINT(a, b), CIRCLE(1, 2, 100))", schema: nil)
                        .map(\.kind), [.circleRadius("100")], "the frame left out")
        let adql = "SELECT TOP 2 Plane.planeID FROM caom2.Plane WHERE 1 = INTERSECTS(CIRCLE('ICRS', 1, 2, -1), Plane.position_bounds)"
        XCTAssertEqual(try XCTUnwrap(ADQLValidator.problems(in: adql, schema: nil).first).summary,
                       "a circle's radius is above 0 and at most 90 degrees, not -1")
    }

    /// What TOP asks for, for the row cap a check states (S-B6).
    func testTopIsReadAndTheRowCapSaid() {
        XCTAssertEqual(ADQLValidator.top("SELECT TOP 10000000 Plane.publisherID FROM caom2.Plane"), 10_000_000)
        XCTAssertNil(ADQLValidator.top("SELECT Plane.publisherID FROM caom2.Plane"))
        XCTAssertNil(ValidateADQLQueryTool.rowCap(top: 1000, search: 30000), "what both return")
        XCTAssertEqual(ValidateADQLQueryTool.rowCap(top: 5000, search: 30000),
                       "TOP 5000: search_observations returns at most 1000 rows (maxRec); Search keeps all 5000")
        XCTAssertEqual(ValidateADQLQueryTool.rowCap(top: 10_000_000, search: 30000),
                       "TOP 10000000 is more than a search returns: Search keeps at most 30000 rows, search_observations at most 1000 (maxRec)")
    }

    /// The Search form's query, from what is typed: a radius CADC refuses is not sent.
    @MainActor
    func testTheFormDoesNotSendARadiusCADCRefuses() async {
        MockURLProtocol.requestHandler = { request in
            XCTFail("nothing is sent: \(request)")
            throw URLError(.badServerResponse)
        }
        defer { MockURLProtocol.requestHandler = nil }
        let model = SearchFormModel(tapClient: TAPClient(session: MockURLProtocol.mockSession()))
        model.formState.target = "10.68 41.27 180deg"
        // A position is not a name: nothing asks the resolver (FIX-4f's retest: 3 s, its answer unused).
        await model.resolveTargetNow()
        guard case .refused(let why) = await model.executeSearch() else { return XCTFail("refused") }
        XCTAssertTrue(why.contains("at most 90 degrees, not 180"), why)
    }

    func testAPositionIsNotANameToResolve() {
        for position in ["10.68 41.27", "10.68 41.27 180deg", "00:42:44.3 +41:16:09", "  10 20 5' ", "10..11 20..21"] {
            XCTAssertTrue(SpatialBuilder.isPosition(position), position)
        }
        for name in ["M31", "M31 0.5deg", "NGC 1234", "HD 209458", "3C 273", "61 Cyg", "SN 2023ixf", ""] {
            XCTAssertFalse(SpatialBuilder.isPosition(name), name)
        }
    }
}

/// `search_observations` and `resolve_target` (plan 74 track S): what CADC must refuse is never sent.
final class SearchToolRefusalTests: XCTestCase {
    final class Sent: @unchecked Sendable {
        private let lock = NSLock()
        private var _queries: [String] = []
        var queries: [String] { lock.withLock { _queries } }
        func add(_ adql: String) { lock.withLock { _queries.append(adql) } }
    }

    private func tool(_ sent: Sent) -> SearchObservationsTool {
        SearchObservationsTool(runQuery: { adql, _ in sent.add(adql); return (["a"], []) },
                               resolveTarget: { _ in (10.68479292, 41.269065) })
    }

    private func call(_ json: String, _ sent: Sent) async -> String {
        let router = AIToolRouter(tools: [tool(sent)], auditSink: CapturingAuditSink())
        let result = await router.dispatch(name: "search_observations", rawArguments: Data(json.utf8),
                                           context: AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                                                  budget: ProposalBudget(limit: 9)))
        if case .data = result { return "ran" }
        return "\(result)"
    }

    /// −1 and 180 went to CADC, which answered HTTP 500 and was asked again; 0 ran (S-B3).
    func testARadiusCADCRefusesIsNeverSent() async {
        let sent = Sent()
        for radius in ["-1", "0", "180", "90.5"] {
            let said = await call(#"{"target":"M31","radiusDeg":\#(radius),"maxRec":2}"#, sent)
            XCTAssertTrue(said.contains("radiusDeg is above 0 and at most 90 degrees"), said)
        }
        let viaADQL = await call(#"{"adql":"SELECT TOP 2 Plane.planeID FROM caom2.Plane WHERE 1 = INTERSECTS(CIRCLE('ICRS', 1, 2, -1), Plane.position_bounds)"}"#, sent)
        XCTAssertTrue(viaADQL.contains("Not sent: a circle's radius is above 0 and at most 90 degrees, not -1"), viaADQL)
        XCTAssertEqual(sent.queries, [], "nothing went to CADC")
        let good = await call(#"{"target":"M31","radiusDeg":90,"maxRec":2}"#, sent)
        XCTAssertEqual(good, "ran")
        XCTAssertTrue(sent.queries.first?.contains("CIRCLE('ICRS', 10.68479292, 41.269065, 90.0)") ?? false, "\(sent.queries)")
    }

    func testAPositionOffTheSkyIsRefused() async {
        let sent = Sent()
        let dec = await call(#"{"ra":10,"dec":91}"#, sent)
        XCTAssertTrue(dec.contains("dec is in degrees from −90 to 90, not 91"), dec)
        let ra = await call(#"{"ra":360,"dec":0}"#, sent)
        XCTAssertTrue(ra.contains("ra is in degrees from 0 to below 360, not 360"), ra)
        XCTAssertEqual(sent.queries, [])
    }

    /// An empty name was sent to the resolver, which answered HTTP 425 (S-B1).
    func testAnEmptyNameIsNotAskedOfTheResolver() async throws {
        let asked = Sent()
        let tool = ResolveTargetTool(resolve: { name, _ in
            asked.add(name)
            throw ToolFailureReason.targetNotResolved(name)
        })
        for name in ["", "   "] {
            let result = await tool.invoke(arguments: Data(#"{"name":"\#(name)"}"#.utf8),
                                           context: AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                                                  budget: ProposalBudget(limit: 9)))
            guard case .failed(.invalidArgument(let why)) = result else { return XCTFail("\(result)") }
            XCTAssertEqual(why, "name is empty: give a target's name, as M31 or NGC 1234")
        }
        XCTAssertEqual(asked.queries, [])
    }
}

/// On screen (plan 39 step 3): the ADQL editor lists the mistake under the
/// query, as the person reads it, with the schema it fetched.
@MainActor
final class ADQLEditorOnScreenTests: XCTestCase {
    func testTheEditorListsABareColumnTheTableDoesNotHave() async throws {
        try await AXReadable.require()
        MockURLProtocol.requestHandler = { request in
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            let csv = if body.contains("TAP_SCHEMA.tables") {
                "table_name,description\ncaom2.Plane,Planes\n"
            } else if body.contains("TAP_SCHEMA.columns") {
                "table_name,column_name,datatype,description,unit,ucd\ncaom2.Plane,calibrationLevel,int,,,\ncaom2.Plane,planeID,char,,,\n"
            } else {
                "from_table,target_table,from_column,target_column,description\n"
            }
            guard let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                 headerFields: ["Content-Type": "text/csv"]) else { throw URLError(.badURL) }
            return (response, Data(csv.utf8))
        }
        defer { MockURLProtocol.requestHandler = nil }
        let model = SearchFormModel(tapClient: TAPClient(session: MockURLProtocol.mockSession()))
        _ = try await model.tapSchema.schema()
        model.resultsModel.adqlQuery = "SELECT TOP 5 calibrationlev FROM caom2.Plane"

        let window = ShownWindow.open(ADQLEditorView(searchModel: model).uiWindowPlace(.main),
                                      size: CGSize(width: 900, height: 600))
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "search.adql" })
        await source.ready()
        var names: [String] = []
        try await eventually("the mistake under the query: \(names)") {
            names = ShownWindow.names(in: window, by: source) ?? []
            return names.contains { $0.hasPrefix("caom2.Plane has no column \"calibrationlev\"") }
        }
    }
}
