// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

final class LocalFileNodeTests: XCTestCase {

    func testIsFITS() {
        let node = LocalFileNode(id: "/a.fits", name: "a.fits", url: URL(fileURLWithPath: "/a.fits"), isDirectory: false, fileSize: 100)
        XCTAssertTrue(node.isFITS)
    }

    func testIsFITSVariants() {
        for ext in ["fit", "fts", "fz"] {
            let node = LocalFileNode(id: "/a.\(ext)", name: "a.\(ext)", url: URL(fileURLWithPath: "/a.\(ext)"), isDirectory: false, fileSize: nil)
            XCTAssertTrue(node.isFITS, "\(ext) should be detected as FITS")
        }
    }

    func testNotebookIcon() {
        let node = LocalFileNode(id: "/nb.ipynb", name: "nb.ipynb", url: URL(fileURLWithPath: "/nb.ipynb"), isDirectory: false, fileSize: nil)
        XCTAssertEqual(node.icon, "doc.text")
    }

    func testPythonIcon() {
        let node = LocalFileNode(id: "/s.py", name: "s.py", url: URL(fileURLWithPath: "/s.py"), isDirectory: false, fileSize: nil)
        XCTAssertEqual(node.icon, "chevron.left.forwardslash.chevron.right")
    }

    func testMarkdownIcon() {
        let node = LocalFileNode(id: "/r.md", name: "r.md", url: URL(fileURLWithPath: "/r.md"), isDirectory: false, fileSize: nil)
        XCTAssertEqual(node.icon, "doc.richtext")
    }

    func testDefaultIcon() {
        let node = LocalFileNode(id: "/f.txt", name: "f.txt", url: URL(fileURLWithPath: "/f.txt"), isDirectory: false, fileSize: nil)
        XCTAssertEqual(node.icon, "doc")
    }

    func testDirectoryIcon() {
        let node = LocalFileNode(id: "/dir", name: "dir", url: URL(fileURLWithPath: "/dir"), isDirectory: true, fileSize: nil)
        XCTAssertEqual(node.icon, "folder.fill")
        XCTAssertFalse(node.isFITS)
    }

    func testFormattedSize() {
        let node = LocalFileNode(id: "/a", name: "a", url: URL(fileURLWithPath: "/a"), isDirectory: false, fileSize: 1048576)
        XCTAssertEqual(node.formattedSize, SharedFormatters.bytes(1_048_576))
        XCTAssertFalse(node.formattedSize.contains("1048576") || node.formattedSize.contains("1,048"), node.formattedSize)
    }

    func testSupportedExtensions() {
        XCTAssertTrue(LocalFileNode.supportedExtensions.contains("fits"))
        XCTAssertTrue(LocalFileNode.supportedExtensions.contains("ipynb"))
        XCTAssertTrue(LocalFileNode.supportedExtensions.contains("py"))
        XCTAssertFalse(LocalFileNode.supportedExtensions.contains("txt"))
    }
}

@MainActor
final class FileBrowserModelTests: XCTestCase {

    /// The person's own Downloads — in the sandbox, FileManager's is the
    /// container's link to it, which would not list (plan 30 F).
    func testInitDefaultsToDownloads() {
        let model = FileBrowserModel()
        XCTAssertEqual(model.rootURL, LocalFolderAccessStore.userFacingDownloadsRoot)
        XCTAssertEqual(model.currentURL, LocalFolderAccessStore.userFacingDownloadsRoot)
    }

