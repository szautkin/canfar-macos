// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import XCTest
@testable import VerbinalKit

/// A call's timing verdict names the request that took the time.
final class CallTimingTests: XCTestCase {
    private let storage = RequestService(id: "canfar-storage", name: "CANFAR storage", host: "ws-uv.canfar.net")
    private let tap = RequestService(id: "cadc-tap", name: "the CADC archive search", host: "ws-cadc.canfar.net")
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private var next = 0

    private func record(_ service: RequestService, at offset: Double, took seconds: Double,
                        _ outcome: RequestOutcome = .ok) -> RequestLedger.Record {
        next += 1
        return RequestLedger.Record(id: next, service: service, started: start.addingTimeInterval(offset), timeout: 120,
                                    startedBy: .assistant, cause: Cause(),
                                    finished: start.addingTimeInterval(offset + seconds), outcome: outcome)
    }

    /// Handout 75's run, track A, A8: a sync of 41 s, one of whose storage
    /// requests took 20 s, was told as "CANFAR storage answered in 0.2 s",
    /// its last request.
    func testTheVerdictNamesTheSlowestRequestNotTheLast() {
        let records = [record(storage, at: 0, took: 0.3), record(storage, at: 1, took: 20),
                       record(storage, at: 22, took: 0.4), record(storage, at: 40, took: 0.2)]
        let (verdict, retry) = CallTiming.judge(records, failed: false, seconds: 41.4, now: start.addingTimeInterval(42))
        XCTAssertEqual(verdict, "CANFAR storage answered in 20 s: slow, but it answered (the slowest of 4 requests).")
        XCTAssertNil(retry)
    }

    func testTwoServicesAndOneRequestAreSaidAsBefore() {
        let now = start.addingTimeInterval(60)
        let two = [record(tap, at: 0, took: 12), record(storage, at: 13, took: 1)]
        XCTAssertEqual(CallTiming.judge(two, failed: false, seconds: 14, now: now).0,
                       "the CADC archive search answered in 12 s: slow, but it answered (the slowest of 2 requests to 2 services).")
        XCTAssertEqual(CallTiming.judge([record(tap, at: 0, took: 0.4)], failed: false, seconds: 0.5, now: now).0,
                       "the CADC archive search answered in 0.4 s.")
    }

    /// Two requests side by side are not one asked again: the one that failed is still told.
    func testAFailureBesideAnAnswerIsStillTold() {
        let records = [record(tap, at: 0, took: 5, .timedOut), record(tap, at: 1, took: 0.2)]
        let (verdict, retry) = CallTiming.judge(records, failed: true, seconds: 5, now: start.addingTimeInterval(6))
        XCTAssertTrue(verdict.contains("after 5.0 s"), verdict)
        XCTAssertNotNil(retry)
    }

    /// A request cancelled once another had answered is not "still being asked".
    func testACancelledRequestIsNotStillBeingAsked() {
        let records = [record(tap, at: 0, took: 1, .cancelled), record(storage, at: 0, took: 0.5)]
        XCTAssertFalse(CallTiming.judge(records, failed: false, seconds: 1, now: start.addingTimeInterval(2)).0
            .contains("still being asked"))
    }

    func testAFailedCallSaysItsFailureAndTheAdvice() {
        let now = start.addingTimeInterval(200)
        let one = CallTiming.judge([record(tap, at: 0, took: 120, .timedOut)], failed: true, seconds: 120, now: now)
        XCTAssertTrue(one.0.hasPrefix("the CADC archive search \(RequestOutcome.timedOut.meaning), after 2 min of its 120 s"), one.0)
        XCTAssertEqual(one.1, RequestOutcome.timedOut.retry)
        XCTAssertNotNil(one.1)

        let two = CallTiming.judge([record(tap, at: 0, took: 5, .timedOut), record(storage, at: 6, took: 1, .timedOut)],
                                   failed: true, seconds: 7, now: now)
        XCTAssertTrue(two.0.hasPrefix("CANFAR storage "), two.0)
        XCTAssertTrue(two.0.contains("; also the CADC archive search \(RequestOutcome.timedOut.meaning)"), two.0)
    }

