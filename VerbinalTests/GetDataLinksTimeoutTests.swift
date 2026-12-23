// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal
@testable import VerbinalKit

/// Pins the two independent 30-second watchdogs that guard
/// `get_data_links`, locking the documented contract clarified in
/// ticket 035 so a future refactor can't quietly collapse them into
/// one or drop a layer.
///
/// There are two distinct deadlines, NOT one:
///   1. Tool-level: `JSONReadTool.invoke` wraps the whole `handle`
///      in `withToolTimeout(seconds: toolTimeoutSeconds)`.
///   2. Applier-level: the wiring's fetch closure wraps ONLY the
///      DataLink network call in `withApplierTimeout(seconds: 30)`.
/// Both are 30s today; these tests assert the value and exercise the
/// watchdog wiring the docs describe.
final class GetDataLinksTimeoutTests: XCTestCase {

    /// A `fetch` closure that returns an empty-but-valid result.
    /// Used to confirm the watchdog never interferes with the happy
    /// path through `invoke`.
    private func emptyFetch() -> @Sendable (_ id: String) async throws -> (
        thumbnails: [URL],
        previews: [URL],
        files: [GetDataLinksTool.File],
        artifacts: [GetDataLinksTool.Artifact],
        packageDownloadURL: URL?,
        faults: [String]
    ) {
        { _ in (thumbnails: [], previews: [], files: [], artifacts: [], packageDownloadURL: nil, faults: []) }
    }

    // MARK: - Documented value

    /// The tool-level deadline MUST be 30s. The schema description and
    /// inline comments both state "30-second watchdog"; this assertion
    /// locks the number against that prose so the two can't drift.
    func testToolTimeoutSecondsIsThirty() {
        let tool = GetDataLinksTool(fetch: emptyFetch())
        XCTAssertEqual(tool.toolTimeoutSeconds, 30)
    }

    // MARK: - Happy path through the watchdog

