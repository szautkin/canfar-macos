// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// How long ago something was, as every screen says it (`SharedFormatters.ago`):
/// Connected Assistants, the launch form, Settings, Pending and the notes.
final class AgoTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// The words are the machine's language's: held to the system's own.
    private func words(_ seconds: TimeInterval, _ units: RelativeDateTimeFormatter.UnitsStyle = .full) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = units
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: now.addingTimeInterval(seconds), relativeTo: now)
    }

    func testAPastTimeIsSaidInTheUnitsAsked() {
        for seconds: TimeInterval in [-5, -300, -7200, -86400 * 3] {
            for units in [RelativeDateTimeFormatter.UnitsStyle.full, .short, .abbreviated] {
                XCTAssertEqual(SharedFormatters.ago(now.addingTimeInterval(seconds), now: now, units: units), words(seconds, units))
            }
        }
        XCTAssertTrue(SharedFormatters.ago(now.addingTimeInterval(-300), now: now).contains("5"))
    }

    /// QA 100, 100-1: "the last in 5 seconds", "Images cached in 0 secs".
    func testWhatHasHappenedIsNeverSaidAsToCome() {
        for seconds: TimeInterval in [0, 0.4, 5, 90] {
            XCTAssertEqual(SharedFormatters.ago(now.addingTimeInterval(seconds), now: now), words(0), "\(seconds) s after the view's now")
        }
        XCTAssertNotEqual(words(0), words(5))
    }

    /// The units asked for one line are not the next one's.
    func testEachAnswerIsInItsOwnUnits() {
        let then = now.addingTimeInterval(-300)
        let full = SharedFormatters.ago(then, now: now)
        _ = SharedFormatters.ago(then, now: now, units: .abbreviated)
        XCTAssertEqual(SharedFormatters.ago(then, now: now), full)
    }
}
