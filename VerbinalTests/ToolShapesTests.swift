// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
import MCPCore
@testable import Verbinal

/// Plan 30 S: a tool says the shape of what it takes, refuses what it
/// does not, and never reports done a change that changed nothing.
@MainActor
final class ToolShapesTests: XCTestCase {

    private func object(_ value: JSONValue?) -> [String: JSONValue]? {
        if case .object(let object)? = value { return object }
        return nil
    }

    /// Made once a test: a whole app's state for each lookup is slow.
    private lazy var appTools = AppState().makeAgentTools()

    private func tool(_ name: String) throws -> any AITool {
        try XCTUnwrap(appTools.first { $0.definition.name == name })
    }

    private func refused(_ result: ToolResult) -> String {
        if case .failed(.invalidArgument(let why)) = result { return why }
        return "not refused: \(result)"
    }

    /// The QA pass: a rating sent as text was refused, and the fields nested
    /// under a key the item does not take were accepted and wrote nothing.
    func testABulkNotesItemIsTheSingleNotesShape() throws {
        let bulk = try tool("bulk_update_observation_notes").definition.inputSchema
        let single = try tool("update_observation_note").definition.inputSchema
        XCTAssertEqual(object(object(object(bulk)?["properties"])?["items"])?["items"], single)

        let nested = ToolInputSchema.check(schema: bulk, arguments: Data(#"""
        {"items":[{"publisher_id":"a","notes":{"text":"x","rating":3}}]}
        """#.utf8))
        guard case .refused(let why) = nested else { return XCTFail("\(nested)") }
        XCTAssertTrue(why.contains("in `items[0]` [\"notes\"]"), why)
        guard case .accepted = ToolInputSchema.check(schema: bulk, arguments: Data(#"{"items":[{"publisher_id":"a","rating":3}]}"#.utf8)) else {
            return XCTFail("the documented shape is taken")
        }
    }

    func testANoteChangeThatChangesNothingIsRefused() {
        XCTAssertEqual(UpdateObservationNoteTool.refusal(.init(publisher_id: "a")),
                       "nothing to change for a: give text, rating or tags")
        XCTAssertEqual(UpdateObservationNoteTool.refusal(.init(publisher_id: "a", rating: 9)), "rating must be 0-5")
        XCTAssertNil(UpdateObservationNoteTool.refusal(.init(publisher_id: "a", tags: [])), "clearing the tags is a change")
    }

    /// Plan 74 R-B2 and R-B3: a made-up id and one given twice were "Update notes on 3
    /// observations", and tags [" , ", "", "x "] were kept as given. A note is a Research
    /// record's, each record once in a call, its tags as the Tags field keeps them.
    func testANoteIsARecordsEachOnceWithItsTagsAsTheFieldKeepsThem() async throws {
        let kept = "ivo://cadc.nrc.ca/DAO?dao_a/dao_a", other = "ivo://cadc.nrc.ca/DAO?dao_b/dao_b"
        let record: @Sendable (String) async -> String? = { given in
            given == kept || given == "4CD2AA56" ? kept : given == other ? other : nil
        }
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        let single = UpdateObservationNoteTool(record: record)
        let madeUp = await single.invoke(arguments: Data(#"{"publisher_id":"ivo://cadc.nrc.ca/QA74?nope/nope","text":"x"}"#.utf8), context: context)
        XCTAssertEqual(refused(madeUp),
                       "No Research record has this publisher_id (list_downloaded_observations lists them; save_observation_to_research keeps one): ivo://cadc.nrc.ca/QA74?nope/nope")
        // As the reply carries it, cut at 200 characters: the way on is never what is cut (75-FIX-9).
        let long = "ivo://cadc.nrc.ca/QA74?" + String(repeating: "x", count: 150)
        let clipped = await single.invoke(arguments: Data(#"{"publisher_id":"\#(long)","text":"x"}"#.utf8), context: context)
        guard case .failed(let reason) = clipped else { return XCTFail("\(clipped)") }
        XCTAssertTrue(reason.description.contains("save_observation_to_research keeps one"), reason.description)

        let tagged = await single.invoke(arguments: Data(#"{"publisher_id":"4CD2AA56","tags":[" , ","","x ","a, b"," عربى"]}"#.utf8),
                                         context: context)
        guard case .proposed(let proposal) = tagged else { return XCTFail("\(tagged)") }
        let payload = try JSONDecoder().decode(UpdateObservationNoteTool.Payload.self, from: proposal.payload)
        XCTAssertEqual(payload.publisherID, kept, "keyed by its record's publisher ID, where the note shows")
        XCTAssertEqual(payload.tags, ["x", "a", "b", "عربى"])
        XCTAssertEqual(ObservationNote.cleaned([" a, b , ,c "]), ["a", "b", "c"], "as the Tags field reads what is typed")

        let bulk = BulkUpdateObservationNotesTool(record: record)
        let twice = await bulk.invoke(arguments: Data(#"""
        {"items":[{"publisher_id":"\#(kept)","text":"one"},{"publisher_id":"\#(other)","rating":2},{"publisher_id":"4CD2AA56","text":"twice"}]}
        """#.utf8), context: context)
        XCTAssertEqual(refused(twice), "items[0] and items[2] are one record: give each once, with all its changes — \(kept)")
        let unknown = await bulk.invoke(arguments: Data(#"""
        {"items":[{"publisher_id":"\#(kept)","text":"one"},{"publisher_id":"ivo://cadc.nrc.ca/QA74?nope/nope","text":"x"}]}
        """#.utf8), context: context)
        XCTAssertTrue(refused(unknown).hasPrefix("items[1]: No Research record has this publisher_id"), refused(unknown))
        let both = await bulk.invoke(arguments: Data(#"{"items":[{"publisher_id":"\#(kept)","text":"one"},{"publisher_id":"\#(other)","rating":2}]}"#.utf8),
                                     context: context)
        guard case .proposed(let made) = both else { return XCTFail("\(both)") }
        XCTAssertEqual(made.summary, "Update notes on 2 observations")
    }

    func testTheCubeTransferTakesTheViewsCurve() throws {
        let transfer = try tool("set_cube_transfer").definition.inputSchema
        let view = try tool("set_cube_view").definition.inputSchema
        let curve = { (schema: JSONValue) in self.object(self.object(schema)?["properties"])?["opacityCurve"] }
        XCTAssertNotNil(object(curve(transfer))?["items"], "its items are described")
        XCTAssertEqual(curve(transfer), curve(view))
    }

    func testAWrongUnitNamesTheRightOnes() async throws {
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        let state = AppState()
        state.searchModel.resultsModel.loadResults(headers: ["RA (J2000.0)"], rows: [["10.5"]], query: "SELECT 1", maxRec: 10)
        let setView = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "set_results_view" })
        let result = await setView.invoke(arguments: Data(#"{"columnUnits":{"ra(j20000)":"deg"}}"#.utf8), context: context)
        XCTAssertTrue(refused(result).contains("it takes hms, degrees"), refused(result))

        // A page past the last shows the last, and says so (QA 76 S4).
        guard case .data(let body) = await setView.invoke(arguments: Data(#"{"page":1}"#.utf8), context: context) else {
            return XCTFail("applied")
        }
        let shown = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(shown["currentPage"] as? Int, 0)
        XCTAssertEqual(shown["note"] as? String, "page 1 is past the last page, 0 (0-based): the table shows page 0")

        // A column that is not there is said to be so, with the ones that have units (handout 31).
        let unknown = await setView.invoke(arguments: Data(#"{"columnUnits":{"ra":"degrees"}}"#.utf8), context: context)
        XCTAssertTrue(refused(unknown).contains("Unknown column 'ra'; the columns with units are ra(j20000)"), refused(unknown))
    }

    /// Plan 30 N4: navigate_to says when the screen changed where no one
    /// can see it.
    func testNavigatingWithNoWindowShowingSaysSo() async throws {
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget())
        func answer(_ unseen: String?) async throws -> [String: Any] {
            let tool = NavigateToTool(navigate: { _ in unseen })
            guard case .data(let data) = await tool.invoke(arguments: Data(#"{"mode":"search"}"#.utf8), context: context) else {
                XCTFail("navigate_to failed")
                return [:]
            }
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let unseen = try await answer(UISnapshot.notShowing)
        XCTAssertEqual(unseen["navigated"] as? Bool, true)
        XCTAssertEqual(unseen["showing"] as? Bool, false)
        XCTAssertEqual(unseen["note"] as? String, UISnapshot.notShowing)
        let seen = try await answer(nil)
        XCTAssertNil(seen["showing"], "absent while a window shows")
    }

    /// Plan 30 N5: an export of the table says it holds the columns shown.
    func testAnExportSaysItsRowsAndColumns() async throws {
        let file = "test-activity-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(at: AppSupport.directory.appendingPathComponent("Verbinal/\(file)")) }
        let activity = AgentActivityStore(fileName: file)
        let applier = ExportSearchResultsApplier(
            run: { _ in SearchExport(path: "/Users/u/Downloads/results.csv", shape: SearchExport.shown(rows: 120, columns: 8)) },
            activity: activity)
        let proposal = PendingProposal(toolName: "export_search_results", kind: "export_search_results", summary: "Export",
                                       payload: try JSONEncoder().encode(ExportSearchResultsTool.Payload(format: "csv", adql: nil, maxRecords: nil)),
                                       origin: .external(clientID: "t"))
        let extra = try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal))
        XCTAssertEqual(activity.entries.count, 1, "the apply is in the activity list")
        XCTAssertEqual(extra.file, "/Users/u/Downloads/results.csv")
        XCTAssertTrue(extra.note?.hasPrefix("120 rows × 8 columns: the columns shown") == true, extra.note ?? "")
        XCTAssertTrue(SearchExport.shown(rows: 1, columns: 1).hasPrefix("1 row × 1 column:"), "not \"1 rows × 1 columns\" (QA 79 S11)")
    }

    /// QA 79, 79-S-1: a VOTable export, written by CADC, said nothing of its
    /// rows. Of a file CADC wrote, its rows and columns are counted.
    func testAFileCADCWroteSaysItsRowsAndColumns() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let votable = folder.appendingPathComponent("r.xml")
        try Data("""
        <VOTABLE><RESOURCE><TABLE><FIELD name="a" datatype="char"/><FIELD name="b" datatype="double"/>
        <DATA><TABLEDATA><TR><TD>x</TD><TD>1</TD></TR><TR><TD>y</TD><TD>2</TD></TR></TABLEDATA></DATA></TABLE></RESOURCE></VOTABLE>
        """.utf8).write(to: votable)
        XCTAssertEqual(SearchExport.written(at: votable.path, format: "votable"),
                       "2 rows × 2 columns: every column of the query, as CADC wrote it")
        let csv = folder.appendingPathComponent("r.csv")
        try Data("publisherID\nivo://cadc.nrc.ca/SDSS?1/1i\n".utf8).write(to: csv)
        XCTAssertEqual(SearchExport.written(at: csv.path, format: "csv"),
                       "1 row × 1 column: every column of the query, as CADC wrote it")
        let binary = folder.appendingPathComponent("b.xml")
        try Data("<VOTABLE><FIELD name=\"a\"/><DATA><BINARY2><STREAM>AAAA</STREAM></BINARY2></DATA></VOTABLE>".utf8).write(to: binary)
        XCTAssertNil(SearchExport.written(at: binary.path, format: "votable"), "rows not written as TR: not counted")
    }
}
