// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

/// Ticket 005: DownloadService's actor-isolated file helpers (`fileSize`,
/// `deleteFile`). (Ticket 006 extends this suite with DataLink-fallback and
/// filename-extraction tests.)
final class DownloadServiceTests: XCTestCase {

    func testFileSizeReturnsByteCount() async throws {
        let service = DownloadService()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-size-\(UUID().uuidString).bin")
        try Data(repeating: 0x41, count: 1234).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let size = await service.fileSize(at: url)
        XCTAssertEqual(size, 1234)
    }

    func testFileSizeNilForMissingFile() async {
        let service = DownloadService()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-missing-\(UUID().uuidString).bin")
        let size = await service.fileSize(at: url)
        XCTAssertNil(size)
    }

    func testDeleteFileRemovesThenIsIdempotent() async throws {
        let service = DownloadService()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-del-\(UUID().uuidString).bin")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        try await service.deleteFile(at: url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))

        // A second delete on a now-missing file must not throw.
        try await service.deleteFile(at: url)
    }

    // MARK: - Ticket 051: logged (non-throwing) deletion

    func testDeleteFileLoggingFailureRemovesExistingFileAndReportsSuccess() async throws {
        let service = DownloadService()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-log-del-\(UUID().uuidString).bin")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        let ok = await service.deleteFileLoggingFailure(at: url)
        XCTAssertTrue(ok, "successful deletion reports success")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testDeleteFileLoggingFailureIsNoOpForMissingFile() async {
        let service = DownloadService()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dl-log-missing-\(UUID().uuidString).bin")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))

        // A missing file is a no-op (fileExists guard) and must not throw or
        // report failure — it returns success without logging a warning.
        let ok = await service.deleteFileLoggingFailure(at: url)
        XCTAssertTrue(ok, "deleting a non-existent file is a successful no-op")
    }

    /// A delete the system refuses is reported, and the file is still there.
    func testDeleteFileLoggingFailureReportsARefusal() async throws {
        try XCTSkipIf(geteuid() == 0, "root may delete from a folder it may not write")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dl-locked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            try? FileManager.default.removeItem(at: folder)
        }
        let url = folder.appendingPathComponent("a.bin")
        try Data("x".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)

        let ok = await DownloadService().deleteFileLoggingFailure(at: url)
        XCTAssertFalse(ok)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: - Ticket 006: filename sanitization (path-traversal guard)

    func testSanitizeFilenameStripsPathComponents() {
        XCTAssertEqual(DownloadService.sanitizeFilename("a/b/c.fits"), "c.fits")
        XCTAssertEqual(DownloadService.sanitizeFilename("/etc/passwd"), "passwd")
        XCTAssertEqual(DownloadService.sanitizeFilename("../../etc/passwd"), "passwd")
    }

    func testSanitizeFilenameStripsIllegalCharacters() {
        XCTAssertEqual(DownloadService.sanitizeFilename("x:y.fits"), "xy.fits")
        XCTAssertEqual(DownloadService.sanitizeFilename("na\u{0}me.fits"), "name.fits")
        XCTAssertEqual(DownloadService.sanitizeFilename(#"a\b.fits"#), "ab.fits")
    }

    func testSanitizeFilenameEmpty() {
        XCTAssertEqual(DownloadService.sanitizeFilename(""), "")
    }

    // MARK: - Ticket 006: publisher-id filename derivation + content-type extension

    func testFilenameFromPublisherIDPicksProductAndExtension() {
        XCTAssertEqual(
            DownloadService.filename(fromPublisherID: "ivo://cadc.nrc.ca/CFHT?2376354/2376354p", contentType: "application/fits"),
            "2376354p.fits")
        XCTAssertEqual(
            DownloadService.filename(fromPublisherID: "ivo://cadc.nrc.ca/JWST?obs123/prod456", contentType: "application/x-tar"),
            "prod456.tar")
        XCTAssertEqual(
            DownloadService.filename(fromPublisherID: "ivo://cadc.nrc.ca/JCMT?o/p", contentType: "application/gzip"),
            "p.fits.gz")
    }

    func testFilenameFromPublisherIDNoSlashFallsBackToObservation() {
        // No "/" and no "?" => the literal "observation" base.
        XCTAssertEqual(
            DownloadService.filename(fromPublisherID: "bareid", contentType: "application/octet-stream"),
            "observation")
    }

    // MARK: - Ticket 006: Content-Disposition extraction (with sanitization)

    func testExtractFilenameFromContentDisposition() async {
        let service = DownloadService()
        let resp = HTTPURLResponse(
            url: URL(string: "https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/data")!,
            statusCode: 200, httpVersion: nil,
            headerFields: ["Content-Disposition": #"attachment; filename="../evil/NGC1234.fits""#]
        )!
        // The path-y filename in the header is sanitized to its last component.
        let name = await service.extractFilename(from: resp, publisherID: "ivo://x?y/z")
        XCTAssertEqual(name, "NGC1234.fits")
    }

    func testUniqueSuggestedFilenameReplacesGenericPkgNames() {
        let unique = DownloadService.uniqueSuggestedFilename(
            publisherID: "ivo://cadc.nrc.ca/CFHT?1525350",
            suggested: "pkg.txt")
        XCTAssertNotEqual(unique, "pkg.txt")
        XCTAssertFalse(unique.lowercased().hasPrefix("pkg"))
        XCTAssertEqual(DownloadService.uniqueSuggestedFilename(publisherID: "ivo://cadc.nrc.ca/CFHT?1525350/1525350o",
                                                               suggested: "pkg.txt"),
                       "1525350o.fits", "named from the product")
        XCTAssertEqual(
            DownloadService.uniqueSuggestedFilename(
                publisherID: "ivo://cadc.nrc.ca/CFHT?1525350/1525350i",
                suggested: "1525350i.fits"),
            "1525350i.fits")
    }

    // MARK: - Names that are not files, and headers with more than a name

    func testAFolderNameIsNeverAFilename() {
        for name in [".", "..", "a/..", "a/b/."] {
            XCTAssertEqual(DownloadService.sanitizeFilename(name), "", name)
        }
        XCTAssertNotEqual(DownloadService.uniqueSuggestedFilename(publisherID: "ivo://cadc.nrc.ca/CFHT?1/1p", suggested: ".."), "..")
    }

    func testTheFilenameEndsWhereItsParameterDoes() async {
        let service = DownloadService()
        for (header, expected) in [(#"attachment; filename="a.fits"; size=100"#, "a.fits"),
                                   (#"attachment; FileName=b;c.fits"#, "b"),
                                   (#"attachment; filename="c;d.fits""#, "c;d.fits")] {
            let response = HTTPURLResponse(url: URL(string: "https://example.org/data")!, statusCode: 200, httpVersion: nil,
                                           headerFields: ["Content-Disposition": header])!
            let name = await service.extractFilename(from: response, publisherID: "ivo://x?y/z")
            XCTAssertEqual(name, expected, header)
        }
    }

    func testTwoDownloadsOfOneNameDoNotShareAFile() async throws {
        defer { MockURLProtocol.requestHandler = nil }
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
             Data(request.url!.path.utf8))
        }
        let service = DownloadService(session: MockURLProtocol.mockSession(), tasks: TaskRegistry(), changes: ChangeLog())
        let first = try await service.downloadToTemp(url: URL(string: "https://example.org/one")!, suggestedFilename: "a.fits", publisherID: "p")
        let second = try await service.downloadToTemp(url: URL(string: "https://example.org/two")!, suggestedFilename: "a.fits", publisherID: "p")
        defer { for url in [first.tempURL, second.tempURL] { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) } }
        XCTAssertEqual(try String(contentsOf: first.tempURL, encoding: .utf8), "/one")
        XCTAssertEqual(try String(contentsOf: second.tempURL, encoding: .utf8), "/two")
        XCTAssertEqual(second.tempURL.lastPathComponent, "a.fits")
    }

    /// The package is asked for without requiring it to hold something, but
    /// one cut short is still refused.
    func testAPackageCutShortIsRefused() async throws {
        defer { MockURLProtocol.requestHandler = nil }
        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            let package = url.path.contains("pkg")
            let response = HTTPURLResponse(url: url, statusCode: package || url.path.contains("datalink") ? 200 : 404,
                                           httpVersion: nil, headerFields: package ? ["Content-Length": "5000"] : nil)!
            return (response, url.path.contains("datalink") ? Data("<VOTABLE/>".utf8) : Data("short".utf8))
        }
        let session = MockURLProtocol.mockSession()
        let service = DownloadService(session: session, caom2: CAOM2Service(session: session), tasks: TaskRegistry(), changes: ChangeLog())
        do {
            let got = try await service.downloadToTemp(publisherID: "ivo://cadc.nrc.ca/CFHT?99999901/99999901p")
            try? FileManager.default.removeItem(at: got.tempURL)
            XCTFail("5 of 5000 bytes")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("stopped short"), error.localizedDescription)
        }
    }
}
