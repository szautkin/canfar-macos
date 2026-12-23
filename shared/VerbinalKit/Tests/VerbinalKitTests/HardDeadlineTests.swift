// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

final class HardDeadlineTests: XCTestCase {
    private final class Held: Sendable {}

    /// Work that ends in time leaves no timer asleep holding what the deadline would have used.
    func testAnAnswerInTimeLetsGoOfTheDeadline() async throws {
        weak var gone: Held?
        do {
            let held = Held()
            gone = held
            let answer = await withHardDeadline(seconds: 3_600, onDeadline: { _ = held; return 0 }, work: { 1 })
            XCTAssertEqual(answer, 1)
        }
        for _ in 0..<2000 where gone != nil { try await Task.sleep(for: .milliseconds(1)) }
        XCTAssertNil(gone)
    }

    /// A deadline already past is answered at once, and one too far off to count waits for the work.
    func testADeadlineOutOfRangeIsHeldToWhatCanBeWaited() async {
        let past = await withHardDeadline(seconds: -1, onDeadline: { "late" }, work: {
            try? await Task.sleep(for: .seconds(30))
            return "done"
        })
        XCTAssertEqual(past, "late")
        let far = await withHardDeadline(seconds: 1e300, onDeadline: { "late" }, work: { "done" })
        XCTAssertEqual(far, "done")
    }
}
