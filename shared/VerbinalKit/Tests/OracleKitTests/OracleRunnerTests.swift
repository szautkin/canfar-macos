// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import OracleKit

/// What the code under test threw, for the runner's tests.
struct ProductionFailed: Error {}

/// One step of a key-value store's history.
enum StoreStep: Equatable, CustomStringConvertible {
    case set(key: Int, value: Int)
    case remove(key: Int)

    var description: String {
        switch self {
        case .set(let key, let value): "set \(key) = \(value)"
        case .remove(let key): "remove \(key)"
        }
    }

    static let histories: Gen<[StoreStep]> = Gen<StoreStep>.oneOf([
        Gen.int(0...3).flatMap { key in Gen.int(0...9).map { StoreStep.set(key: key, value: $0) } },
        Gen.int(0...3).map { StoreStep.remove(key: $0) },
    ]).array(0...40)
}

/// A store with a known bug: asked to remove a key it does not hold, it
/// removes the key set last instead.
final class LeakyStore {
    private(set) var values: [Int: Int] = [:]
    private var lastSet: Int?

    func apply(_ step: StoreStep) {
        switch step {
        case .set(let key, let value):
            values[key] = value
            lastSet = key
        case .remove(let key):
            if values[key] != nil {
                values[key] = nil
            } else if let lastSet {
                values[lastSet] = nil
            }
        }
    }
}

/// Plan 95 tier 0: the runner catches a known-wrong function, shrinks its
/// failure to the fewest steps, runs every history of a law that holds, and
/// keeps to the failure it found.
final class OracleRunnerTests: XCTestCase {
    static let sortLaw = OracleLaw("sort.keeps-every-element",
                                   "For every list of integers, sorting gives the same elements in order.",
                                   authority: "OracleKit's own tests (plan 95 tier 0)")
    static let storeLaw = OracleLaw("store.holds-the-last-write",
                                    "For every history of sets and removals, the store holds each key's last value "
                                        + "unless it was removed since.",
                                    authority: "OracleKit's own tests (plan 95 tier 0)")

    /// A store's property: the store after each step against a dictionary.
    static func storeHolds(_ history: [StoreStep], _: OracleContext) throws {
        let store = LeakyStore()
        var model: [Int: Int] = [:]
        for step in history {
            store.apply(step)
            switch step {
            case .set(let key, let value): model[key] = value
            case .remove(let key): model[key] = nil
            }
            try Oracle.check(store.values, model, "the store's values")
        }
    }

    /// A sort that drops repeats is wrong on every list with a repeat; the
    /// smallest is two of the simplest integer.
    func testAKnownWrongFunctionIsCaughtAndShrunk() async {
        let outcome = await Oracle.evaluate(Self.sortLaw, histories: Gen.int(-100...100).array(0...30),
                                            config: OracleConfig(seed: 1, runs: 200)) { list, _ in
            try Oracle.check(Array(Set(list)).sorted(), list.sorted(), "the sorted list")
        }
        XCTAssertEqual(outcome.failure?.history, [0, 0])
        XCTAssertEqual(outcome.failure?.kind, .violation(OracleViolation(
            what: "the sorted list", expected: Oracle.dumped([0, 0]), observed: Oracle.dumped([0]))))
    }

    /// A stateful bug: the fewest steps that show it are one set, of the
    /// simplest value, and a removal of a key the store does not hold, the
    /// two keys the simplest two. Which key is which takes two choices
    /// changed at once, which the shrinker does not try: it finds a small
    /// history, not always the smallest.
    func testAStatefulBugShrinksToItsFewestSteps() async {
        let outcome = await Oracle.evaluate(Self.storeLaw, histories: StoreStep.histories,
                                            config: OracleConfig(seed: 2, runs: 200), Self.storeHolds)
        guard let history = outcome.failure?.history, history.count == 2,
              case .set(let setKey, let value) = history[0], case .remove(let removedKey) = history[1] else {
            return XCTFail("expected a set, then a removal; got \(String(describing: outcome.failure?.history))")
        }
        XCTAssertEqual(value, 0)
        XCTAssertEqual(Set([setKey, removedKey]), [0, 1])
        XCTAssertGreaterThan(outcome.failure?.choicesBefore ?? 0, outcome.failure?.choicesAfter ?? .max,
                             "the history it first failed on was longer")
    }

    func testALawThatHoldsRunsEveryHistory() async {
        var runs = 0
        let outcome = await Oracle.evaluate(
            Self.sortLaw, histories: Gen.int(-100...100).array(0...30),
            cases: [OracleCase("empty", []), OracleCase("a repeat", [3, 3])],
            config: OracleConfig(seed: 3, runs: 150)
        ) { list, _ in
            runs += 1
            try Oracle.check(insertionSorted(list), list.sorted(), "the sorted list")
        }
        XCTAssertNil(outcome.failure)
        XCTAssertEqual(outcome.ran, 152)
        XCTAssertEqual(runs, 152)
    }

    /// The code throwing is a failure of its own, reported as a throw.
    func testAThrowIsReportedAsAThrow() async {
        let outcome = await Oracle.evaluate(Self.sortLaw, histories: Gen.int(0...9),
                                            config: OracleConfig(seed: 4, runs: 50)) { number, _ in
            if number >= 5 { throw ProductionFailed() }
        }
        XCTAssertEqual(outcome.failure?.history, 5)
        XCTAssertEqual(outcome.failure?.kind, .threw("OracleKitTests.ProductionFailed: ProductionFailed()"))
    }

    /// A smaller history that fails another way is another finding. From
    /// [3, 9, 4], failing for its nine, the smallest is [9], not [0], which
    /// fails for starting at zero.
    func testShrinkingKeepsToTheSameFailure() async {
        let lists = Gen.int(0...9).array(1...6)
        func failure(_ list: [Int]) -> FailureSignature? {
            if list.contains(9) { return FailureSignature(kind: "violation", label: "a nine") }
            if list.first == 0 { return FailureSignature(kind: "violation", label: "starts at zero") }
            return nil
        }
        let start: [UInt64] = [3, 500_000, 9, 500_000, 4, 0]
        XCTAssertEqual(lists.generate(Choices(replaying: start)), [3, 9, 4])

        let shrunk = await Shrinker.shrink(start, failing: FailureSignature(kind: "violation", label: "a nine"),
                                           budget: 2_000) { failure(lists.generate($0)) }
        XCTAssertEqual(lists.generate(Choices(replaying: shrunk.choices)), [9])
    }

    func testShrinkingStopsAtItsBudget() async {
        let lists = Gen.int(0...9).array(1...6)
        var attempts = 0
        let shrunk = await Shrinker.shrink([3, 500_000, 9, 500_000, 4, 0],
                                           failing: FailureSignature(kind: "violation", label: "a nine"),
                                           budget: 7) { choices in
            attempts += 1
            return lists.generate(choices).contains(9) ? FailureSignature(kind: "violation", label: "a nine") : nil
        }
        XCTAssertEqual(shrunk.runs, 7)
        XCTAssertEqual(attempts, 7)
    }

    private func insertionSorted(_ list: [Int]) -> [Int] {
        var sorted: [Int] = []
        for value in list {
            let index = sorted.firstIndex { $0 > value } ?? sorted.count
            sorted.insert(value, at: index)
        }
        return sorted
    }
}
