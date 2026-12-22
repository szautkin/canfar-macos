// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import OracleKit

/// A note, as a sync oracle would compare it.
struct CheckedNote: Equatable {
    var text: String
    var rating: Int
    var tags: [String]
}

/// Plan 95 tier 0: checks say what differs, calibrations tell a strong check
/// from a weak one, and histories made by hand must reach what they name.
final class CheckTests: XCTestCase {
    private let law = OracleRunnerTests.sortLaw

    /// TanStack's own calibration: with two tied tasks swapped, a check of
    /// the order rejects the answer, and a check of the count lets it through.
    func testACalibrationTellsAStrongCheckFromAWeakOne() {
        let expected = ["A", "B"], swapped = ["B", "A"]
        XCTAssertEqual(Oracle.rejection { try Oracle.check(swapped, expected, "the top tasks in order") }?.what,
                       "the top tasks in order")
        XCTAssertNil(Oracle.rejection { try Oracle.check(swapped.count, expected.count, "how many top tasks") })
    }

    func testCalibrateFailsItsTestOnlyWhenTheCheckIsTooWeak() {
        XCTExpectFailure("a check of the count only, on purpose") {
            Oracle.calibrate("a swapped tie") { try Oracle.check(2, 2, "how many top tasks") }
        }
        Oracle.calibrate("a swapped tie") { try Oracle.check(["B", "A"], ["A", "B"], "the top tasks in order") }
    }

    func testAViolationSaysWhereTwoValuesFirstDiffer() {
        let violation = Oracle.rejection {
            try Oracle.check(CheckedNote(text: "a", rating: 3, tags: ["x"]), CheckedNote(text: "a", rating: 5, tags: ["x"]),
                             "the note on Mac B")
        }
        XCTAssertEqual(violation?.what, "the note on Mac B")
        XCTAssertEqual(violation?.difference, "line 3: expected - rating: 5; observed - rating: 3")
    }

    func testAOneLineViolationNeedsNoDifference() {
        let violation = Oracle.rejection { try Oracle.check(3, 4, "the count") }
        XCTAssertEqual(violation, OracleViolation(what: "the count", expected: "4", observed: "3"))
        XCTAssertNil(violation?.difference)
        XCTAssertEqual(violation?.description, "Violation: the count\n  expected: 4\n  observed: 3")
    }

    func testValuesThatReadTheSamePointAtNoLineAndBlanksAreShown() {
        XCTAssertNil(OracleViolation(what: "w", expected: "a\nb", observed: "a\nb").difference)
        XCTAssertEqual(OracleViolation(what: "w", expected: "a\n b", observed: "a\nb").difference,
                       "line 2: expected \" b\"; observed \"b\"")
    }

    func testACheckThatThrowsSomethingElseFailsItsTest() {
        func expectingItsFailure(_ body: () -> Void) {
            let options = XCTExpectedFailure.Options()
            options.issueMatcher = { $0.compactDescription.contains("instead of judging") }
            XCTExpectFailure("a check whose fixture throws, on purpose", options: options, failingBlock: body)
        }
        expectingItsFailure { _ = Oracle.rejection { throw ProductionFailed() } }
        expectingItsFailure { Oracle.calibrate("a broken fixture") { throw ProductionFailed() } }
    }

    func testNoRunsIsRefusedNotPassed() async {
        for runs in [0, -1] {
            let outcome = await Oracle.evaluate(law, histories: Gen.int(0...9), config: OracleConfig(seed: 1, runs: runs)) { _, _ in }
            XCTAssertEqual(outcome.failure?.kind, .refused("\(runs) runs is not a count above 0"))
        }
    }

    func testSituationsMarkedAtOnceAreAllKept() async {
        let context = OracleContext()
        await withTaskGroup(of: Void.self) { group in
            for number in 0..<200 { group.addTask { context.reach("\(number)") } }
        }
        XCTAssertEqual(context.situations.count, 200)
    }

    func testRequireNamesTheConstraintAndWhatWasSeen() {
        XCTAssertEqual(Oracle.rejection { try Oracle.require(3 <= 2, "a count never above its limit", observed: "3 of 2") },
                       OracleViolation(what: "a count never above its limit", expected: "it holds", observed: "3 of 2"))
        XCTAssertNil(Oracle.rejection { try Oracle.require(2 <= 2, "a count never above its limit") })
    }

    /// A history made by hand that no longer reaches its situation fails,
    /// before any generated history runs.
    func testAHistoryMadeByHandMustReachWhatItNames() async {
        let outcome = await Oracle.evaluate(
            law, histories: Gen.int(0...9).array(0...5),
            cases: [OracleCase("a tie at the tenth place", [1, 2], reaches: ["a tie"])],
            config: OracleConfig(seed: 6, runs: 10)
        ) { list, context in
            if Set(list).count < list.count { context.reach("a tie") }
        }
        XCTAssertEqual(outcome.failure?.kind, .unreached(["a tie"]))
        XCTAssertEqual(outcome.failure?.caseName, "a tie at the tenth place")
        XCTAssertEqual(outcome.failure?.history, [1, 2])
        XCTAssertEqual(outcome.ran, 1)
    }

    /// The outcome counts the generated histories that reached each
    /// situation, not the ones made by hand.
    func testReachIsCountedOverTheGeneratedHistories() async {
        var generatedRepeats = 0
        var calls = 0
        let outcome = await Oracle.evaluate(
            law, histories: Gen.int(0...3).array(0...6),
            cases: [OracleCase("a repeat", [1, 1], reaches: ["a repeat"])],
            config: OracleConfig(seed: 7, runs: 300)
        ) { list, context in
            calls += 1
            if Set(list).count < list.count {
                context.reach("a repeat")
                if calls > 1 { generatedRepeats += 1 }
            }
        }
        XCTAssertNil(outcome.failure)
        XCTAssertEqual(outcome.reached["a repeat"], generatedRepeats)
        XCTAssertGreaterThan(generatedRepeats, 0, "some generated lists repeat")
        XCTAssertLessThan(generatedRepeats, 300, "and some do not")
    }
}
