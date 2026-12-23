// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Controls that had no tool (QA 80, Z1): Recent Launches' Remove and Clear
/// (80-Z-8), Settings ▸ Portal ▸ Clear Cache (80-Z-12) and Settings ▸ Image
/// Discovery ▸ Clear (80-Z-13).
@MainActor
final class RecentLaunchAndImageCacheToolsTests: XCTestCase {

    private var context: AIToolContext { .test() }

    private func proposal(_ tool: String, _ plan: ProposalPlan) -> PendingProposal {
        PendingProposal(toolName: tool, kind: plan.kind, summary: plan.summary, payload: plan.payload,
                        origin: .external(clientID: "test"), requestID: UUID())
    }

    private func store() -> RecentLaunchStore {
        let store = RecentLaunchStore(fileName: temporaryStoreName("recent-launches"))
        store.save(RecentLaunch(name: "qa80-nb", type: "notebook"))
        store.save(RecentLaunch(name: "qa80-desk", type: "desktop"))
        return store
    }

    func testARecentLaunchIsRemovedByItsIdAndNoOther() async throws {
        let store = store()
        let kept = try XCTUnwrap(store.launches.first { $0.name == "qa80-desk" })
        let gone = try XCTUnwrap(store.launches.first { $0.name == "qa80-nb" })
        let names = Dictionary(uniqueKeysWithValues: store.launches.map { ($0.id.uuidString, $0.name) })
        let tool = RemoveRecentLaunchTool(launch: { id in UUID(uuidString: id).flatMap { names[$0.uuidString] } })

        let plan = try await tool.plan(.init(id: gone.id.uuidString.lowercased()), context: context)
        XCTAssertEqual(plan.summary, "Remove the launch “qa80-nb” from Recent Launches on this Mac")
        let activity = AgentActivityStore(fileName: temporaryStoreName("activity-launch"))
        try await RemoveRecentLaunchApplier(store: store, activity: activity).apply(proposal("remove_recent_launch", plan))
        XCTAssertEqual(store.launches.map(\.id), [kept.id], "only that row goes")

        do {
            try await RemoveRecentLaunchApplier(store: store, activity: activity).apply(proposal("remove_recent_launch", plan))
            XCTFail("a row already gone is said")
        } catch {
            XCTAssertEqual(errorWords(error), "That launch is no longer in Recent Launches")
        }
    }

    func testAnIdNotListedIsRefusedWhenProposed() async {
        let tool = RemoveRecentLaunchTool(launch: { _ in nil })
        let missing = UUID().uuidString
        do {
            _ = try await tool.plan(.init(id: missing), context: context)
            XCTFail("refused")
        } catch let reason as ToolFailureReason {
            XCTAssertEqual(reason.description, "unknownTarget: No recent launch \(missing): list_recent_launches lists them")
        } catch { XCTFail("\(error)") }
        do {
            _ = try await tool.plan(.init(id: "qa80-nb"), context: context)
            XCTFail("a name is not an id")
        } catch let reason as ToolFailureReason {
            XCTAssertEqual(reason.description, "invalidArgument: id is not a launch's id: list_recent_launches gives them")
        } catch { XCTFail("\(error)") }
    }

    func testClearEmptiesRecentLaunches() async throws {
        let store = store()
        let plan = try await ClearRecentLaunchesTool().plan(EmptyArgs(), context: context)
        try await ClearRecentLaunchesApplier(store: store, activity: AgentActivityStore(fileName: temporaryStoreName("activity-clear")))
            .apply(proposal("clear_recent_launches", plan))
        XCTAssertTrue(store.launches.isEmpty)
    }

    func testClearCacheClearsTheImageList() async throws {
        let cleared = Locked(0)
        let plan = try await ClearImageCacheTool().plan(EmptyArgs(), context: context)
        try await ClearImageCacheApplier(clear: { cleared.increment() },
                                         activity: AgentActivityStore(fileName: temporaryStoreName("activity-cache")))
            .apply(proposal("clear_image_cache", plan))
        XCTAssertEqual(cleared.value, 1)
    }

    func testClearingManifestsSignedOutSaysSignIn() async throws {
        let plan = try await ClearImageManifestsTool().plan(EmptyArgs(), context: context)
        do {
            try await ClearImageManifestsApplier(resolveCoordinator: { nil },
                                                 activity: AgentActivityStore(fileName: temporaryStoreName("activity-manifests")))
                .apply(proposal("clear_image_manifests", plan))
            XCTFail("signed out")
        } catch {
            XCTAssertTrue(errorWords(error).hasPrefix("Sign in to CADC first"), errorWords(error))
        }
    }

    func testClearingManifestsSignedInClearsThemAndSaysSo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("qa80-manifests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = JSONManifestStore(directory: folder)
        try await kept.setManifest(ImageManifest(schemaVersion: 4, imageID: "h/p/a:1", contentHash: "h", capturedAt: Date(),
                                                 osFamily: "ubuntu", osVersion: "22.04", kernel: "Linux"))
        let coordinator = ImageDiscoveryCoordinator(
            store: kept, headless: ImageDiscoveryCoordinatorTests.MockHeadless(),
            vospace: ImageDiscoveryCoordinatorTests.MockVOSpace(), username: "u",
            tasks: TaskRegistry(), changes: ChangeLog())
        let activity = AgentActivityStore(fileName: temporaryStoreName("activity-signed-in"))
        let plan = try await ClearImageManifestsTool().plan(EmptyArgs(), context: context)
        try await ClearImageManifestsApplier(resolveCoordinator: { coordinator }, activity: activity)
            .apply(proposal("clear_image_manifests", plan))
        let left = await kept.count()
        XCTAssertEqual(left, 0)
        XCTAssertEqual(activity.entries.map(\.kind), ["clear_image_manifests"])
    }

    /// One row is a saved thing on this Mac; a whole list or cache, everything at once.
    func testEachIsTheKindOfWhatItRemoves() {
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "remove_recent_launch"), .removeNotesAndSaved)
        for tool in ["clear_recent_launches", "clear_image_cache", "clear_image_manifests"] {
            XCTAssertEqual(ChangeCatalog.kind(ofTool: tool), .everythingAtOnce, tool)
        }
    }

    /// Each is an assistant's tool, in the AI Guide's catalogue.
    func testEachIsATool() {
        let names = Set(AppState().makeAgentTools().map(\.definition.name))
        for tool in ["remove_recent_launch", "clear_recent_launches", "clear_image_cache", "clear_image_manifests"] {
            XCTAssertTrue(names.contains(tool), tool)
        }
    }
}