    func testARequestStillWaitingIsSlowNotFailed() {
        next += 1
        let waiting = RequestLedger.Record(id: next, service: tap, started: start, timeout: 120, startedBy: .assistant,
                                           cause: Cause())
        let (verdict, retry) = CallTiming.judge([waiting], failed: true, seconds: 40, now: start.addingTimeInterval(40))
        XCTAssertEqual(verdict, "the CADC archive search had not answered after 40 s of its 120 s: "
                       + "it is slow, not failed. Retry later, or read get_session_log.")
        XCTAssertEqual(retry, .later)
    }

    func testAFailureInsideVerbinalIsSaidAsSuch() {
        let after = CallTiming.judge([record(tap, at: 0, took: 0.4)], failed: true, seconds: 1, now: start.addingTimeInterval(2))
        XCTAssertEqual(after.0, "the CADC archive search answered in 0.4 s. The call failed after it, inside Verbinal.")
        XCTAssertNil(after.1)
        XCTAssertEqual(CallTiming.judge([], failed: true, seconds: 1, now: start).0,
                       "It failed inside Verbinal, without asking CADC or CANFAR.")
        XCTAssertEqual(CallTiming.judge([], failed: false, seconds: 3, now: start).0,
                       "It took 3.0 s inside Verbinal, without asking CADC or CANFAR.")
        XCTAssertEqual(CallTiming.judge([], failed: false, seconds: 1, now: start).0, "It answered at once.")
    }

    /// A reply carries its timing when it asked a service, took 2 s or more, or failed.
    func testWhatIsWorthNoting() {
        func traced(_ result: ToolResult, seconds: Double, _ records: [RequestLedger.Record] = []) -> Bool {
            let trace = RequestTrace(parent: nil)
            records.forEach { trace.note($0) }
            return CallTiming.isWorthNoting(.init(result: result, seconds: seconds, trace: trace))
        }
        let ok = ToolResult.data(Data())
        XCTAssertFalse(traced(ok, seconds: 1.9))
        XCTAssertTrue(traced(ok, seconds: 2))
        XCTAssertTrue(traced(.failed(.backendError("no")), seconds: 0))
        XCTAssertTrue(traced(ok, seconds: 0, [record(tap, at: 0, took: 0.1)]))
    }

    func testDurationsAreSaidPlainly() {
        XCTAssertEqual(CallTiming.duration(0.4), "0.4 s")
        XCTAssertEqual(CallTiming.duration(9.94), "9.9 s")
        XCTAssertEqual(CallTiming.duration(59), "59 s")
        XCTAssertEqual(CallTiming.duration(60), "1 min")
        XCTAssertEqual(CallTiming.duration(185), "3 min 5 s")
        XCTAssertEqual(CallTiming.duration(3599), "59 min 59 s")
        XCTAssertEqual(CallTiming.duration(9.96), "10 s")
        XCTAssertEqual(CallTiming.duration(3600), "1 h")
        XCTAssertEqual(CallTiming.duration(3725), "1 h 2 min")
        XCTAssertEqual(CallTiming.duration(-1.2), "0.0 s")
        XCTAssertEqual(CallTiming.duration(.infinity), "0.0 s")
    }

    /// A request that failed, asked again and then answered, is judged by
    /// its answer: the time it took to fail is not an answer's.
    func testAFailureAskedAgainIsJudgedByItsAnswer() {
        let records = [record(tap, at: 0, took: 120, .timedOut), record(tap, at: 121, took: 1.5)]
        XCTAssertEqual(CallTiming.judge(records, failed: false, seconds: 123, now: start.addingTimeInterval(124)).0,
                       "the CADC archive search answered in 1.5 s.")
    }
}