    /// The QA pass: "Couldn't load this folder: The file "Downloads" couldn't
    /// be opened" — a link to a folder, listed as itself.
    func testALinkToAFolderLists() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fb-link-\(UUID().uuidString)", isDirectory: true)
        let real = dir.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("x".utf8).write(to: real.appendingPathComponent("sample.fits"))
        let link = dir.appendingPathComponent("Downloads")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let model = FileBrowserModel()
        model.currentURL = link
        await model.loadDirectory().value
        XCTAssertNil(model.listing.problem)
        XCTAssertEqual(model.nodes.map(\.name), ["sample.fits"])
    }

    func testCanGoUpAtRoot() {
        let model = FileBrowserModel()
        XCTAssertFalse(model.canGoUp)
    }

    func testLoadDirectoryPopulatesNodes() async throws {
        // Use a private temp folder — enumerating the real ~/Downloads can
        // hang on network/iCloud placeholders under xcodebuild.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fb-smoke-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("x".utf8).write(to: dir.appendingPathComponent("sample.fits"))

        let model = FileBrowserModel()
        model.currentURL = dir
        await model.loadDirectory().value
        XCTAssertNil(model.listing.problem)
        XCTAssertEqual(model.nodes.count, 1)
        XCTAssertEqual(model.nodes.first?.name, "sample.fits")
    }

    func testFilterTextFilters() {
        let model = FileBrowserModel()
        model.nodes = [
            LocalFileNode(id: "/a.fits", name: "galaxy.fits", url: URL(fileURLWithPath: "/a.fits"), isDirectory: false, fileSize: nil),
            LocalFileNode(id: "/b.py", name: "script.py", url: URL(fileURLWithPath: "/b.py"), isDirectory: false, fileSize: nil),
        ]
        model.filterText = "galaxy"
        XCTAssertEqual(model.filteredNodes.count, 1)
        XCTAssertEqual(model.filteredNodes.first?.name, "galaxy.fits")
    }

    func testShowOnlySupportedTypesFilters() {
        let model = FileBrowserModel()
        model.showOnlySupportedTypes = true
        model.nodes = [
            LocalFileNode(id: "/a.fits", name: "a.fits", url: URL(fileURLWithPath: "/a.fits"), isDirectory: false, fileSize: nil),
            LocalFileNode(id: "/b.txt", name: "b.txt", url: URL(fileURLWithPath: "/b.txt"), isDirectory: false, fileSize: nil),
            LocalFileNode(id: "/dir", name: "dir", url: URL(fileURLWithPath: "/dir"), isDirectory: true, fileSize: nil),
        ]
        let filtered = model.filteredNodes
        XCTAssertEqual(filtered.count, 2, "Should show .fits and directory, hide .txt")
    }

    /// A gzip of a FITS file is FITS, which Verbinal opens; a gzip of an archive is not (QA 76 V2).
    func testAGzipOfFITSIsFITS() {
        func node(_ name: String) -> LocalFileNode {
            LocalFileNode(id: "/\(name)", name: name, url: URL(fileURLWithPath: "/\(name)"), isDirectory: false, fileSize: nil)
        }
        XCTAssertTrue(node("1525350i.fits.gz").isFITS)
        XCTAssertEqual(node("1525350i.fits.gz").icon, "star.circle")
        XCTAssertFalse(node("templates.tar.gz").isFITS)
        let model = FileBrowserModel()
        model.showOnlySupportedTypes = true
        model.nodes = [node("1525350i.fits.gz"), node("templates.tar.gz")]
        XCTAssertEqual(model.filteredNodes.map(\.name), ["1525350i.fits.gz"])
    }

    // MARK: - Ticket 011: load error vs. empty folder

    func testUnreadableDirectorySetsLoadError() async {
        let model = FileBrowserModel()
        model.currentURL = URL(fileURLWithPath: "/does-not-exist-\(UUID().uuidString)")
        await model.loadDirectory().value
        XCTAssertNotNil(model.listing.problem, "an un-enumerable directory must say why, not look empty")
        XCTAssertTrue(model.nodes.isEmpty)
    }

    func testCleanLoadHasNoErrorAndListsFiles() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fb-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("a".utf8).write(to: dir.appendingPathComponent("a.fits"))
        try Data("b".utf8).write(to: dir.appendingPathComponent("b.txt"))

        let model = FileBrowserModel()
        model.currentURL = dir
        await model.loadDirectory().value

        XCTAssertNil(model.listing.problem)
        XCTAssertEqual(model.loadSkippedCount, 0)
        XCTAssertEqual(model.nodes.count, 2, "both readable files are listed in the raw node set")
    }

    func testIntoAFolderAndUpAgain() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fb-in-\(UUID().uuidString)", isDirectory: true)
        let inner = dir.appendingPathComponent("inner", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data("x".utf8).write(to: inner.appendingPathComponent("deep.fits"))

        let model = FileBrowserModel()
        model.rootURL = dir
        model.currentURL = dir
        await model.loadDirectory().value
        let folder = try XCTUnwrap(model.nodes.first { $0.name == "inner" })

        model.navigateInto(folder)
        try await eventually("the folder's files") { model.nodes.map(\.name) == ["deep.fits"] }
        XCTAssertTrue(model.canGoUp)
        model.goUp()
        try await eventually("back at the top") { model.nodes.map(\.name) == ["inner"] }
        XCTAssertFalse(model.canGoUp)
    }

    /// Up never passes where the browser starts, however its path is written.
    func testUpStopsAtTheRootThroughALink() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fb-up-\(UUID().uuidString)", isDirectory: true)
        let real = dir.appendingPathComponent("real", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let link = dir.appendingPathComponent("Downloads")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let model = FileBrowserModel()
        model.rootURL = link
        model.currentURL = real
        XCTAssertFalse(model.canGoUp)
        model.currentURL = URL(fileURLWithPath: "/")
        XCTAssertFalse(model.canGoUp)
    }
}