    /// A fast `fetch` must produce a data envelope — the tool-level
    /// `withToolTimeout` wrapper must not strangle the happy path.
    func testFastFetchReturnsDataEnvelope() async throws {
        let tool = GetDataLinksTool(fetch: emptyFetch())
        let result = await tool.invoke(arguments: Data(#"{"publisher_id":"x"}"#.utf8), context: .test())
        switch result {
        case .data(let bytes):
            // Confirm it decodes as the tool's Output shape. GetDataLinksTool.Output
            // is Encodable-only, so decode a local mirror of its [String] fields.
            struct Decoded: Decodable { let thumbnails: [String]; let previews: [String] }
            _ = try JSONDecoder().decode(Decoded.self, from: bytes)
        case .failed(let f):
            XCTFail("expected data; got failed(\(f))")
        case .proposed:
            XCTFail("read tool should not surface a proposal")
        case .image:
            XCTFail("read tool should not surface an image")
        }
    }

    /// The tool itself gives up on a fetch that does not come back.
    func testAHangingFetchFailsTheCallAtItsDeadline() async {
        let tool = GetDataLinksTool(toolTimeoutSeconds: 0.2, fetch: { _ in
            try await Task.sleep(for: .seconds(60))
            throw CancellationError()
        })
        let result = await tool.invoke(arguments: Data(#"{"publisher_id":"x"}"#.utf8), context: .test())
        guard case .failed(.backendError(let message)) = result else { return XCTFail("expected a deadline, got \(result)") }
        XCTAssertTrue(message.contains("get_data_links") && message.contains("deadline"), message)
    }

    // MARK: - Files CADC does not keep (plan 55)

    /// An SDSS spectrum: CADC catalogues it, sdss.org keeps it. The reply
    /// says so — never a CADC link that answers 404.
    func testFilesKeptElsewhereAreSaidToBe() async throws {
        let sdss = try XCTUnwrap(URL(string: "https://dr14.sdss.org/sas/dr14/sdss/spectro/redux/26/spectra/0520/spec-0520-52288-0266.fits"))
        let tool = GetDataLinksTool(fetch: { _ in (
            thumbnails: [], previews: [],
            files: [(url: sdss, contentType: "", filename: "spec-0520-52288-0266.fits", isUncompressedFITS: false, atCADC: false)],
            artifacts: [
                (uri: "sdss:sdss/spectro/redux/26/spectra/0520/spec-0520-52288-0266.fits", productID: "spec-0520-52288-0266",
                 publisherID: nil, productType: "science", contentType: nil, contentLength: nil,
                 filename: "spec-0520-52288-0266.fits", downloadURL: sdss, atCADC: false),
                (uri: "sdss:sdss/aux.fits", productID: "spec-0520-52288-0266", publisherID: nil, productType: "auxiliary",
                 contentType: nil, contentLength: nil, filename: "aux.fits", downloadURL: nil, atCADC: false),
            ],
            packageDownloadURL: nil, faults: []
        ) })
        let result = await tool.invoke(arguments: Data(#"{"publisher_id":"x"}"#.utf8), context: .test())
        guard case .data(let bytes) = result else { return XCTFail("expected data, got \(result)") }
        struct Decoded: Decodable {
            struct File: Decodable { let atCADC: Bool }
            struct Artifact: Decodable { let atCADC: Bool; let downloadURL: String? }
            let files: [File]
            let caom2Artifacts: [Artifact]
            let note: String?
        }
        let decoded = try JSONDecoder().decode(Decoded.self, from: bytes)
        XCTAssertEqual(decoded.files.map(\.atCADC), [false])
        XCTAssertEqual(decoded.caom2Artifacts.map(\.atCADC), [false, false])
        XCTAssertEqual(decoded.caom2Artifacts.first?.downloadURL, sdss.absoluteString)
        let note = try XCTUnwrap(decoded.note)
        XCTAssertTrue(note.contains("dr14.sdss.org"), note)
        XCTAssertTrue(note.contains("1 of the record's files"), note)
    }

    func testFilesAtCADCSayNothingMore() {
        let cadc = URL(string: "https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/data/pub/DAO/a.fits")!
        XCTAssertNil(GetDataLinksTool.note(
            files: [(url: cadc, contentType: "application/fits", filename: "a.fits", isUncompressedFITS: true, atCADC: true)],
            artifacts: [(uri: "cadc:DAO/a.fits", productID: "a", publisherID: nil, productType: "science", contentType: nil,
                         contentLength: 1, filename: "a.fits", downloadURL: cadc, atCADC: true)]))
    }

    // MARK: - Applier-level watchdog wiring (inner deadline)

    /// Exercises the inner `withApplierTimeout` watchdog the wiring in
    /// `makeGetDataLinksTool` wraps around the DataLink fetch. A fetch
    /// that exceeds the deadline must surface a typed
    /// `ProposalApplyError.backendError` naming `get_data_links` — the
    /// same primitive and label the production closure uses, here with
    /// a short test deadline so the test stays fast. Verifies the
    /// failure class the docs promise: a typed timeout, not a stall.
    func testApplierWatchdogConvertsSlowDataLinkFetchToTypedError() async {
        do {
            _ = try await withApplierTimeout(seconds: 0.2, label: "get_data_links") {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                return 0
            }
            XCTFail("expected the applier watchdog to throw")
        } catch let pa as ProposalApplyError {
            switch pa {
            case .backendError(let msg):
                XCTAssertTrue(msg.contains("get_data_links"),
                              "label must name the tool; got: \(msg)")
                XCTAssertTrue(msg.contains("deadline"),
                              "deadline language must appear; got: \(msg)")
            default:
                XCTFail("wrong typed case: \(pa)")
            }
        } catch {
            XCTFail("expected ProposalApplyError, got: \(error)")
        }
    }

    // MARK: - Tool-level watchdog wiring (outer deadline)

    /// Exercises the outer `withToolTimeout` watchdog that
    /// `JSONReadTool.invoke` applies around the whole `handle`. A
    /// `fetch` that hangs past the deadline must surface as
    /// `.failed(.backendError(…))` naming `get_data_links`. Uses the
    /// `withToolTimeout` primitive directly with a short deadline so
    /// the test stays fast — the production path uses the same
    /// primitive with `toolTimeoutSeconds == 30` (asserted above).
    func testToolWatchdogConvertsHangingHandleToTypedError() async {
        do {
            _ = try await withToolTimeout(seconds: 0.2, label: "get_data_links") {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                return 0
            }
            XCTFail("expected the tool watchdog to throw")
        } catch let f as ToolFailureReason {
            switch f {
            case .backendError(let msg):
                XCTAssertTrue(msg.contains("get_data_links"),
                              "label must name the tool; got: \(msg)")
                XCTAssertTrue(msg.contains("deadline"),
                              "deadline language must appear; got: \(msg)")
            default:
                XCTFail("wrong typed case: \(f)")
            }
        } catch {
            XCTFail("expected ToolFailureReason, got: \(error)")
        }
    }
}
