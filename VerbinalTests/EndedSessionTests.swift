// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// A session that has ended — failed, expired, completed — holds no work.
/// CANFAR ends a session at its expiry and lists it as Failed until it is
/// deleted. It is said to be expired, and deleting it needs no permission
/// (the person, 2026-11-21). Stop on Remote Compute left an expired session
/// behind, as it deleted only a live one (QA 79 X2).
@MainActor
final class EndedSessionTests: XCTestCase {

    private let now = SharedFormatters.isoDate("2026-11-21T12:00:00Z")!

    private func context() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget())
    }

    private func out(status: String, expires: String) -> SessionOut {
        SessionOut(id: "s1", name: "nb", type: "notebook", status: status, image: "img", connectURL: "",
                   startedTime: "2026-11-17T12:00:00Z", expiresTime: expires, memoryAllocated: "", memoryUsage: "",
                   cpuAllocated: "", cpuUsage: "", gpuAllocated: "")
    }

    private func proposal(_ tool: String, payload: Data) -> PendingProposal {
        PendingProposal(toolName: tool, kind: tool, summary: "s", payload: payload, origin: .external(clientID: "t"))
    }

    // MARK: - What is said of a session

    func testEndedAndExpiredAreReadFromTheStatusAndTheExpiryTime() {
        XCTAssertTrue(SessionLife.hasEnded("Failed"))
        XCTAssertTrue(SessionLife.hasEnded("Succeeded"))
        XCTAssertTrue(SessionLife.hasEnded(" completed "))
        XCTAssertFalse(SessionLife.hasEnded("Running"))
        XCTAssertFalse(SessionLife.hasEnded("Pending"))
        XCTAssertFalse(SessionLife.hasEnded("Terminating"), "letting go of its work: not ended yet")

        XCTAssertTrue(SessionLife.isExpired("2026-11-21T11:59:59Z", now: now))
        XCTAssertTrue(SessionLife.isExpired("2026-11-20T02:24:35.123Z", now: now), "with a fraction, as CANFAR may write it")
        XCTAssertFalse(SessionLife.isExpired("2026-11-26T02:24:35Z", now: now))
        XCTAssertFalse(SessionLife.isExpired("", now: now), "no expiry time says nothing")
        XCTAssertFalse(SessionLife.isExpired("soon", now: now))
    }

    func testAnExpiredSessionIsSaidToBeExpiredAndHowItGoes() {
        let expired = ListSessionsTool.item(out(status: "Failed", expires: "2026-11-20T12:00:00Z"), now: now)
        XCTAssertEqual(expired.expired, true)
        XCTAssertTrue(expired.note?.contains("Expired at 2026-11-20T12:00:00Z") == true, expired.note ?? "no note")
        XCTAssertTrue(expired.note?.contains("needs no permission") == true)

        let failed = ListSessionsTool.item(out(status: "Failed", expires: "2026-11-26T12:00:00Z"), now: now)
        XCTAssertNil(failed.expired, "failed before its time: it is not expired")
        XCTAssertTrue(failed.note?.contains("get_session_events") == true, "where to read why it failed")

        let running = ListSessionsTool.item(out(status: "Running", expires: "2026-11-20T12:00:00Z"), now: now)
        XCTAssertNil(running.expired, "running is what CANFAR says; the expiry alone does not end it here")
        XCTAssertNil(running.note)
    }

    func testTheCardSaysExpiredForAFailedSessionPastItsTime() {
        func session(_ status: String, _ expires: String) -> Session {
            Session(from: SkahaSessionResponse(
                id: "s1", userid: nil, runAsUID: nil, runAsGID: nil, supplementalGroups: nil, image: "img",
                type: "notebook", status: status, name: "nb", startTime: "", expiryTime: expires, connectURL: "",
                requestedRAM: nil, requestedCPUCores: nil, requestedGPUCores: nil, ramInUse: nil, cpuCoresInUse: nil,
                isFixedResources: true))
        }
        XCTAssertEqual(SessionDisplay.localizedStatus(of: session("Failed", "2026-11-20T12:00:00Z"), now: now),
                       String(localized: "Expired"))
        XCTAssertEqual(SessionDisplay.localizedStatus(of: session("Failed", "2026-11-26T12:00:00Z"), now: now),
                       String(localized: "Failed"))
        XCTAssertEqual(SessionDisplay.localizedStatus(of: session("Running", "2026-11-26T12:00:00Z"), now: now),
                       String(localized: "Running"))
    }

    // MARK: - delete_session

    func testDeletingAnEndedSessionIsProposedAsEnded() async throws {
        let tool = DeleteSessionTool(lookup: { _ in .ended(status: "Failed", expired: true) })
        let plan = try await tool.plan(.init(id: "s1"), context: context())
        XCTAssertEqual(plan.summary, "Delete session s1, expired: it holds no work")
        XCTAssertEqual(try JSONDecoder().decode(DeleteSessionTool.Payload.self, from: plan.payload).ended, true)

        let live = try await DeleteSessionTool(lookup: { _ in .live }).plan(.init(id: "s2"), context: context())
        XCTAssertEqual(live.summary, "Terminate session s2")
        XCTAssertNil(try JSONDecoder().decode(DeleteSessionTool.Payload.self, from: live.payload).ended)

        let unasked = try await DeleteSessionTool(lookup: { _ in .unknown }).plan(.init(id: "s3"), context: context())
        XCTAssertNil(try JSONDecoder().decode(DeleteSessionTool.Payload.self, from: unasked.payload).ended,
                     "not asked: it is treated as live, to be safe")
    }

    /// QA 79 K-B3: an id CANFAR does not list waited in Pending.
    func testAnIdCANFARDoesNotListIsRefusedBeforeAnythingWaits() async {
        let tool = DeleteSessionTool(lookup: { _ in .notListed })
        do {
            _ = try await tool.plan(.init(id: "qa79-nosuch"), context: context())
            XCTFail("an id not on the account was proposed")
        } catch let reason as ToolFailureReason {
            guard case .unknownTarget(let words) = reason else { return XCTFail("\(reason)") }
            XCTAssertTrue(words.contains("qa79-nosuch"))
        } catch {
            XCTFail("\(error)")
        }
    }

    // MARK: - Applies at once

    func testAnEndedSessionsRemovalAppliesAtOnceWhateverTheSetting() throws {
        let ended = try JSONEncoder().encode(DeleteSessionTool.Payload(id: "s1", ended: true))
        let live = try JSONEncoder().encode(DeleteSessionTool.Payload(id: "s2"))
        for permissions in [ChangePermissions.defaults, .askForEverything] {
            XCTAssertTrue(ChangeCatalog.decision(for: proposal("delete_session", payload: ended), permissions: permissions).appliesAtOnce)
            XCTAssertTrue(ChangeCatalog.decision(for: proposal("stop_compute", payload: try JSONEncoder().encode(StopComputeTool.Payload(ended: true))),
                                                 permissions: permissions).appliesAtOnce)
        }
        XCTAssertFalse(ChangeCatalog.decision(for: proposal("delete_session", payload: live), permissions: .defaults).appliesAtOnce,
                       "a live session's delete waits, as stopping work does by default")
        XCTAssertFalse(ChangeCatalog.decision(for: proposal("stop_compute", payload: try JSONEncoder().encode(StopComputeTool.Payload())),
                                              permissions: .defaults).appliesAtOnce)
        XCTAssertNil(ChangeCatalog.endedSessionDecision(proposal("delete_vospace_node", payload: ended)),
                     "only a session's removal is read so")
        XCTAssertTrue(ChangeCatalog.toolRule("delete_session", permissions: .defaults)?.contains("already ended applies at once") == true)
    }

    // MARK: - Remote Compute

    func testStopDeletesAFailedComputeSessionToo() async throws {
        let sessions = FakeComputeSessions([.compute(id: "expired", status: "Failed"), .compute(id: "live", status: "Running"),
                                            .compute(id: "nb", status: "Failed", name: "mine", type: "notebook")])
        let compute = RemoteComputeService(
            runs: ComputeRunStore(persistence: nil), sessions: sessions, files: FakeComputeFiles(),
            username: { "u" }, configuration: { .init(image: "img", cores: 1, ram: 1) }, registryAuth: { nil })
        let onlyEndedWithALiveOne = await compute.onlyEndedSessions()
        XCTAssertFalse(onlyEndedWithALiveOne, "a live one is there: stopping stops work")
        let stopped = try await compute.stop()
        XCTAssertTrue(stopped)
        XCTAssertEqual(Set(sessions.deleted), ["expired", "live"], "the person's own notebook is not Remote Compute's")
    }

    func testStoppingOnlyAnEndedComputeSessionIsProposedAsEnded() async throws {
        let sessions = FakeComputeSessions([.compute(id: "expired", status: "Failed")])
        let compute = RemoteComputeService(
            runs: ComputeRunStore(persistence: nil), sessions: sessions, files: FakeComputeFiles(),
            username: { "u" }, configuration: { .init(image: "img", cores: 1, ram: 1) }, registryAuth: { nil })
        let onlyEnded = await compute.onlyEndedSessions()
        XCTAssertTrue(onlyEnded)
        let plan = try await StopComputeTool(endedOnly: { true }).plan(EmptyArgs(), context: context())
        XCTAssertEqual(try JSONDecoder().decode(StopComputeTool.Payload.self, from: plan.payload).ended, true)
        XCTAssertTrue(plan.summary.contains("holds no work"))
        let stopped = try await compute.stop()
        XCTAssertTrue(stopped, "the expired one was there, and is deleted")
        XCTAssertEqual(sessions.deleted, ["expired"])
        let afterwards = await compute.onlyEndedSessions()
        XCTAssertFalse(afterwards, "nothing left")
    }
}
