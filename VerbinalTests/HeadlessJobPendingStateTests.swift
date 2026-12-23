// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Coverage for the pending-pod handling in `get_headless_job_logs`
/// and `get_headless_job_events`. F-2026-05-13-C from the QA report
/// — Skaha returns HTTP 404 while a job is Pending because no K8s
/// pod has been created yet, and the previous behaviour bubbled
/// that up as a generic `backendError`. The tools now catch the
/// 404 and surface a structured `state: "pending"` instead, or
/// `"gone"` once CANFAR no longer lists the job (plan 30 J1).
final class HeadlessJobPendingStateTests: XCTestCase {

    private func logs(_ error: Error, listed: Bool?) async throws -> GetHeadlessJobLogsTool.Output {
        let tool = GetHeadlessJobLogsTool(fetch: { _ in throw error }, isListed: { _ in listed })
        return try await tool.handle(.init(id: "j", since_bytes: 12), context: .test())
    }

    private func events(_ error: Error, listed: Bool?) async throws -> GetHeadlessJobEventsTool.Output {
        let tool = GetHeadlessJobEventsTool(fetch: { _ in throw error }, isListed: { _ in listed })
        return try await tool.handle(.init(id: "j"), context: .test())
    }

    /// A 404, with words or none, while the job is listed or cannot be asked after.
    func testA404IsPendingWhileTheJobIsListedOrUnknown() async throws {
        for (body, listed) in [("session abc not found", true), ("", nil)] as [(String, Bool?)] {
            let error = NetworkError.httpError(404, body)
            let log = try await logs(error, listed: listed)
            XCTAssertEqual(log.state, "pending")
            XCTAssertEqual(log.logs, "")
            XCTAssertEqual(log.nextOffset, 0, "the next poll reads from the start")
            XCTAssertFalse(log.upToDate)
            XCTAssertNil(log.note)
            let event = try await events(error, listed: listed)
            XCTAssertEqual(event.state, "pending")
            XCTAssertFalse(event.hasEvents)
            XCTAssertNil(event.note)
        }
    }

    func testA404ForAJobNoLongerListedIsGone() async throws {
        let log = try await logs(NetworkError.httpError(404, ""), listed: false)
        XCTAssertEqual(log.state, "gone")
        XCTAssertTrue(log.upToDate)
        XCTAssertEqual(log.note, HeadlessJobPresence.goneNote)
        let event = try await events(NetworkError.httpError(404, ""), listed: false)
        XCTAssertEqual(event.state, "gone")
        XCTAssertEqual(event.note, HeadlessJobPresence.goneNote)
    }

    /// A real failure must not collapse to pending: the pod may be running and
    /// crashing, and a caller must sign in again rather than poll.
    func testOtherFailuresAreBackendErrors() async {
        struct OtherFailure: Error {}
        let errors: [Error] = [NetworkError.httpError(500, "internal server error"), NetworkError.unauthorized,
                               OtherFailure()]
        for error in errors {
            await expectBackendError("logs, \(error)") { _ = try await self.logs(error, listed: true) }
            await expectBackendError("events, \(error)") { _ = try await self.events(error, listed: true) }
        }
    }

    private func expectBackendError(_ what: String, _ call: () async throws -> Void) async {
        do {
            try await call()
            XCTFail("\(what): expected a failure")
        } catch let failure as ToolFailureReason {
            if case .backendError = failure { return }
            XCTFail("\(what): \(failure)")
        } catch {
            XCTFail("\(what): \(error)")
        }
    }
}
