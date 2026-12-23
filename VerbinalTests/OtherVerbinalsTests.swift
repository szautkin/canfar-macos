// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// QA 83 lost two sessions to a second Verbinal: Restart Now had relaunched
/// it outside Xcode, Run started the new build beside it, and the QA
/// assistant's bridge stayed with the old copy (plan 84 D8). Verbinal says
/// when another copy runs: Settings ▸ AI Agent ▸ Diagnostics, describe_app.
final class OtherVerbinalsTests: XCTestCase {
    private let yesterday = Date(timeIntervalSince1970: 1_795_000_000)
    private let today = Date(timeIntervalSince1970: 1_795_080_000)

    func testAnotherCopyIsSaidOldestFirstAndNeverThisOne() throws {
        let running = [
            OtherVerbinals.Running(pid: 42979, launched: today, path: "/Debug/Verbinal.app", regular: true),
            OtherVerbinals.Running(pid: 21810, launched: yesterday, path: "/Debug/Verbinal.app", regular: true),
            OtherVerbinals.Running(pid: 500, launched: today, path: "/Debug/Verbinal.app", regular: true),
        ]
        let others = try XCTUnwrap(OtherVerbinals.others(running, me: 500))
        XCTAssertEqual(others.map(\.pid), [21810, 42979], "oldest first; this one is not another")
        XCTAssertEqual(others.first?.since, yesterday.ISO8601Format())
        XCTAssertEqual(others.first?.path, "/Debug/Verbinal.app")
    }

    func testAloneItSaysNothing() {
        XCTAssertNil(OtherVerbinals.others([.init(pid: 500, launched: today, path: nil, regular: true)], me: 500))
        XCTAssertNil(OtherVerbinals.others([.init(pid: 7, launched: today, path: nil, regular: false)], me: 500),
                     "a helper with no windows is not another Verbinal")
    }

    func testAStartMacOSDoesNotKnowIsNotMadeUp() throws {
        let others = try XCTUnwrap(OtherVerbinals.others([.init(pid: 9, launched: nil, path: nil, regular: true)], me: 500))
        XCTAssertNil(others.first?.since)
        let words = OtherVerbinals.warning(others)
        XCTAssertTrue(words.hasPrefix("Another Verbinal is running, since —"), words)
    }

    func testTheWarningSaysWhatToDo() {
        let words = OtherVerbinals.warning([OtherVerbinal(pid: 21810, since: yesterday.ISO8601Format(), path: "")])
        XCTAssertTrue(words.hasPrefix("Another Verbinal is running, since "), words)
        XCTAssertTrue(words.contains("Quit it"), words)
    }

    /// describe_app carries them, so an assistant can tell the person.
    func testDescribeAppSaysThem() throws {
        let output = DescribeAppTool.Output(brief: nil, serverVersion: "1", app: nil, tools: nil,
                                            otherVerbinals: [OtherVerbinal(pid: 21810, since: "2026-11-25T03:34:17Z", path: "/x")])
        let json = String(decoding: try JSONEncoder().encode(output), as: UTF8.self)
        XCTAssertTrue(json.contains(#""otherVerbinals":[{"#), json)
    }
}
