// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Coverage for the explicit AI-Remote-Compute lifecycle tools
/// (`start_compute` / `stop_compute`) layered on top of the lazy
/// `run_code`. Mirrors `RunCodeToolTests`: pure plan/clamp logic where
/// possible, plus an applier path exercised against a `SessionService`
/// stubbed over `MockURLProtocol` (no real network). The session-name
/// and reuse-decision literals are single-sourced in `RunCodeContract`.
final class ComputeLifecycleToolsTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private func ctx() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "test"),
                      proposals: InMemoryProposalStore(),
                      budget: ProposalBudget(limit: 9))
    }

    private func argsData(_ dict: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: dict)
    }

    private let setImage: @Sendable () -> String = { "images.canfar.net/p/verbinal-compute:1.0" }

    // MARK: - RunCodeContract resource clamping (pure)

    func testClampCoresFloorAndCeiling() {
        XCTAssertEqual(RunCodeContract.clampCores(0), 1, "0 (shared pool) clamps up to the 1-core floor")
        XCTAssertEqual(RunCodeContract.clampCores(-5), 1)
        XCTAssertEqual(RunCodeContract.clampCores(4), 4)
        XCTAssertEqual(RunCodeContract.clampCores(9999), RunCodeContract.maxCores)
    }

    func testClampRamFloorAndCeiling() {
        XCTAssertEqual(RunCodeContract.clampRam(0), 1)
        XCTAssertEqual(RunCodeContract.clampRam(8), 8)
        XCTAssertEqual(RunCodeContract.clampRam(9999), RunCodeContract.maxRam)
    }

    // MARK: - start_compute (write / plan)

    func testStartDisabledWhenImageUnset() async {
        let tool = StartComputeTool(resolveImage: { "" }, resolveResources: { (2, 4) })
        let r = await tool.invoke(arguments: argsData([:]), context: ctx())
        guard case .failed(let reason) = r else { return XCTFail("expected .failed, got \(r)") }
        XCTAssertEqual(reason.auditTag, "invalidArgument")
    }

    func testStartUsesSettingsDefaultWhenNoArgs() async throws {
        // No cores/ram args → the Settings-resolved default is used.
        let tool = StartComputeTool(resolveImage: setImage, resolveResources: { (4, 16) })
        let r = await tool.invoke(arguments: argsData([:]), context: ctx())
        guard case .proposed(let p) = r else { return XCTFail("expected .proposed, got \(r)") }
        XCTAssertEqual(p.kind, "start_compute")
        let payload = try JSONDecoder().decode(StartComputeTool.Payload.self, from: p.payload)
        XCTAssertEqual(payload.cores, 4)
        XCTAssertEqual(payload.ram, 16)
        XCTAssertEqual(payload.image, "images.canfar.net/p/verbinal-compute:1.0")
    }

    func testStartArgsOverrideSettingsDefault() async throws {
        // Agent-supplied size wins over the configured default.
        let tool = StartComputeTool(resolveImage: setImage, resolveResources: { (1, 1) })
        let r = await tool.invoke(arguments: argsData(["cores": 8, "ram": 32]), context: ctx())
        guard case .proposed(let p) = r else { return XCTFail("expected .proposed") }
        let payload = try JSONDecoder().decode(StartComputeTool.Payload.self, from: p.payload)
        XCTAssertEqual(payload.cores, 8)
        XCTAssertEqual(payload.ram, 32)
    }

    func testStartClampsOutOfRangeArgs() async throws {
        let tool = StartComputeTool(resolveImage: setImage, resolveResources: { (1, 1) })
        let r = await tool.invoke(arguments: argsData(["cores": 9999, "ram": 0]), context: ctx())
        guard case .proposed(let p) = r else { return XCTFail("expected .proposed") }
        let payload = try JSONDecoder().decode(StartComputeTool.Payload.self, from: p.payload)
        XCTAssertEqual(payload.cores, RunCodeContract.maxCores, "over-cap cores clamp to the ceiling")
        XCTAssertEqual(payload.ram, 1, "0 GB clamps up to the 1-GB floor")
    }

    func testStartSummarySurfacesSize() async throws {
        let tool = StartComputeTool(resolveImage: setImage, resolveResources: { (2, 8) })
        let r = await tool.invoke(arguments: argsData([:]), context: ctx())
        guard case .proposed(let p) = r else { return XCTFail("expected .proposed") }
        XCTAssertTrue(p.summary.contains("2 cores"))
        XCTAssertTrue(p.summary.contains("8 GB"))
        XCTAssertTrue(p.summary.contains(RunCodeContract.sessionName))
    }

    // MARK: - stop_compute (write / plan)

    func testStopProducesEmptyPayloadProposal() async throws {
        let tool = StopComputeTool()
        let r = await tool.invoke(arguments: argsData([:]), context: ctx())
        guard case .proposed(let p) = r else { return XCTFail("expected .proposed, got \(r)") }
        XCTAssertEqual(p.kind, "stop_compute")
        XCTAssertTrue(p.summary.contains(RunCodeContract.sessionName))
        // Empty-object payload decodes cleanly.
        _ = try JSONDecoder().decode(StopComputeTool.Payload.self, from: p.payload)
    }

    // MARK: - stop_compute applier (over a stubbed SessionService)

    /// One session JSON object as Skaha returns it. Only the fields
    /// `Session(from:)` requires are populated.
    private func sessionJSON(id: String, type: String, name: String, status: String) -> String {
        """
        {"id":"\(id)","image":"images.canfar.net/p/verbinal-compute:1.0",
         "type":"\(type)","status":"\(status)","name":"\(name)",
         "startTime":"2026-06-05T00:00:00Z","expiryTime":"2026-06-05T08:00:00Z",
         "connectURL":"https://example.invalid/\(id)"}
        """
    }

    private func makeService() -> SessionService {
        SessionService(network: NetworkClient(session: MockURLProtocol.mockSession()),
                       confirmation: (attempts: 2, interval: .milliseconds(1)))
    }

    /// Stopping as the app does: through the remote-compute service over `service`.
    @MainActor
    private func stopper(_ service: SessionService) -> @Sendable (Bool) async throws -> Bool {
        let compute = RemoteComputeService(
            runs: ComputeRunStore(persistence: nil), sessions: service, files: FakeComputeFiles(),
            username: { "u" }, configuration: { .init(image: "img", cores: 1, ram: 1) }, registryAuth: { nil })
        return { try await compute.stop(endedOnly: $0) }
    }

    private func makeProposal(kind: String) -> PendingProposal {
        PendingProposal(
            toolName: kind, kind: kind, summary: "test",
            payload: try! JSONEncoder().encode(StopComputeTool.Payload()),
            origin: .external(clientID: "test"))
    }

    @MainActor
    func testStopNoOpsWhenNoMatchingSession() async throws {
        let service = makeService()
        let activity = AgentActivityStore(fileName: temporaryStoreName("stop-noop"))
        let deleteHit = Locked(false)
        // getSessions returns only a NON-matching session → no delete.
        MockURLProtocol.requestHandler = { request in
            let method = request.httpMethod ?? "GET"
            if method == "DELETE" { deleteHit.set(true) }
            let body = "[\(self.sessionJSON(id: "other", type: "notebook", name: "mynb", status: "running"))]"
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(body.utf8))
        }
        let applier = StopComputeApplier(stop: stopper(service), activity: activity)
        try await applier.apply(makeProposal(kind: "stop_compute"))
        XCTAssertFalse(deleteHit.value, "no matching compute instance → must not call deleteSession")
    }

    /// Skaha with one compute session, listed until it is deleted; the id deleted.
    private func oneSession(id: String, status: String, deleteAnswers: Int = 200) -> Locked<String?> {
        let deletedID = Locked<String?>(nil)
        let listed = "[\(sessionJSON(id: id, type: RunCodeContract.sessionType, name: RunCodeContract.sessionName, status: status))]"
        MockURLProtocol.requestHandler = { request in
            var code = 200
            var body = ""
            if request.httpMethod == "DELETE" {
                // Last path component is the session id Skaha deletes.
                deletedID.set(request.url?.lastPathComponent)
                code = deleteAnswers
            } else {
                // Deleted, CANFAR lists it no more — the delete is checked (plan 23 aside).
                body = deletedID.value == nil || deleteAnswers != 200 ? listed : "[]"
            }
            let resp = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            return (resp, Data(body.utf8))
        }
        return deletedID
    }

    @MainActor
    func testStopDeletesWhenRunningInstanceExists() async throws {
        let activity = AgentActivityStore(fileName: temporaryStoreName("stop-del"))
        let deletedID = oneSession(id: "vc-1", status: "running")
        let applier = StopComputeApplier(stop: stopper(makeService()), activity: activity)
        try await applier.apply(makeProposal(kind: "stop_compute"))
        XCTAssertEqual(deletedID.value, "vc-1", "a running verbinal-compute instance must be deleted by id")
        XCTAssertEqual(activity.entries.count, 1)
    }

    @MainActor
    func testStopDeletesWhenPendingInstanceExists() async throws {
        // `pending` (still provisioning) counts as a matching instance.
        let activity = AgentActivityStore(fileName: temporaryStoreName("stop-pend"))
        let deletedID = oneSession(id: "vc-2", status: "pending")
        let applier = StopComputeApplier(stop: stopper(makeService()), activity: activity)
        try await applier.apply(makeProposal(kind: "stop_compute"))
        XCTAssertEqual(deletedID.value, "vc-2")
    }

    /// A delete Skaha refuses is a failed stop, and nothing says it was applied.
    @MainActor
    func testAStopThatSkahaRefusesFails() async {
        let activity = AgentActivityStore(fileName: temporaryStoreName("stop-refused"))
        let deletedID = oneSession(id: "vc-4", status: "running", deleteAnswers: 500)
        let applier = StopComputeApplier(stop: stopper(makeService()), activity: activity)
        do {
            try await applier.apply(makeProposal(kind: "stop_compute"))
            XCTFail("the delete was answered 500")
        } catch {}
        XCTAssertEqual(deletedID.value, "vc-4", "the delete was asked")
        XCTAssertTrue(activity.entries.isEmpty)
    }

    // MARK: - start_compute applier

    private func startProposal() throws -> PendingProposal {
        PendingProposal(
            toolName: "start_compute", kind: "start_compute", summary: "test",
            payload: try JSONEncoder().encode(StartComputeTool.Payload(cores: 4, ram: 16, image: "images.canfar.net/p/c:1")),
            origin: .external(clientID: "test"))
    }

    @MainActor
    func testStartLaunchesWhatWasProposedAndSaysIt() async throws {
        let activity = AgentActivityStore(fileName: temporaryStoreName("start"))
        let asked = Locked<RemoteComputeService.Configuration?>(nil)
        let applier = StartComputeApplier(ensure: { launch in
            asked.set(launch)
            return .launched(cores: launch.cores, ram: launch.ram)
        }, activity: activity)
        let result = try await applier.applyReturningResult(try startProposal())
        XCTAssertEqual(asked.value?.image, "images.canfar.net/p/c:1")
        XCTAssertEqual(asked.value?.cores, 4)
        XCTAssertEqual(asked.value?.ram, 16)
        let sentence = ComputeStart.launched(cores: 4, ram: 16).sentence
        XCTAssertEqual(try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: result).note, sentence)
        XCTAssertEqual(activity.entries.count, 1)
    }

    @MainActor
    func testAStartThatFailsIsSaidAsOne() async throws {
        let activity = AgentActivityStore(fileName: temporaryStoreName("start-failed"))
        let applier = StartComputeApplier(ensure: { _ in throw NetworkError.httpError(500, "boom") }, activity: activity)
        do {
            try await applier.apply(try startProposal())
            XCTFail("the launch failed")
        } catch ProposalApplyError.backendError(let why) {
            XCTAssertTrue(why.hasPrefix("start_compute: "), why)
        }
        XCTAssertTrue(activity.entries.isEmpty)
    }

    /// Planned when only an ended session was there, so applied without the
    /// person's leave: one started since must survive it.
    @MainActor
    func testAnEndedOnlyStopLeavesALiveSessionAlone() async throws {
        let service = makeService()
        let activity = AgentActivityStore(fileName: temporaryStoreName("stop-ended"))
        let deleteHit = Locked(false)
        MockURLProtocol.requestHandler = { request in
            if request.httpMethod == "DELETE" { deleteHit.set(true) }
            let body = "[\(self.sessionJSON(id: "vc-3", type: RunCodeContract.sessionType, name: RunCodeContract.sessionName, status: "running"))]"
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(body.utf8))
        }
        let proposal = PendingProposal(
            toolName: "stop_compute", kind: "stop_compute", summary: "test",
            payload: try JSONEncoder().encode(StopComputeTool.Payload(ended: true)),
            origin: .external(clientID: "test"))
        try await StopComputeApplier(stop: stopper(service), activity: activity).apply(proposal)
        XCTAssertFalse(deleteHit.value)
    }

    @MainActor
    func testAnExpiredSignInIsSaidAsOne() {
        for error in [NetworkError.unauthorized, .httpError(401, ""), .httpError(403, "")] {
            guard case .authRequired = AppState.computeFailure(error, doing: "get_compute_state") else {
                return XCTFail("\(error)")
            }
        }
    }
}
