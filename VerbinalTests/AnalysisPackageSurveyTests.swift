// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// Verbinal's analysis code in the person's storage (plan 55 2.9.4): this
/// Verbinal's version as deployed, another copy, or none; older versions
/// left there; a version removed — this Verbinal's own deployed again.
@MainActor
final class AnalysisPackageSurveyTests: XCTestCase {
    private struct Folders: ComputeFolderListing {
        let names: [String]?
        func folderNames(username: String, path: String) async throws -> [String]? { names }
    }

    func testTheHomeHoldsThisVerbinalsCodeAnotherCopyOrNoneAndOlderVersions() async throws {
        let package = try XCTUnwrap(AnalysisPackage.bundled())
        let arc = FakeArc()
        let deployer = AnalysisDeployer(files: arc, package: package,
                                        listing: Folders(names: ["0.9.0", package.version, "scratch", "0.10.0"]))
        var survey = try await deployer.survey("someone")
        XCTAssertEqual(survey.here, .none)
        XCTAssertEqual(survey.others, ["0.9.0", "0.10.0"], "versions only, oldest first, by number")

        try await deployer.ensureDeployed("someone")
        survey = try await deployer.survey("someone")
        XCTAssertEqual(survey.here, .deployed)

        let manifest = FileManager.default.temporaryDirectory.appendingPathComponent("m-\(UUID().uuidString).json")
        try Data("{}".utf8).write(to: manifest)
        defer { try? FileManager.default.removeItem(at: manifest) }
        try await arc.uploadFile(username: "someone", remotePath: "\(package.root)/manifest.json", fileURL: manifest)
        survey = try await deployer.survey("someone")
        XCTAssertEqual(survey.here, .different, "someone else's copy at this version")

        try await deployer.remove("someone", version: "0.9.0")
        XCTAssertEqual(arc.removed, [".verbinal/analysis/0.9.0"])
        do {
            try await deployer.remove("someone", version: "../data")
            XCTFail("only a version's folder")
        } catch {
            XCTAssertEqual((error as? CocoaError)?.code, .fileNoSuchFile, "\(error)")
        }
        XCTAssertEqual(arc.removed.count, 1)
    }

    func testAnAssistantsRemovalIsARemovalFromStorageOfAVersionThere() async throws {
        XCTAssertEqual(RemoveAnalysisPackageTool.verbClass, .destructive)
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "remove_analysis_package"), .removeFromStorage)
        let tool = RemoveAnalysisPackageTool { ("1.0.0", ["1.0.0", "0.9.0"]) }
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget())
        let own = try await tool.plan(.init(), context: context)
        XCTAssertTrue(own.summary.contains("the next analysis puts it back"), own.summary)
        let older = try await tool.plan(.init(version: "0.9.0"), context: context)
        XCTAssertEqual(try JSONDecoder().decode(RemoveAnalysisPackageTool.Request.self, from: older.payload).version, "0.9.0")
        do {
            _ = try await tool.plan(.init(version: "0.8.0"), context: context)
            XCTFail("not there")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("get_analysis_package"), "\(failure)")
        }
    }
}
