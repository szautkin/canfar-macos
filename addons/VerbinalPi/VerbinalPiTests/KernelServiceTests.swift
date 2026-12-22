// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalPi

/// The kernel against a real interpreter; skipped where none is found.
final class KernelServiceTests: XCTestCase {

    private var kernel = KernelService()

    override func setUp() async throws {
        guard await PythonDiscoveryService.shared.resolvedPath() != nil else {
            throw XCTSkip("No Python 3 on this machine")
        }
        kernel = KernelService()
        try await kernel.start()
    }

    override func tearDown() async throws {
        await kernel.stop()
    }

    private func text(_ code: String) async throws -> String {
        try await kernel.execute(code: code, execCount: 1).outputs.map(\.text).joined()
    }

    func testARestartedKernelOutlivesTheOldOnesExit() async throws {
        let first = try await text("import os\nos.getpid()")
        await kernel.stop()
        try await kernel.start()
        // Wait until the old process has been reaped, so its exit has been heard.
        let old = try XCTUnwrap(pid_t(first))
        for _ in 0..<200 where KernelProcesses.contains(old) {
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertFalse(KernelProcesses.contains(old))
        let second = try await text("os_is_new = 'os' not in dir()\nos_is_new")
        XCTAssertEqual(second, "True")
    }

    func testRequestsMadeTogetherEachGetTheirOwnAnswer() async throws {
        let kernel = self.kernel
        async let slow = kernel.execute(code: "import time\ntime.sleep(0.3)\n'slow'", execCount: 1)
        async let quick = kernel.execute(code: "'quick'", execCount: 2)
        let answers = try await [slow, quick].map { $0.outputs.map(\.text).joined() }
        XCTAssertEqual(answers, ["'slow'", "'quick'"])
    }

    func testAKernelThatDiesMidCellSaysSoAndStartsAgain() async throws {
        do {
            _ = try await text("import os\nos._exit(1)")
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error is KernelError, "\(error)")
        }
        let state = await kernel.getState()
        XCTAssertEqual(state, .stopped)
        try await kernel.start()
        let answer = try await text("1 + 1")
        XCTAssertEqual(answer, "2")
    }

    func testACellLargerThanThePipeBufferRuns() async throws {
        let long = String(repeating: "a", count: 1_000_000)
        let answer = try await text("len('\(long)')")
        XCTAssertEqual(answer, "1000000")
    }

    func testAProbeThatHangsIsGivenUpOn() throws {
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).sh")
        try Data("#!/bin/sh\nexec sleep 30\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        defer { try? FileManager.default.removeItem(at: script) }
        let start = Date()
        XCTAssertFalse(PythonDiscoveryService.runsPython3(script.path, timeout: 0.5))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }
}
