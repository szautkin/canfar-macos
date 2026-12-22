// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import OracleKit

/// Plan 95 tier 0: the choices and the generators every oracle stands on.
final class GenTests: XCTestCase {
    /// The numbers Rosetta Code's SplitMix64 task gives for the seed 1234567:
    /// a seed printed on CI makes the same history here.
    func testSplitMix64GivesThePublishedNumbers() {
        var random = SplitMix64(seed: 1_234_567)
        let first = (0..<5).map { _ in random.next() }
        XCTAssertEqual(first, [6_457_827_717_110_365_317, 3_203_168_211_198_807_973, 9_817_491_932_198_370_423,
                               4_593_380_528_125_082_431, 16_408_922_859_458_223_821])
    }

    /// FNV-1a's published values: a law's fixed seed is the same in every process.
    func testALawsFixedSeedIsFNV1aOfItsId() {
        XCTAssertEqual(fnv1a64(""), 0xCBF2_9CE4_8422_2325)
        XCTAssertEqual(fnv1a64("a"), 0xAF63_DC4C_8601_EC8C)
        XCTAssertEqual(OracleConfig.fixedSeed(for: OracleLaw("a", "", authority: "")), 0xAF63_DC4C_8601_EC8C)
    }

    func testTheSameSeedGivesTheSameValue() {
        let lists = Gen.int(0...1000).array(0...30)
        for seed: UInt64 in [1, 42, 0xDEAD_BEEF] {
            XCTAssertEqual(lists.generate(Choices(seed: seed)), lists.generate(Choices(seed: seed)))
        }
        XCTAssertNotEqual(lists.generate(Choices(seed: 1)), lists.generate(Choices(seed: 2)))
    }

    /// What the shrinker relies on: the choices a value used make it again.
    func testTheChoicesAValueUsedMakeItAgain() {
        let lists = Gen.int(-50...50).array(0...20)
        for seed: UInt64 in 0..<50 {
            let choices = Choices(seed: seed)
            let value = lists.generate(choices)
            XCTAssertEqual(lists.generate(Choices(replaying: choices.drawn)), value, "seed \(seed)")
        }
    }

    /// No choices, all zeros: the simplest value of each kind.
    func testNoChoicesMakeTheSimplestValues() {
        func none() -> Choices { Choices(replaying: []) }
        XCTAssertEqual(Gen.int(3...9).generate(none()), 3)
        XCTAssertEqual(Gen.int(-9...(-3)).generate(none()), -3)
        XCTAssertEqual(Gen.int(-5...5).generate(none()), 0)
        XCTAssertEqual(Gen.bool.generate(none()), false)
        XCTAssertEqual(Gen.element(of: ["first", "second"]).generate(none()), "first")
        XCTAssertEqual(Gen.int(0...9).array(0...10).generate(none()), [])
        XCTAssertEqual(Gen.int(4...9).array(2...10).generate(none()), [4, 4])
        XCTAssertEqual(Gen.double(-1...1).generate(none()), 0)
        XCTAssertEqual(Gen.double(2...3).generate(none()), 2)
        XCTAssertEqual(Gen.text.generate(none()), "")
    }

    /// Simplest first: 0, then outward with a positive before its negative;
    /// past the shorter side, the longer side's values in order.
    func testIntegersComeSimplestFirst() {
        func nth(_ choice: Int, _ range: ClosedRange<Int>) -> Int {
            Gen.int(range).generate(Choices(replaying: [UInt64(choice)]))
        }
        XCTAssertEqual((0..<5).map { nth($0, -1...3) }, [0, 1, -1, 2, 3])
        XCTAssertEqual((0..<6).map { nth($0, -4...1) }, [0, 1, -1, -2, -3, -4])
        XCTAssertEqual((0..<3).map { nth($0, 7...9) }, [7, 8, 9])
    }

    func testIntegersStayInTheirRangeAndCoverIt() {
        let small = Gen.int(-2...3)
        XCTAssertEqual(Set((0..<500).map { small.generate(Choices(seed: UInt64($0))) }), Set(-2...3))
    }

    /// The shrinker's lists can hold any number: past its bound, a choice
    /// still makes a value in range.
    func testAChoicePastItsBoundStillMakesAValueInRange() {
        XCTAssertEqual(Gen.int(0...9).generate(Choices(replaying: [1_000_003])), 3)
    }

    /// Lengths from 2 to 12 go on with a chance of 5/6 past the least, up to
    /// 10 more: 2 + 5 × (1 − (5/6)^10) ≈ 6.19 on average.
    func testListLengthsStayInTheirRangeAndAverageAsWorkedOut() {
        let lists = Gen.bool.array(2...12)
        let lengths = (0..<2000).map { lists.generate(Choices(seed: UInt64($0))).count }
        XCTAssertEqual(lengths.min(), 2)
        XCTAssertEqual(lengths.max(), 12)
        let mean = Double(lengths.reduce(0, +)) / Double(lengths.count)
        XCTAssertEqual(mean, 2 + 5 * (1 - pow(5.0 / 6, 10)), accuracy: 0.3)
    }

    /// Numbers reach the range's edges and the signed zero, where numeric
    /// code breaks, and never leave the range.
    func testNumbersReachTheirEdgesAndStayInRange() {
        let declinations = Gen.double(-90...90, specials: [45, 200])
        let values = (0..<1000).map { declinations.generate(Choices(seed: UInt64($0))) }
        XCTAssertTrue(values.allSatisfy { (-90...90).contains($0) })
        XCTAssertTrue(values.contains(-90))
        XCTAssertTrue(values.contains(90))
        XCTAssertTrue(values.contains(45))
        XCTAssertTrue(values.contains { $0 == 0 && $0.sign == .minus }, "-0 is one of the edges")
        XCTAssertFalse(values.contains(200), "a special outside the range is left out")
    }

    func testNumbersStayInARangeWiderThanTheLargestNumber() {
        let widest = -Double.greatestFiniteMagnitude...Double.greatestFiniteMagnitude
        let numbers = Gen.double(widest)
        XCTAssertTrue((0..<200).allSatisfy { widest.contains(numbers.generate(Choices(seed: UInt64($0)))) })
    }

    func testAVeryWideLengthStillStopsEarly() {
        let lists = Gen.bool.array(0...10_000_000)
        XCTAssertLessThan(lists.generate(Choices(seed: 1)).count, 10_000_000)
    }

    /// Each step of a history sees the state the steps before it made: no
    /// step that cannot happen, even from choices the shrinker made up.
    func testAHistoryHasOnlyStepsThatCanHappen() {
        enum Step: Equatable { case open, close }
        let histories = Gen<[Step]>.history(0...30, from: 0, step: { open in
            open > 0 ? .element(of: [.open, .close]) : .constant(.open)
        }, apply: { open, step in open += step == .open ? 1 : -1 })

        var closes = 0
        var made = SplitMix64(seed: 9)
        for seed: UInt64 in 0..<300 {
            let madeUp = (0..<Int(made.next(below: 60))).map { _ in made.next(below: 2_000_000) }
            for choices in [Choices(seed: seed), Choices(replaying: madeUp)] {
                var open = 0
                for step in histories.generate(choices) {
                    if step == .close {
                        XCTAssertGreaterThan(open, 0, "a close with nothing open")
                        open -= 1
                        closes += 1
                    } else {
                        open += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(closes, 0, "the histories get to a close")
    }
}
