// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

final class ResultExportServiceTests: XCTestCase {

    override func setUp() {
        super.setUp()
        MockURLProtocol.requestHandler = nil
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    /// The export folders in the temporary directory: each export has its own.
    private func exportFolders() throws -> Set<String> {
        let names = try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
        return Set(names.filter { $0.hasPrefix("export-") })
    }

    // MARK: - Server-side

    func testServerSideSuccessReturnsStagedTempURL() async throws {
        let payload = Data("<VOTABLE/>".utf8)
        MockURLProtocol.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, payload)
        }

        let url = URL(string: "https://example.test/tap/sync?FORMAT=votable")!
        let staged = try await ResultExportService.exportServerSide(
            url: url,
            ext: "xml",
            session: MockURLProtocol.mockSession()
        )
        defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }

        // Staged at a stable temp URL named results.xml.
        XCTAssertEqual(staged.lastPathComponent, "results.xml")
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.path))
        let written = try Data(contentsOf: staged)
        XCTAssertEqual(written, payload)
    }

    func testServerSideNon200ThrowsAndCleansUpTempFile() async throws {
        MockURLProtocol.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 503,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data("error".utf8))
        }

        let url = URL(string: "https://example.test/tap/sync")!
        let before = try exportFolders()
        do {
            _ = try await ResultExportService.exportServerSide(
                url: url,
                ext: "xml",
                session: MockURLProtocol.mockSession()
            )
            XCTFail("Expected a non-200 response to throw")
        } catch let error as ResultExportService.ExportError {
            guard case .httpStatus(let code) = error else {
                return XCTFail("Expected .httpStatus, got \(error)")
            }
            XCTAssertEqual(code, 503)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // Nothing staged on the failure path.
        XCTAssertEqual(try exportFolders().subtracting(before), [])
    }

    func testMakeExportSessionAppliesTimeouts() {
        let session = ResultExportService.makeExportSession()
        defer { session.invalidateAndCancel() }
        XCTAssertEqual(
            session.configuration.timeoutIntervalForRequest,
            ResultExportService.Timeout.request
        )
        XCTAssertEqual(
            session.configuration.timeoutIntervalForResource,
            ResultExportService.Timeout.resource
        )
    }

    // MARK: - Client-side

    @MainActor
    private func fixtureModel() -> SearchResultsModel {
        let model = SearchResultsModel(unitStore: InMemoryColumnUnitStore(), visibilityStore: InMemoryColumnVisibilityStore())
        let headers = ["\"Collection\"", "\"Target Name\"", "\"Cal. Lev.\""]
        let rows = [
            ["JWST", "M31", "2"],
            ["HST", "NGC", "1"],
        ]
        model.loadResults(headers: headers, rows: rows, query: "Q", maxRec: 10)
        return model
    }

    @MainActor
    func testClientSideWritesRowsAndColumnsToTempURL() throws {
        let model = fixtureModel()

        let staged = try ResultExportService.exportClientSide(
            rows: model.fullFilteredSortedResults,
            columns: model.columns,
            format: .csv
        )
        defer { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }

        XCTAssertEqual(staged.lastPathComponent, "results.csv")
        let content = try String(contentsOf: staged, encoding: .utf8)
        let lines = content.split(separator: "\n", omittingEmptySubsequences: true)
        XCTAssertEqual(lines.count, 3) // header + 2 rows
        XCTAssertTrue(content.contains("Collection"))
        XCTAssertTrue(content.contains("JWST"))
        XCTAssertTrue(content.contains("HST"))
    }

    @MainActor
    func testClientSideEmptyRowsThrowsNoRows() throws {
        let model = SearchResultsModel(unitStore: InMemoryColumnUnitStore(), visibilityStore: InMemoryColumnVisibilityStore())
        // No rows loaded.
        let before = try exportFolders()
        do {
            _ = try ResultExportService.exportClientSide(
                rows: model.fullFilteredSortedResults,
                columns: model.columns,
                format: .csv
            )
            XCTFail("Expected empty rows to throw")
        } catch let error as ResultExportService.ExportError {
            guard case .noRows = error else {
                return XCTFail("Expected .noRows, got \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // No temp file left behind for the empty-rows error.
        XCTAssertEqual(try exportFolders().subtracting(before), [])
    }

    @MainActor
    func testClientSideNoVisibleColumnsThrowsAndCleansUp() throws {
        let model = fixtureModel()
        for col in model.columns.list {
            model.columns.setVisibility(id: col.id, visible: false)
        }
        let before = try exportFolders()

        do {
            _ = try ResultExportService.exportClientSide(
                rows: model.fullFilteredSortedResults,
                columns: model.columns,
                format: .csv
            )
            XCTFail("Expected no-visible-columns to throw")
        } catch ClientExporter.ExportError.noVisibleColumns {
        } catch {
            XCTFail("Expected noVisibleColumns, got \(error)")
        }

        // The export's folder is removed on the failure branch.
        XCTAssertEqual(try exportFolders().subtracting(before), [])
    }

    @MainActor
    func testTwoExportsAtOnceKeepTheirOwnFiles() throws {
        let model = fixtureModel()
        let first = try ResultExportService.exportClientSide(
            rows: model.fullFilteredSortedResults, columns: model.columns, format: .csv)
        let second = try ResultExportService.exportClientSide(
            rows: Array(model.fullFilteredSortedResults.prefix(1)), columns: model.columns, format: .csv)
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0.deletingLastPathComponent()) } }

        XCTAssertNotEqual(first, second)
        XCTAssertEqual(first.lastPathComponent, "results.csv")
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertNotEqual(try Data(contentsOf: first), try Data(contentsOf: second))
    }
}
