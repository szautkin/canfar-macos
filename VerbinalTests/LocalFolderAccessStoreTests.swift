// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

final class LocalFolderAccessStoreTests: XCTestCase {

    /// Sandboxed: the user's Downloads and the container's differ, and each
    /// maps to the other. Both roots given, so it runs on any host.
    func testUserFacingAndContainerDownloadsRoundTripWhenTheyDiffer() {
        let user = URL(fileURLWithPath: "/Users/someone/Downloads", isDirectory: true)
        let container = URL(fileURLWithPath: "/Users/someone/Library/Containers/app/Data/Downloads", isDirectory: true)
        let nestedUser = user.appendingPathComponent("shot.fits")
        let resolved = LocalFolderAccessStore.resolveSandboxPath(nestedUser, container: container, user: user)
        XCTAssertEqual(resolved.path, container.appendingPathComponent("shot.fits").path)
        XCTAssertEqual(
            LocalFolderAccessStore.userFacingPath(for: resolved, container: container, user: user),
            nestedUser.path)
    }

    /// Not sandboxed: one Downloads, and the mapping is a no-op.
    func testDownloadsPathsStayWhenThereIsOneRoot() {
        let user = URL(fileURLWithPath: "/Users/someone/Downloads", isDirectory: true)
        let nested = user.appendingPathComponent("verbinal-test.fits")
        XCTAssertEqual(LocalFolderAccessStore.resolveSandboxPath(nested, container: user, user: user).path, nested.path)
        XCTAssertEqual(LocalFolderAccessStore.userFacingPath(for: nested, container: user, user: user), nested.path)
    }

    func testNonDownloadsPathsPassThrough() {
        let other = URL(fileURLWithPath: "/tmp/verbinal-not-downloads")
        XCTAssertEqual(
            LocalFolderAccessStore.resolveSandboxPath(other).standardizedFileURL.path,
            other.standardizedFileURL.path)
        XCTAssertEqual(
            LocalFolderAccessStore.userFacingPath(for: other),
            other.standardizedFileURL.path)
    }

    func testExpandedTildeDownloadsIsUserFacingHome() {
        XCTAssertEqual(
            LocalFolderAccessStore.expandedPath("~/Downloads"),
            LocalFolderAccessStore.userFacingDownloadsRoot.path)
        XCTAssertEqual(
            LocalFolderAccessStore.expandedPath("~"),
            LocalFolderAccessStore.realUserHome().path)
    }

    func testCandidateURLsForTildeDownloadsIncludeUserFacingRoot() {
        let candidates = LocalFolderAccessStore.candidateURLs(for: "~/Downloads", isDirectory: true)
        let user = LocalFolderAccessStore.userFacingDownloadsRoot.standardizedFileURL.path
        XCTAssertTrue(
            candidates.contains { $0.standardizedFileURL.path == user },
            "~/Downloads must resolve to the real user Downloads, not a relative '~/Downloads' path")
    }

    func testReadableURLFindsExistingTempFile() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("verbinal-readable-\(UUID().uuidString).dat")
        FileManager.default.createFile(atPath: url.path, contents: Data([1, 2, 3]), attributes: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(
            LocalFolderAccessStore.readableURL(for: url.path, directory: false)?.standardizedFileURL.path,
            url.standardizedFileURL.path)
        XCTAssertNil(LocalFolderAccessStore.readableURL(for: url.path, directory: true))
    }

    /// Each grant opens its own folder's scope and no other's again, and each
    /// scope opened is closed.
    @MainActor
    func testAGrantStartsOnlyItsOwnFolder() throws {
        let suite = "folders-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(suite, isDirectory: true)
        let a = base.appendingPathComponent("a", isDirectory: true), b = base.appendingPathComponent("b", isDirectory: true)
        for folder in [a, b] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: base)
        }
        var started = 0, stopped = 0
        let store = LocalFolderAccessStore(defaults: defaults,
                                           scope: .init(start: { _ in started += 1; return true }, stop: { _ in stopped += 1 }))
        try store.remember(a)
        try store.remember(b)
        try store.remember(a)
        XCTAssertEqual(store.grantedRoots.count, 2)
        XCTAssertEqual(started - stopped, 2)
        for root in store.grantedRoots { store.revoke(root) }
        XCTAssertEqual(started, stopped)
    }
}
