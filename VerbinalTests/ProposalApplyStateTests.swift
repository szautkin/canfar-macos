// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// QA's path (plan 19 S4, N7): an assistant's image probe applied in the
/// background reads `applying` — with since when — while it runs, and
/// `failed` with the probe's reason once it fails.
@MainActor
final class ProposalApplyStateTests: XCTestCase {

    private func ownDefaults() throws -> UserDefaults {
        let suite = "proposal-apply-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suite) }
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    private struct SlowDownload: ProposalApplier {
        let kind = "download_observation"
        func apply(_ proposal: PendingProposal) async throws { try await Task.sleep(for: .milliseconds(200)) }
    }

    private func download(createdAt: Date = Date()) -> PendingProposal {
        PendingProposal(toolName: "download_observation", kind: "download_observation", summary: "Download",
                        payload: Data("{}".utf8), createdAt: createdAt, origin: .external(clientID: "t"))
    }

    /// Two starts of one change: one runs it, and the other leaves its job alone.
    func testTwoBackgroundStartsRunOneJob() async throws {
        let store = InMemoryProposalStore()
        let agents = AgentsService(proposals: store, defaults: try ownDefaults())
        agents.register(appliers: [SlowDownload()])
        let proposal = await store.enqueue(download())

        async let first = agents.startBackgroundApply(proposal.id.uuidString)
        async let second = agents.startBackgroundApply(proposal.id.uuidString)
        let started = await [first, second]
        XCTAssertEqual(started.filter(\.started).count, 1)
        let during = await agents.applyJobs.job(proposal.id)
        XCTAssertEqual(during?.status, .running)

        for _ in 0..<400 where await agents.applyJobs.job(proposal.id)?.status == .running {
            try await Task.sleep(for: .milliseconds(10))
        }
        let after = await agents.applyJobs.job(proposal.id)
        XCTAssertEqual(after?.status, .succeeded)
    }

    /// An apply asked for as soon as its applier is registered finds it.
    func testAnApplyWaitsForTheAppliersBeingRegistered() async throws {
        let store = InMemoryProposalStore()
        let agents = AgentsService(proposals: store, defaults: try ownDefaults())
        let proposal = await store.enqueue(download())
        agents.register(appliers: [SlowDownload()])
        try await agents.applyProposal(proposal.id, by: .person)
        let state = await store.state(proposal.id)
        XCTAssertEqual(state, .applied)
    }

    func testAnExpiryIsRecordedOnceHoweverManyRefreshAtOnce() async throws {
        final class Clock: @unchecked Sendable {
            private let lock = NSLock()
            private var value = Date()
            var now: Date { lock.withLock { value } }
            func pass(_ time: TimeInterval) { lock.withLock { value += time } }
        }
        let clock = Clock()
        let store = InMemoryProposalStore(now: { clock.now })
        let agents = AgentsService(proposals: store, defaults: try ownDefaults())
        let proposal = await store.enqueue(download())
        await agents.refreshPending()
        clock.pass(PendingProposal.lifetime + 1)

        async let first: Void = agents.refreshPending()
        async let second: Void = agents.refreshPending()
        _ = await (first, second)
        XCTAssertEqual(agents.activityStore.entries.filter { $0.proposalID == proposal.id }.count, 1)
        XCTAssertTrue(agents.pendingProposals.isEmpty)
    }

    func testARejectedProposalIsForgotten() async throws {
        let store = InMemoryProposalStore()
        let agents = AgentsService(proposals: store, defaults: try ownDefaults())
        agents.kindResolver = { _ in .removeAssistantMade }
        let proposal = await store.enqueue(download())
        _ = await agents.resolveKind(proposal)
        XCTAssertEqual(agents.kind(of: proposal), .removeAssistantMade)
        await agents.rejectProposal(proposal.id)
        XCTAssertEqual(agents.kind(of: proposal), .filesOnMac, "nothing kept of it")
    }

    /// Choices that cannot be read may have been stricter than the defaults.
    func testUnreadableStoredPermissionsAskForEverything() throws {
        let defaults = try ownDefaults()
        defaults.set(Data("not permissions".utf8), forKey: "com.codebg.Verbinal.agents.changePermissions")
        XCTAssertEqual(AgentsService(proposals: InMemoryProposalStore(), defaults: defaults).permissions, .askForEverything)
        XCTAssertEqual(AgentsService(proposals: InMemoryProposalStore(), defaults: try ownDefaults()).permissions, .defaults)
    }

    /// A probe that runs until the test lets it, then fails as a job that would not pull does.
    private struct HeldFailingProbe: ProposalApplier {
        let kind = "discover_image_packages"
        let held: AsyncStream<Void>
        func apply(_ proposal: PendingProposal) async throws {
            for await _ in held {}
            throw ProposalApplyError.backendError("Probe job ended failed on CANFAR: Failed Error: ErrImagePull")
        }
    }

    func testABackgroundProbeReadsApplyingThenFailedWithItsReason() async throws {
        let store = InMemoryProposalStore()
        let agents = AgentsService(proposals: store, defaults: try ownDefaults())
        let (held, letGo) = AsyncStream<Void>.makeStream()
        defer { letGo.finish() }
        agents.register(appliers: [HeldFailingProbe(held: held)])
        let proposal = await store.enqueue(PendingProposal(
            toolName: "discover_image_packages", kind: "discover_image_packages", summary: "Probe x:1",
            payload: Data("{}".utf8), origin: .external(clientID: "t")))

        let running = Task { try await agents.applyProposal(proposal.id, by: .background) }
        try await eventually("the probe is applying") { await store.state(proposal.id) == .applying }
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: store, budget: ProposalBudget(limit: 9))
        let args = Data(#"{"id":"\#(proposal.id.uuidString)"}"#.utf8)
        guard case .data(let during) = await GetProposalStateTool().invoke(arguments: args, context: context) else { return XCTFail() }
        let duringJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: during) as? [String: Any])
        XCTAssertEqual(duringJSON["state"] as? String, "applying")
        XCTAssertNotNil(duringJSON["applyingSince"] as? String, "applying since when")

        letGo.finish()
        do {
            try await running.value
            XCTFail("the probe failed, and the apply says so")
        } catch ProposalApplyError.backendError(let why) {
            XCTAssertEqual(why, "Probe job ended failed on CANFAR: Failed Error: ErrImagePull")
        }
        guard case .data(let after) = await GetProposalStateTool().invoke(arguments: args, context: context) else { return XCTFail() }
        let afterJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: after) as? [String: Any])
        XCTAssertEqual(afterJSON["state"] as? String, "failed")
        XCTAssertEqual(afterJSON["failureReason"] as? String, "Probe job ended failed on CANFAR: Failed Error: ErrImagePull")
        XCTAssertNil(afterJSON["applyingSince"])
        XCTAssertEqual(agents.applyFailures[proposal.id], "Probe job ended failed on CANFAR: Failed Error: ErrImagePull")
    }
}
