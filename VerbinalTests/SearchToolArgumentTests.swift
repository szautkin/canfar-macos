// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// What Search's tools refuse rather than do in part, and what they read right.
final class SearchToolArgumentTests: XCTestCase {

    private func ctx() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(),
                      budget: ProposalBudget(limit: 9))
    }

    private func assertInvalid(_ result: ToolResult, file: StaticString = #filePath, line: UInt = #line) {
        guard case .failed(let reason) = result, case .invalidArgument = reason else {
            return XCTFail("expected invalidArgument, got \(result)", file: file, line: line)
        }
    }

    private func assertRefused<T>(_ call: () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await call()
            XCTFail("expected a refusal", file: file, line: line)
        } catch {
            XCTAssertTrue(error is ToolFailureReason, "\(error)", file: file, line: line)
        }
    }

    func testASavedQueryIsNotBlanked() async {
        let tool = UpdateSavedQueryTool()
        let id = UUID().uuidString
        await assertRefused { try await tool.plan(.init(id: id, name: "", description: "x"), context: ctx()) }
        await assertRefused { try await tool.plan(.init(id: id, adql: " \n "), context: ctx()) }
        await assertRefused { try await SaveQueryTool().plan(.init(name: "\n", adql: "SELECT 1"), context: ctx()) }
    }

    func testAResolverServiceThatIsNoneOfThemIsRefused() async {
        let tool = ResolveTargetTool(resolve: { _, _ in throw ToolFailureReason.backendError("asked") })
        do {
            _ = try await tool.handle(.init(name: "M31", service: "sesame"), context: ctx())
            XCTFail("expected a refusal")
        } catch {
            guard case .invalidArgument = error as? ToolFailureReason else { return XCTFail("\(error)") }
        }
    }

    func testAQueryAndAConeAreNotMixed() async {
        let tool = SearchObservationsTool(runQuery: { _, _ in ([], []) }, resolveTarget: { _ in (1, 2) })
        await assertRefused { try await tool.composeADQL(.init(adql: "   "), maxRec: 1) }
        await assertRefused { try await tool.composeADQL(.init(adql: "SELECT 1", target: "M31"), maxRec: 1) }
        await assertRefused { try await tool.composeADQL(.init(target: "M31", ra: 1), maxRec: 1) }
        await assertRefused { try await tool.composeADQL(.init(target: "M31", ra: 1, dec: 2), maxRec: 1) }
    }

    func testAConesColumnCannotChangeTheQuery() async {
        let tool = VizierConeSearchTool(search: { _ in throw ToolFailureReason.backendError("asked") })
        for column in ["RAJ2000), POINT('ICRS', 0", "a\"b", ""] {
            do {
                _ = try await tool.handle(.init(catalogue: "B/vsx/vsx", raDeg: 1, decDeg: 2, radiusArcsec: 3,
                                                raColumn: column), context: ctx())
                XCTFail("expected a refusal")
            } catch {
                guard case .invalidArgument = error as? ToolFailureReason else { return XCTFail("\(column): \(error)") }
            }
        }
    }

    func testOnlyOneRecentSearchOrSavedQueryIsNamed() async {
        let run = RunSavedQueryTool(apply: { _ in XCTFail("nothing runs"); return nil })
        assertInvalid(await run.invoke(arguments: Data(#"{"name":"a","savedQueryID":"b"}"#.utf8), context: ctx()))
        let load = LoadRecentSearchTool(apply: { _ in XCTFail("nothing loads"); return nil })
        assertInvalid(await load.invoke(arguments: Data(#"{"index":0,"recentSearchID":"b"}"#.utf8), context: ctx()))
    }

    func testOmittedArgumentsReachAToolWhoseArgumentsAreAllOptional() async {
        let tool = ExecuteADQLQueryTool(apply: { args in
            XCTAssertNil(args.adql)
            XCTAssertEqual(args.execute, true)
            return .init(executed: true)
        })
        for arguments in [Data(), Data("null".utf8)] {
            guard case .data = await tool.invoke(arguments: arguments, context: ctx()) else { return XCTFail("refused") }
        }
    }

    func testTheTablesOwnColumnIDWinsOverItsOtherSpelling() {
        var args = SetResultsViewTool.Args()
        args.filters = ["ra(j2000)": "alias", "ra(j20000)": "own"]
        XCTAssertEqual(args.withColumnIDs().filters, ["ra(j20000)": "own"])
    }

    func testAQuotedCellIsOneCell() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("title,\"a,b\"\r\n\"two\n\nlines, \"\"quoted\"\"\",1\r\n\r\nx,2\r\n".utf8).write(to: file)
        XCTAssertEqual(SearchExport.written(at: file.path, format: "csv"),
                       "2 rows × 2 columns: every column of the query, as CADC wrote it")
    }
}
