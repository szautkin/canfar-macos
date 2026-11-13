// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Whether the compute session runs Verbinal's runner, said from the
/// heartbeat it writes — and, with it, which image runs (plan 62).
final class ComputeRunnerTests: XCTestCase {

    private let openscience = "images.canfar.net/astroai/openscience:latest"
    private let execution = "images.canfar.net/private-test/verbinal-execution:0.0.2"

    private func status(heartbeat: String?, user: String = "szautkin", ready: Bool = true,
                        version: String = "1.1.0") -> ComputeRunner.Status {
        .init(ready: ready, watcher_version: version, resolved_user: user, heartbeat_at: heartbeat)
    }

    private func date(_ text: String) -> Date { SharedFormatters.isoDate(text)! }

    /// The case seen live, 2026-11-13: a fit sent at 01:05 started a session
    /// on openscience, which has no runner; the heartbeat was the last
    /// verbinal-execution session's, from the day before. Minutes on, the
    /// session is said to have none, by its image.
    func testASessionOnAnImageWithNoRunnerIsSaidToHaveNone() {
        let session = Session.compute(id: "qqehpg7s", status: "Running", startedTime: "2026-11-13T01:05:56Z", image: openscience)
        let runner = ComputeRunner(session: session, status: status(heartbeat: "2026-11-12T19:19:13Z"),
                                   user: "szautkin", now: date("2026-11-13T01:10:00Z"))
        XCTAssertEqual(runner, .silent)
        let said = runner.said(image: openscience)
        XCTAssertTrue(said.contains("openscience:latest"), said)
        XCTAssertTrue(said.contains("Settings ▸ AI Compute"), said)
        XCTAssertFalse(said.contains("images.canfar.net"), "the image as a person reads it: \(said)")
    }

    func testARunnerThatAnswersSinceTheSessionStartedIsSaidWithItsVersion() {
        let session = Session.compute(id: "s", status: "Running", startedTime: "2026-11-12T13:30:00Z", image: execution)
        let runner = ComputeRunner(session: session, status: status(heartbeat: "2026-11-12T14:16:30Z"),
                                   user: "szautkin", now: date("2026-11-12T14:17:00Z"))
        XCTAssertEqual(runner, .answering(version: "1.1.0"))
        XCTAssertTrue(runner.said(image: execution).contains("verbinal-execution:0.0.2"))
        XCTAssertTrue(runner.said(image: execution).contains("1.1.0"))
    }

    /// A runner may take a while to say it is there: until the grace is
    /// over, a session not heard from is starting, not without one.
    func testANewSessionNotYetHeardFromIsStarting() {
        let started = "2026-11-13T01:05:56Z"
        let session = Session.compute(id: "s", status: "Running", startedTime: started, image: openscience)
        let early = date(started).addingTimeInterval(ComputeRunner.startupGrace - 1)
        XCTAssertEqual(ComputeRunner(session: session, status: nil, user: "szautkin", now: early), .starting)
        let late = date(started).addingTimeInterval(ComputeRunner.startupGrace + 1)
        XCTAssertEqual(ComputeRunner(session: session, status: nil, user: "szautkin", now: late), .silent,
                       "no heartbeat at all, long after the start")
        let pending = Session.compute(id: "p", status: "Pending", image: openscience)
        XCTAssertEqual(ComputeRunner(session: pending, status: nil, user: "szautkin", now: late), .starting)
    }

    /// A fresh heartbeat from before this session started is the last
    /// session's: it says nothing of this one.
    func testAHeartbeatFromBeforeTheSessionIsAnotherSessions() {
        let session = Session.compute(id: "s", status: "Running", startedTime: "2026-11-13T01:05:56Z", image: openscience)
        let runner = ComputeRunner(session: session, status: status(heartbeat: "2026-11-13T01:05:50Z"),
                                   user: "szautkin", now: date("2026-11-13T01:06:40Z"))
        XCTAssertEqual(runner, .starting)
        let later = ComputeRunner(session: session, status: status(heartbeat: "2026-11-13T01:05:50Z"),
                                  user: "szautkin", now: date("2026-11-13T01:05:56Z").addingTimeInterval(ComputeRunner.startupGrace + 1))
        XCTAssertEqual(later, .silent)
    }

    /// A heartbeat that stopped — the runner died, the session lives on.
    func testAHeartbeatThatStoppedIsSilent() {
        let session = Session.compute(id: "s", status: "Running", startedTime: "2026-11-12T10:00:00Z", image: execution)
        let now = date("2026-11-12T12:00:00Z")
        let stale = now.addingTimeInterval(-ComputeRunner.staleAfter - 1)
        let runner = ComputeRunner(session: session, status: status(heartbeat: SharedFormatters.iso8601.string(from: stale)),
                                   user: "szautkin", now: now)
        XCTAssertEqual(runner, .silent)
    }

    /// A runner that is not ready, or runs as someone else, takes nothing of this person's.
    func testARunnerNotReadyOrSomeoneElsesIsNotAnswering() {
        let session = Session.compute(id: "s", status: "Running", startedTime: "2026-11-12T10:00:00Z", image: execution)
        let now = date("2026-11-12T12:00:00Z")
        XCTAssertEqual(ComputeRunner(session: session, status: status(heartbeat: "2026-11-12T11:59:58Z", ready: false),
                                     user: "szautkin", now: now), .silent)
        XCTAssertEqual(ComputeRunner(session: session, status: status(heartbeat: "2026-11-12T11:59:58Z", user: "alice"),
                                     user: "szautkin", now: now), .silent)
    }

    func testNoLiveSessionSaysNothing() {
        let now = date("2026-11-12T12:00:00Z")
        XCTAssertEqual(ComputeRunner(session: nil, status: status(heartbeat: "2026-11-12T11:59:58Z"), user: "szautkin", now: now), .unknown)
        let gone = Session.compute(id: "g", status: "Succeeded", image: execution)
        XCTAssertEqual(ComputeRunner(session: gone, status: nil, user: "szautkin", now: now), .unknown)
        XCTAssertEqual(ComputeRunner.unknown.said(image: execution), "")
    }

    /// The watcher's file as it is on /arc today, read whole.
    func testTheHeartbeatFileAsTheWatcherWritesIt() throws {
        let text = #"{"ready": true, "watcher_version": "1.1.0", "pid": 10, "languages": ["python", "bash"], "poll_interval_ms": 1000, "resolved_home": "/arc/home/szautkin", "resolved_user": "szautkin", "state": "idle", "processed_count": 97, "current": null, "last_request": {"id": "analysis-20261112-141622-dc49", "status": "ok", "exit_code": 0, "finished_at": "2026-11-12T14:16:32Z"}, "last_error": null, "heartbeat_at": "2026-11-12T19:19:13Z", "started_at": "2026-11-08T19:19:48Z"}"#
        let read = try XCTUnwrap(ComputeRunner.Status.read(Data(text.utf8)))
        XCTAssertEqual(read, status(heartbeat: "2026-11-12T19:19:13Z"))
        XCTAssertNil(ComputeRunner.Status.read(Data("{\"ready\": tr".utf8)), "half-written: nothing said")
        XCTAssertEqual(ComputeRunner.statusPath, "\(RunCodeContract.execDir)/status.json")
    }
}
