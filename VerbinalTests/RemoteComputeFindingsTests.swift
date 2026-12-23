// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

@MainActor
final class RemoteComputeFindingsTests: XCTestCase {

    private var sessions = FakeComputeSessions()
    private var files = FakeComputeFiles()
    private var user = "me"
    private let image = "images.canfar.net/p/compute:1"

    private func service(runs: ComputeRunStore? = nil, tasks: TaskRegistry = TaskRegistry()) -> RemoteComputeService {
        RemoteComputeService(
            runs: runs ?? ComputeRunStore(persistence: nil), sessions: sessions, files: files,
            username: { [unowned self] in user }, configuration: { [image] in .init(image: image, cores: 2, ram: 8) },
            registryAuth: { nil }, pollInterval: .seconds(60), tasks: tasks)
    }

    private func request(_ id: String) -> RunCodeContract.Request {
        RunCodeContract.Request(id: id, language: "python", code: "print(1)", timeout_seconds: 60)
    }

    func testAnImageNamedWithoutItsRegistryIsTheSameImage() {
        let session = Session.compute(id: "s", status: "Running", image: image, ram: "8G", cores: "2")
        XCTAssertNil(ComputeDrift(session: session, configuration: .init(image: "p/compute:1", cores: 2, ram: 8)))
        XCTAssertNil(ComputeImageHistory.drift(running: image, chosen: "p/compute:1"))
    }

    func testAHeartbeatHalfWrittenIsNotARunnerGone() async {
        let session = Session.compute(id: "s", status: "Running", startedTime: "2026-01-01T00:00:00Z")
        files.put(ComputeRunner.statusPath, #"{"watch"#)
        let runner = await service().runner(on: session)
        XCTAssertEqual(runner, .unknown)
    }

    func testAResultMustSayHowItEndedAndOneTooLargeIsNotWaitedFor() {
        XCTAssertEqual(RunCodeContract.Fetched(Data("{}".utf8)), .incomplete)
        let cut = Data(("{\"stdout\":\"" + String(repeating: "a", count: RunCodeContract.maxResultBytes)).utf8)
        guard case .done(let result) = RunCodeContract.Fetched(cut) else { return XCTFail("waited for") }
        XCTAssertEqual(result.truncated, true)
    }

    func testAFailedSessionIsDeletedBeforeAnotherIsLaunched() async throws {
        sessions = FakeComputeSessions([.compute(id: "dead", status: "Failed"),
                                        .compute(id: "nb", status: "Failed", name: "mine", type: "notebook")])
        try await service().ensureSession()
        XCTAssertEqual(sessions.deleted, ["dead"])
        XCTAssertEqual(sessions.launched.count, 1)
    }

    func testTwoAskersAtOnceStartOneSession() async throws {
        let compute = service()
        async let first = compute.ensureSession()
        async let second = compute.ensureSession()
        _ = try await (first, second)
        XCTAssertEqual(sessions.launched.count, 1)
    }

    func testARunPastItsTimeWithHalfAResultIsClosed() async {
        let runs = ComputeRunStore(persistence: nil)
        runs.keep(ComputeRun(request("old"), author: .user, submittedAt: Date(timeIntervalSinceNow: -24 * 3600)))
        files.put(RunCodeContract.outPath(id: "old"), "{")
        await service(runs: runs).resumeWatching()
        XCTAssertEqual(runs.find("old")?.status, ComputeRun.noResult)
    }

    func testStoppingTheWatchTakesItsLineOffTheBar() async throws {
        let tasks = TaskRegistry()
        let compute = service(tasks: tasks)
        try await compute.submit(request("r1"), by: .user)
        XCTAssertEqual(tasks.runningCount, 1)
        compute.stopWatching()
        for _ in 0..<200 where tasks.runningCount > 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(tasks.runningCount, 0)
    }

    func testAnotherAccountsRunsAreNotShown() async throws {
        let compute = service()
        try await compute.submit(request("mine"), by: .user)
        compute.stopWatching()
        user = "someone-else"
        XCTAssertTrue(compute.history.isEmpty)
        XCTAssertNil(compute.run("mine"))
        user = "me"
        XCTAssertEqual(compute.history.map(\.id), ["mine"])
    }

    func testARunIsSelectedWhateverTheCaseAndReadAgainWhenWholeLater() async throws {
        let compute = service()
        try await compute.submit(request("abc"), by: .user)
        compute.stopWatching()
        files.put(RunCodeContract.outPath(id: "abc"), #"{"status":"ok","stdout":"1"}"#)
        _ = try await compute.fetchOut("abc")
        let model = RemoteComputeModel(service: compute)
        model.select("ABC")
        files.put(RunCodeContract.outPath(id: "abc"), "{")
        await model.loadOutput()
        guard case .unavailable = model.output else { return XCTFail("\(model.output)") }
        files.put(RunCodeContract.outPath(id: "abc"), #"{"status":"ok","stdout":"1"}"#)
        await model.tick()
        guard case .text(let stdout, _, _) = model.output else { return XCTFail("\(model.output)") }
        XCTAssertEqual(stdout, "1")
    }

    func testChoosingAnotherRunInTheSameStateReadsItsOutput() async throws {
        let compute = service()
        try await compute.submit(request("a"), by: .user)
        try await compute.submit(request("b"), by: .user)
        compute.stopWatching()
        let model = RemoteComputeModel(service: compute)
        model.select("a")
        let first = model.outputKey
        model.select("b")
        XCTAssertNotEqual(model.outputKey, first)
    }

    func testASessionWhoseRunnerIsStartingIsStillLookedAt() async {
        sessions = FakeComputeSessions([.compute(id: "s", status: "Running", startedTime: Date().ISO8601Format())])
        let model = RemoteComputeModel(service: service())
        await model.refresh()
        XCTAssertEqual(model.runner, .starting)
        XCTAssertTrue(model.isChanging)
    }
}
