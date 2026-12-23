// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import XCTest
@testable import VerbinalKit

/// Plan 23 C: every change recorded once, by the one who makes it, with
/// who, why and how it ended.
final class ChangeLogTests: XCTestCase {

    /// A log and what it heard.
    final class Heard: @unchecked Sendable {
        let log = ChangeLog()
        private let lock = NSLock()
        private var list: [Change] = []
        init() { log.observe { [weak self] change in self?.lock.withLock { self?.list.append(change) } } }
        var changes: [Change] { lock.withLock { list } }
    }

    private struct Refused: LocalizedError {
        var errorDescription: String? { "the platform refused" }
    }

    private func proposal(_ kind: String, _ summary: String, why: String? = nil) -> PendingProposal {
        PendingProposal(toolName: kind, kind: kind, summary: summary, payload: Data(),
                        origin: .external(clientID: "test/1"), requestID: UUID(), why: why, session: UUID())
    }

    func testAChangeIsRecordedWithWhoWhyAndHowItEnded() async throws {
        let heard = Heard()
        let cause = Cause(why: "the rule")
        await Initiator.$current.withValue(.app) {
            await Cause.$current.withValue(cause) {
                await heard.log.run("delete_session", "session q9p87ajc") { }
            }
        }
        let change = try XCTUnwrap(heard.changes.first)
        XCTAssertEqual(change.kind, "delete_session")
        XCTAssertEqual(change.verb, "deleted")
        XCTAssertEqual(change.sentence, "Deleted session q9p87ajc")
        XCTAssertEqual(change.outcome, .done)
        XCTAssertEqual(change.startedBy, .app)
        XCTAssertEqual(change.cause, cause)
        XCTAssertNil(change.failure)
    }

    func testAFailedChangeSaysWhyAndStillThrows() async {
        let heard = Heard()
        do {
            try await heard.log.run("launch_session", "notebook session x") { throw Refused() }
            XCTFail("the error goes on")
        } catch {
            XCTAssertTrue(error is Refused, "the change's own error: \(error)")
        }
        XCTAssertEqual(heard.changes.first?.outcome, .failed)
        XCTAssertEqual(heard.changes.first?.failure, "the platform refused")
    }

    func testAnApplyFailureSaysItsOwnMessage() async {
        let heard = Heard()
        do {
            try await heard.log.run("renew_session", "session x") { throw ProposalApplyError.backendError("no such session x") }
            XCTFail("the error goes on")
        } catch {
            XCTAssertEqual((error as? ProposalApplyError)?.message, "no such session x", "\(error)")
        }
        XCTAssertEqual(heard.changes.first?.outcome, .failed)
        XCTAssertEqual(heard.changes.first?.failure, "no such session x")
    }

    func testAStoppedChangeIsCancelledNotFailed() async {
        let heard = Heard()
        do {
            try await heard.log.run("download_observation", "observation x") { throw CancellationError() }
            XCTFail("the cancellation goes on")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertEqual(heard.changes.first?.outcome, .cancelled)
        XCTAssertNil(heard.changes.first?.failure)
    }

    /// An assistant's change is recorded where it is applied — its summary,
    /// its why, who applied it — and its owner does not record it again.
    func testAnAppliedProposalIsRecordedOnceWithItsWhyAndWhoApplied() async throws {
        let heard = Heard()
        let delete = proposal("delete_session", "Delete session q9p87ajc", why: "throwaway from the QA pass")
        await heard.log.applying(delete, by: .person) {
            await heard.log.run("delete_session", "session q9p87ajc") { }
            heard.log.done("delete_session", "session q9p87ajc")
        }
        XCTAssertEqual(heard.changes.count, 1, "once")
        let change = try XCTUnwrap(heard.changes.first)
        XCTAssertEqual(change.sentence, "Deleted session q9p87ajc")
        XCTAssertEqual(change.cause.why, "throwaway from the QA pass")
        XCTAssertEqual(change.cause.proposal, delete.id)
        XCTAssertEqual(change.cause.appliedBy, .person)
        XCTAssertEqual(change.cause.call, delete.requestID)
    }

    func testAChangeKnowsTheTaskThatTrackedIt() async throws {
        let heard = Heard()
        await Cause.$current.withValue(Cause(task: 7)) {
            await heard.log.run("download_observation", "observation x") { }
        }
        heard.log.done("launch_headless_job", "batch job y", task: 9)
        XCTAssertEqual(heard.changes.map(\.task), [7, 9])
    }

    // MARK: - Verbs

    func testTheVerbComesFromTheKindsOwnWords() {
        XCTAssertEqual(ChangeVerb.of(kind: "delete_session"), "deleted")
        XCTAssertEqual(ChangeVerb.of(kind: "bulk_update_observation_notes"), "updated")
        XCTAssertEqual(ChangeVerb.of(kind: "vospace_mkdir"), "made")
        XCTAssertEqual(ChangeVerb.of(kind: "discover_image_packages"), "inspected")
        XCTAssertEqual(ChangeVerb.of(kind: "run_code"), "ran")
        XCTAssertNil(ChangeVerb.of(kind: "frobnicate_widget"))
    }

    private func assertSaid(_ summary: String, kind: String, _ verb: String, _ object: String, _ message: String = "",
                            file: StaticString = #filePath, line: UInt = #line) {
        let said = ChangeVerb.said(summary, kind: kind)
        XCTAssertEqual(said.verb, verb, message, file: file, line: line)
        XCTAssertEqual(said.object, object, message, file: file, line: line)
    }

    func testASummaryBecomesTheObjectOfItsVerb() {
        assertSaid("Delete session q9p87ajc", kind: "delete_session", "deleted", "session q9p87ajc")
        assertSaid("Download 5 observations from JWST", kind: "download_observations_bulk", "downloaded", "5 observations from JWST")
        assertSaid("M31 to Research", kind: "save_observation_to_research", "saved", "M31 to Research",
                      "kept whole, with its kind's verb, when it starts with none")
    }

    /// A summary's own verb, not its kind's before the whole summary: the log
    /// read "Deleted Terminate session x", "Made Create VOSpace folder: /a"
    /// (QA 81).
    func testASummarysOwnVerbIsTheOneSaid() {
        let cases: [(String, String, String)] = [
            ("Terminate session q9p87ajc", "delete_session", "Terminated session q9p87ajc"),
            ("Create VOSpace folder: /a", "vospace_mkdir", "Created VOSpace folder: /a"),
            ("Empty Recent Launches on this Mac", "clear_recent_launches", "Emptied Recent Launches on this Mac"),
            ("Forget every image looked into", "clear_image_manifests", "Forgot every image looked into"),
            ("Delete the ended verbinal-compute session", "stop_compute", "Deleted the ended verbinal-compute session"),
            ("Override the advertised description of 'x'", "set_tool_description", "Overrode the advertised description of 'x'"),
            ("Update workflow step 2", "set_workflow_step", "Updated workflow step 2"),
        ]
        for (summary, kind, line) in cases {
            let said = ChangeVerb.said(summary, kind: kind)
            let change = Change(kind: kind, verb: said.verb, what: said.object, startedBy: .assistant,
                                cause: Cause(), started: Date(), finished: Date(), outcome: .done, failure: nil, task: nil)
            XCTAssertEqual(change.sentence, line)
        }
    }

    func testAFailureOfAToolOrASwiftErrorIsSaidInWords() async {
        let heard = Heard()
        try? await heard.log.run("delete_session", "x") { throw ToolFailureReason.backendError("CANFAR did not answer") }
        XCTAssertEqual(heard.changes.first?.failure, "CANFAR did not answer")
    }
}
