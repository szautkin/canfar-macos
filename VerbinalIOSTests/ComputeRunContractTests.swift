// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest

/// The ids, verdicts and paths Compute reads back, as other writers leave them.
final class ComputeRunContractTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let id = "3F2504E0-4F89-11D3-9A0C-0305E82C3301"

    private func run(_ id: String) -> ComputeRun {
        ComputeRun(RunCodeContract.Request(id: id, language: "bash", code: "ls", timeout_seconds: 30),
                   author: .user, submittedAt: t0)
    }

    func testAnIDKeepsItsCaseAsItsFileIsNamed() {
        let listings = ComputeRunItems.listings(out: [.init(name: "\(id).json", modified: t0),
                                                      .init(name: ".json", modified: t0)],
                                                done: [], inbox: [], limit: 10)
        XCTAssertEqual(listings.map(\.id), [id])
        let merged = ComputeRunItems.merge(arc: [ComputeRunItem(id: id)], local: [run(id)])
        XCTAssertEqual(merged.map(\.id), [id], "one run, not one from /arc and one from here")
        XCTAssertEqual(merged.map(\.fromThisDevice), [true])
    }

    func testRunsOfOneTimeKeepOneOrder() {
        let out = ["c", "a", "d", "b"].map { ComputeRunItems.ArcFile(name: "\($0).json", modified: t0) }
        let listings = ComputeRunItems.listings(out: out, done: [], inbox: [], limit: 3)
        XCTAssertEqual(listings.map(\.id), ["a", "b", "c"])
    }

    func testAnEmptyVerdictIsNoVerdict() throws {
        let result = try JSONDecoder().decode(RunCodeContract.ResultFile.self, from: Data(#"{"status":"  "}"#.utf8))
        let listing = ComputeRunItems.Listing(id: "a", hasResult: true, hasRequest: false, isWaiting: false,
                                              modified: t0)
        let item = ComputeRunItems.item(listing, request: nil, result: result)
        XCTAssertNil(item.status)
        XCTAssertFalse(item.isFinished)
    }

    func testARunGivenUpHereStaysSoUntilArcHasItsResult() {
        var given = run("a")
        given.status = ComputeRun.noResult
        let merged = ComputeRunItems.merge(arc: [ComputeRunItem(id: "a")], local: [given])
        XCTAssertEqual(merged.first?.status, ComputeRun.noResult)
        var finished = ComputeRunItem(id: "a")
        finished.status = ComputeRun.succeeded
        XCTAssertEqual(ComputeRunItems.merge(arc: [finished], local: [given]).first?.status, ComputeRun.succeeded)
    }

    func testTheFirstLineOfCodeWithWindowsLineEndings() {
        var item = ComputeRunItem(id: "a")
        item.code = "\r\n\r\nprint(1)\r\nprint(2)"
        XCTAssertEqual(item.firstLine, "print(1)")
    }

    func testOnlyPathsInsideTheHomeAreOffered() {
        let out = """
        https://example.com/~/web.fits and /tmp/arc/home/sz/tmp.fits
        ~//arc/projects/other/secret.fits /arc/home/sz//etc/x.fits ~/a/../b.fits
        saved:~/m31..v2.fits (~/out/c.fits)
        """
        XCTAssertEqual(ComputeRunItems.homeFITSPaths(in: out, username: "sz"), ["m31..v2.fits", "out/c.fits"])
    }
}
