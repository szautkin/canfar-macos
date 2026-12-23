// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
@testable import Verbinal

/// Plan 36 2.2–2.3: the app keeps the sidecar naming its own server — after
/// a test host or a crashed run wrote another — and removes only its own.
@MainActor
final class SidecarKeeperTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("vb-keeper-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// What the sidecar names; nil when there is none. One that cannot be read fails the test.
    private func sidecar() throws -> String? {
        do { return try SocketSidecar.read(directories: [directory]) } catch SocketSidecar.Error.sidecarMissing { return nil }
    }
    /// In the test host's own temporary folder, as the app's socket is in its
    /// container: the sandboxed host may not bind in /tmp ("bind(): Operation
    /// not permitted", every full run until 2026-11-10). Under the socket
    /// path's 104 bytes.
    private func path(_ name: String) -> String {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("vb-\(name)-\(UUID().uuidString.prefix(8)).sock").path
        precondition(path.utf8.count <= 100, path)
        return path
    }

    func testItRewritesASidecarThatNamesASocketNobodyListensAt() throws {
        let mine = path("mine")
        let keeper = SidecarKeeper(directory: directory, interval: .seconds(3600))
        defer { keeper.stopped() }
        try keeper.serving(at: mine)
        XCTAssertEqual(try sidecar(), mine)

        // A test host, then gone.
        try SocketSidecar.write(socketPath: path("dead"), directory: directory)
        XCTAssertTrue(keeper.check())
        XCTAssertEqual(try sidecar(), mine)
    }

    func testItLeavesTheSidecarOfAnotherVerbinalThatListens() throws {
        let theirs = path("theirs")
        let server = SocketServer(socketPath: theirs)
        try server.start()
        defer { server.stop() }
        let keeper = SidecarKeeper(directory: directory, interval: .seconds(3600))
        defer { keeper.stopped() }
        try keeper.serving(at: path("mine"))
        try SocketSidecar.write(socketPath: theirs, directory: directory)
        XCTAssertFalse(keeper.check())
        XCTAssertEqual(try sidecar(), theirs)

        keeper.stopped()
        XCTAssertEqual(try sidecar(), theirs, "stopping removes only its own")
    }

    func testAFailedWriteLeavesNothingServed() {
        let keeper = SidecarKeeper(directory: directory.appendingPathComponent("absent"), interval: .seconds(3600))
        XCTAssertThrowsError(try keeper.serving(at: path("mine")))
        XCTAssertNil(keeper.socketPath)
    }

    func testStoppingRemovesItsOwnSidecar() throws {
        let keeper = SidecarKeeper(directory: directory, interval: .seconds(3600))
        defer { keeper.stopped() }
        try keeper.serving(at: path("mine"))
        keeper.stopped()
        XCTAssertNil(try sidecar())
    }
}
