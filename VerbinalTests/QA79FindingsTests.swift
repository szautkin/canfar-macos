// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// QA 79's findings in parts K, W, T and P that are refused or said before
/// anything waits or runs.
@MainActor
final class QA79FindingsTests: XCTestCase {

    private func context() -> AIToolContext {
        .test(budget: ProposalBudget())
    }

    private func refusal(_ body: () async throws -> Void) async -> String? {
        do {
            try await body()
            return nil
        } catch let reason as ToolFailureReason {
            return reason.message
        } catch {
            return "\(error)"
        }
    }

    /// 79-K-3: a 100-character name was sent, and CANFAR answered HTTP 500.
    func testASessionNameLongerThanCANFARTakesIsRefusedBeforeItIsSent() async {
        XCTAssertNil(SessionNameRule.problem("q"), "one character started, live")
        XCTAssertNil(SessionNameRule.problem(String(repeating: "a", count: 63)))
        XCTAssertNotNil(SessionNameRule.problem(String(repeating: "a", count: 64)))
        let tool = LaunchSessionTool()
        let words = await refusal {
            _ = try await tool.plan(.init(type: "notebook", name: String(repeating: "n", count: 100), image: "img"), context: context())
        }
        XCTAssertTrue(words?.contains("at most 63 characters") == true, words ?? "proposed")
    }

    /// 79-W-1: a guide named describe_app waited in Pending, to be refused
    /// only when the person approved it.
    func testAGuideNamedAsAToolIsRefusedBeforeItWaits() async throws {
        let tools: Set<String> = ["describe_app", "list_sessions"]
        let add = AddGuideToolTool(toolNames: { tools })
        let words = await refusal { _ = try await add.plan(.init(name: "Describe App", description: "d", body: nil), context: context()) }
        XCTAssertTrue(words?.contains("'describe_app' is a tool's name") == true, words ?? "proposed")
        _ = try await add.plan(.init(name: "my_rules", description: "d", body: nil), context: context())

        let set = SetToolDescriptionTool(toolNames: { tools })
        let unknown = await refusal { _ = try await set.plan(.init(toolName: "no_such_tool", description: "d"), context: context()) }
        XCTAssertTrue(unknown?.contains("No tool is named 'no_such_tool'") == true, unknown ?? "proposed")
    }

    /// W-B2: "invalidStep(5, count: 1)" and "notLocal" reached the assistant; then "1 steps".
    func testAWorkflowsRefusalsAreWords() {
        XCTAssertEqual(errorWords(WorkflowError.invalidStep(5, count: 1)), "Workflow has 1 step; step 5 does not exist.")
        XCTAssertEqual(errorWords(WorkflowError.invalidStep(5, count: 3)), "Workflow has 3 steps; step 5 does not exist.")
        XCTAssertEqual(errorWords(WorkflowError.notLocal), "Workflow is read-only; use_workflow first.")
    }

    /// 79-K-1: show_launch_form answered the tab the form was on, "headless",
    /// while it showed the notebook image on Standard.
    func testAnImagesTabIsReadOneWayByTheFormAndTheTool() {
        XCTAssertEqual(AppState.LaunchFormTab.forImage(types: ["notebook"]), .standard)
        XCTAssertEqual(AppState.LaunchFormTab.forImage(types: ["notebook", "headless"]), .standard, "a notebook it can be")
        XCTAssertEqual(AppState.LaunchFormTab.forImage(types: ["Headless"]), .headless)
    }

    /// 79-P-2: 300 characters failed as the file system says it.
    func testAProjectNameLongerThanAFolderTakesIsRefusedInWords() {
        XCTAssertNil(SpecProjectStore.problem(with: String(repeating: "a", count: 200)))
        let words = SpecProjectStore.problem(with: String(repeating: "a", count: 300))
        XCTAssertEqual(words, String(localized: "A project's name is at most \(SpecProjectStore.maxNameLength) characters"))
    }

    /// 79-T-2: a file the app cannot read was refused at apply, naming "tmp".
    func testAnUploadOfAFileTheAppCannotReadIsRefusedWhenPlanned() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("qa79-\(UUID().uuidString).txt")
        try Data("x".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertTrue(UploadFileToVOSpaceTool.canRead(file))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
        XCTAssertFalse(UploadFileToVOSpaceTool.canRead(file))
        let words = await refusal {
            _ = try await UploadFileToVOSpaceTool().plan(.init(localPath: file.path, remotePath: "qa79.txt"), context: context())
        }
        XCTAssertEqual(words, ToolFailureReason.notReadable(UploadFileToVOSpaceTool.outsideSandbox(file.path)).message)
        XCTAssertTrue(UploadFileToVOSpaceTool.outsideSandbox("~/projects/x.txt").contains("Copy the file into Downloads"))
    }

    /// 79-T-1: the image and the cube were known only by a temporary path.
    func testAFileFromStorageIsKnownByItsStorageIdentity() {
        let copy = URL(fileURLWithPath: "/tmp/verbinal-download-\(UUID().uuidString)/image.fits")
        FileOrigins.shared.noteFromStorage(copy, path: "Verbinal-Results/image.fits")
        XCTAssertEqual(FileOrigins.shared.sharedIdentity(of: copy), "vos:Verbinal-Results/image.fits")
        XCTAssertEqual(FileOrigins.shared.sharedIdentity(of: URL(fileURLWithPath: copy.path)), "vos:Verbinal-Results/image.fits",
                       "as a tab's path gives it back")
        XCTAssertNil(FileOrigins.shared.sharedIdentity(of: URL(fileURLWithPath: "/tmp/only-here.fits")))
    }
}
