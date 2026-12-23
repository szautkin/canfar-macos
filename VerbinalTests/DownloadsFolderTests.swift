// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import os
import XCTest
@testable import Verbinal

/// One Downloads, one way of writing where it is (plan 19 F2, QA L9:
/// figure exports read as landing in the container's Downloads, other
/// files in ~/Downloads — the same folder through a link).
final class DownloadsFolderTests: XCTestCase {

    func testDownloadsIsWrittenWithoutTheContainersLink() {
        let url = DownloadsFolder.url
        XCTAssertEqual(url, url.resolvingSymlinksInPath())
        XCTAssertFalse(url.path.contains("/Library/Containers/"), url.path)
        XCTAssertEqual(url.lastPathComponent, "Downloads")
        let export = DownloadsFolder.timestampedURL(stem: "figure", ext: "pdf", at: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(export.deletingLastPathComponent(), url)
        XCTAssertTrue(export.lastPathComponent.hasPrefix("figure-") && export.pathExtension == "pdf")
    }

    /// A path kept through the container's link reads as the folder it is.
    func testAPathKeptThroughALinkReadsAsTheFolderItIs() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let real = root.appendingPathComponent("Downloads")
        let container = root.appendingPathComponent("Container")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: container.appendingPathComponent("Downloads").path,
                                                   withDestinationPath: "../Downloads")
        try Data("x".utf8).write(to: real.appendingPathComponent("fig.pdf"))
        XCTAssertEqual(DownloadsFolder.displayPath(container.appendingPathComponent("Downloads/fig.pdf").path),
                       real.appendingPathComponent("fig.pdf").path)
        XCTAssertEqual(DownloadsFolder.displayPath(""), "")
    }

    /// A name no file has is kept as given (plan 95 O2's gap check: the
    /// gate's oracle holds only that no file is written over).
    func testAFreeNameIsKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let incoming = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: incoming) }
        try Data("new".utf8).write(to: incoming)
        let landed = try DownloadsFolder.move(incoming, named: "results.csv", into: folder)
        XCTAssertEqual(landed.lastPathComponent, "results.csv")
        XCTAssertEqual(try String(contentsOf: landed, encoding: .utf8), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: incoming.path), "moved, not copied")
    }

    /// A file already there is the person's: kept, and the new one takes a
    /// timestamp — a VOSpace download replaced it (handout 31).
    func testAFileAlreadyThereIsKept() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("theirs".utf8).write(to: folder.appendingPathComponent("results.csv"))
        let incoming = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: incoming) }
        try Data("new".utf8).write(to: incoming)

        let landed = try DownloadsFolder.move(incoming, named: "results.csv", into: folder)
        XCTAssertNotEqual(landed.lastPathComponent, "results.csv")
        XCTAssertTrue(landed.lastPathComponent.hasPrefix("results-") && landed.pathExtension == "csv", landed.lastPathComponent)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("results.csv"), encoding: .utf8), "theirs")
        XCTAssertEqual(try String(contentsOf: landed, encoding: .utf8), "new")
    }

    /// Downloads that end together under one name are all kept, each under a name of its own.
    func testDownloadsOfOneNameAtOnceAreAllKept() throws {
        let racers = 4
        for round in 0..<60 {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let arriving = folder.appendingPathComponent("arriving"), landing = folder.appendingPathComponent("landing")
            for each in [arriving, landing] { try FileManager.default.createDirectory(at: each, withIntermediateDirectories: true) }
            defer { try? FileManager.default.removeItem(at: folder) }
            for n in 0..<racers { try Data("\(n)".utf8).write(to: arriving.appendingPathComponent("\(n)")) }
            let failures = OSAllocatedUnfairLock(initialState: [String]())
            DispatchQueue.concurrentPerform(iterations: racers) { n in
                do {
                    _ = try DownloadsFolder.move(arriving.appendingPathComponent("\(n)"), named: "m31.fits", into: landing)
                } catch {
                    failures.withLock { $0.append("\(error)") }
                }
            }
            XCTAssertEqual(failures.withLock { $0 }, [], "round \(round)")
            let kept = try FileManager.default.contentsOfDirectory(at: landing, includingPropertiesForKeys: nil)
                .map { try String(contentsOf: $0, encoding: .utf8) }
            XCTAssertEqual(kept.sorted(), (0..<racers).map(String.init), "round \(round)")
            // Once is enough to say so.
            if kept.count < racers { return }
        }
    }

    /// A name that can never be had, a link to nothing, ends in an error and not in trying for ever.
    func testANameThatCannotBeHadIsAnError() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let incoming = folder.appendingPathComponent("incoming")
        try Data("x".utf8).write(to: incoming)
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("m31.fits").path,
                                                   withDestinationPath: "nothing")
        XCTAssertThrowsError(try DownloadsFolder.move(incoming, named: "m31.fits", into: folder))
        XCTAssertTrue(FileManager.default.fileExists(atPath: incoming.path), "the download is still there")
    }

    /// A download no longer there is an error that says so, not a file said to have landed.
    func testAFileThatIsGoneIsAnError() {
        let gone = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertThrowsError(try DownloadsFolder.move(gone, named: gone.lastPathComponent, into: FileManager.default.temporaryDirectory)) {
            XCTAssertEqual(($0 as? CocoaError)?.code, .fileNoSuchFile, "said as it is, not as a name taken: \($0)")
        }
    }

    /// A number goes before both extensions of a compressed file.
    func testACompressedFileKeepsItsExtensions() {
        XCTAssertEqual(DownloadsFolder.unusedName("m31.fits.gz") { $0 == "m31.fits.gz" }, "m31-2.fits.gz")
        XCTAssertEqual(DownloadsFolder.unusedName("cube.fits.fz") { $0 == "cube.fits.fz" }, "cube-2.fits.fz")
        XCTAssertEqual(DownloadsFolder.unusedName("run.v2.gz") { $0 == "run.v2.gz" }, "run.v2-2.gz")
    }

    /// A "/" in a name (a target's) is part of the file's name, never a folder.
    func testASlashInANameStaysInTheFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let incoming = folder.appendingPathComponent("incoming")
        try Data("x".utf8).write(to: incoming)

        let landed = try DownloadsFolder.move(incoming, named: "../C/2023 A3.csv", into: folder)

        XCTAssertEqual(landed.lastPathComponent, ".._C_2023 A3.csv")
        XCTAssertEqual(landed.deletingLastPathComponent().resolvingSymlinksInPath(), folder.resolvingSymlinksInPath())
        XCTAssertEqual(DownloadsFolder.timestampedURL(stem: "C/2023", ext: "pdf").deletingLastPathComponent(),
                       DownloadsFolder.url)
    }
}
