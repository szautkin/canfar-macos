// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import XCTest

/// Oracle testing (plan 95, after TanStack Oracles): a law, an independent
/// model, histories that drive the real code, and a check at each
/// checkpoint. `run` is for tests; `evaluate` gives the outcome without
/// failing anything, for OracleKit's own tests.
public enum Oracle {
    /// Random histories a law runs when nothing says otherwise (plan 95 D4).
    public static let defaultRuns = 200
    /// Property runs a shrink may take.
    public static let defaultShrinkBudget = 2_000
}

/// A history made by hand (plan 95): a bug's history, named for its
/// finding, or a boundary that random histories reach too rarely. It names
/// the situations it must reach, so a change that stops it getting there
/// fails instead of passing for nothing.
public struct OracleCase<History> {
    public let name: String
    public let history: History
    public let reaches: Set<String>

    public init(_ name: String, _ history: History, reaches: Set<String> = []) {
        self.name = name
        self.history = history
        self.reaches = reaches
    }
}

/// What one run of a property marks: the situations it reached ("a race
/// between two writes", "a tie at the tenth place").
/// Locked: a property may mark them from tasks that run at once.
public final class OracleContext: @unchecked Sendable {
    private let lock = NSLock()
    private var marked: Set<String> = []

    public var situations: Set<String> { lock.withLock { marked } }

    public init() {}

    public func reach(_ situation: String) {
        lock.withLock { _ = marked.insert(situation) }
    }
}

/// How a law runs: from the environment, else the law's own fixed seed, so a
/// run on CI and a run here try the same histories.
///
/// - `ORACLE_SEED`: the campaign's seed, decimal or `0x` hex, or `random`.
/// - `ORACLE_RUNS`: how many random histories.
/// - `ORACLE_REPLAY`: one history's seed, as a failure prints it; with
///   `ORACLE_LAW`, only for that law.
/// - `ORACLE_SHRINK`: property runs a shrink may take.
///
/// Through xcodebuild, each takes the prefix `TEST_RUNNER_`, which
/// xcodebuild removes before the test host sees it.
public struct OracleConfig: Equatable, Sendable {
    public var seed: UInt64
    public var seedIsRandom: Bool
    public var runs: Int
    public var replay: UInt64?
    public var shrinkBudget: Int
    /// A value in the environment that could not be read: the law does not
    /// run, and says why.
    public var problem: String?

    public init(seed: UInt64, seedIsRandom: Bool = false, runs: Int, replay: UInt64? = nil,
                shrinkBudget: Int = Oracle.defaultShrinkBudget, problem: String? = nil) {
        self.seed = seed
        self.seedIsRandom = seedIsRandom
        self.runs = runs
        self.replay = replay
        self.shrinkBudget = shrinkBudget
        self.problem = problem
    }

    /// The law's own seed: from its id, the same in every run.
    public static func fixedSeed(for law: OracleLaw) -> UInt64 {
        fnv1a64(law.id)
    }

    /// `runs` and `shrinkBudget` are the law's own; the environment's win.
    public static func make(for law: OracleLaw, runs: Int = Oracle.defaultRuns,
                            shrinkBudget: Int = Oracle.defaultShrinkBudget,
                            environment: [String: String] = ProcessInfo.processInfo.environment) -> OracleConfig {
        var config = OracleConfig(seed: fixedSeed(for: law), runs: runs, shrinkBudget: shrinkBudget)
        var problems: [String] = []

        func value(_ name: String) -> String? {
            environment[name]?.trimmingCharacters(in: .whitespaces)
        }
        if let text = value("ORACLE_SEED") {
            if text.lowercased() == "random" {
                config.seed = UInt64.random(in: .min ... .max)
                config.seedIsRandom = true
            } else if let seed = number(text) {
                config.seed = seed
            } else {
                problems.append("ORACLE_SEED=\(text) is not a number, 0x hex, or \"random\"")
            }
        }
        if let text = value("ORACLE_RUNS") {
            if let runs = Int(text), runs > 0 { config.runs = runs } else {
                problems.append("ORACLE_RUNS=\(text) is not a count above 0")
            }
        }
        if let text = value("ORACLE_SHRINK") {
            if let budget = Int(text), budget >= 0 { config.shrinkBudget = budget } else {
                problems.append("ORACLE_SHRINK=\(text) is not a count")
            }
        }
        if let text = value("ORACLE_REPLAY"), environment["ORACLE_LAW"].map({ $0 == law.id }) ?? true {
            if let seed = number(text) { config.replay = seed } else {
                problems.append("ORACLE_REPLAY=\(text) is not a number or 0x hex")
            }
        }
        config.problem = problems.isEmpty ? nil : problems.joined(separator: "; ")
        return config
    }

    private static func number(_ text: String) -> UInt64? {
        if text.lowercased().hasPrefix("0x") { return UInt64(text.dropFirst(2), radix: 16) }
        return UInt64(text)
    }
}

/// What a law's run found.
public struct OracleOutcome<History> {
    public let law: OracleLaw
    public let config: OracleConfig
    /// Histories run, made by hand and generated; not the shrinker's runs.
    public let ran: Int
    /// How many generated histories reached each situation.
    public let reached: [String: Int]
    public let failure: OracleFailure<History>?

    public var passed: Bool { failure == nil }
}

/// How a law failed, on the smallest history found.
public struct OracleFailure<History> {
    public typealias Kind = OracleFailureKind

    public let kind: Kind
    /// The smallest history found; nil when the law did not run.
    public let history: History?
    /// The name of the history made by hand that failed; nil for a generated one.
    public let caseName: String?
    /// The generated history's seed, which `ORACLE_REPLAY` takes.
    public let historySeed: UInt64?
    /// Which generated history failed, from 1.
    public let run: Int?
    /// Choices of the history as generated, and after shrinking.
    public let choicesBefore: Int
    public let choicesAfter: Int
    /// Property runs the shrink took.
    public let shrinkRuns: Int
}

extension Oracle {
    /// Runs `law`: first the histories made by hand, then the generated
    /// ones; shrinks the first failure. Fails nothing: the outcome says.
    public static func evaluate<History>(
        _ law: OracleLaw, histories: Gen<History>, cases: [OracleCase<History>] = [], config: OracleConfig,
        _ property: (History, OracleContext) async throws -> Void
    ) async -> OracleOutcome<History> {
        func outcome(_ ran: Int, _ reached: [String: Int], _ failure: OracleFailure<History>?) -> OracleOutcome<History> {
            OracleOutcome(law: law, config: config, ran: ran, reached: reached, failure: failure)
        }
        // No histories would be a pass that checked nothing.
        let noRuns = config.runs > 0 || config.replay != nil ? nil : "\(config.runs) runs is not a count above 0"
        if let problem = config.problem ?? noRuns {
            return outcome(0, [:], OracleFailure(kind: .refused(problem), history: nil, caseName: nil, historySeed: nil,
                                                 run: nil, choicesBefore: 0, choicesAfter: 0, shrinkRuns: 0))
        }

        var ran = 0
        if config.replay == nil {
            for item in cases {
                let result = await once(item.history, property)
                ran += 1
                let unreached = item.reaches.subtracting(result.situations).sorted()
                if let kind = result.failure?.kind ?? (unreached.isEmpty ? nil : .unreached(unreached)) {
                    return outcome(ran, [:], OracleFailure(kind: kind, history: item.history, caseName: item.name,
                                                           historySeed: nil, run: nil, choicesBefore: 0,
                                                           choicesAfter: 0, shrinkRuns: 0))
                }
            }
        }

        var reached: [String: Int] = [:]
        var seeds = SplitMix64(seed: config.seed)
        for index in 0..<(config.replay == nil ? config.runs : 1) {
            let historySeed = config.replay ?? seeds.next()
            let choices = Choices(seed: historySeed)
            let history = histories.generate(choices)
            let result = await once(history, property)
            ran += 1
            for situation in result.situations { reached[situation, default: 0] += 1 }
            guard let failing = result.failure else { continue }

            // What each smaller history failed with, so the report's values are
            // those of the history it shows, with no run more.
            var kinds: [[UInt64]: OracleFailureKind] = [:]
            let shrunk = await Shrinker.shrink(choices.drawn, flags: choices.flags, failing: failing.signature,
                                               budget: config.shrinkBudget) {
                let history = histories.generate($0)
                let failure = await once(history, property).failure
                if let failure, failure.signature == failing.signature, kinds[$0.drawn] == nil {
                    kinds[$0.drawn] = failure.kind
                }
                return failure?.signature
            }
            let smallest = Choices(replaying: shrunk.choices)
            let smallestHistory = histories.generate(smallest)
            let kind = kinds[shrunk.choices] ?? failing.kind
            return outcome(ran, reached, OracleFailure(kind: kind, history: smallestHistory, caseName: nil,
                                                       historySeed: historySeed, run: index + 1,
                                                       choicesBefore: choices.drawn.count,
                                                       choicesAfter: smallest.drawn.count, shrinkRuns: shrunk.runs))
        }
        return outcome(ran, reached, nil)
    }

    /// Runs `law` in `test`, and fails it with a report and a replay line
    /// when the law does not hold. A law whose run is slow (a window laid
    /// out) gives a smaller `shrinkBudget`.
    @discardableResult
    public static func run<History>(
        _ law: OracleLaw, in test: XCTestCase, histories: Gen<History>, cases: [OracleCase<History>] = [],
        runs: Int = Oracle.defaultRuns, shrinkBudget: Int = Oracle.defaultShrinkBudget,
        describe: ((History) -> String)? = nil,
        file: StaticString = #filePath, line: UInt = #line,
        _ property: (History, OracleContext) async throws -> Void
    ) async -> OracleOutcome<History> {
        let identity = OracleTestIdentity(test, file: "\(file)")
        var config = OracleConfig.make(for: law, runs: runs, shrinkBudget: shrinkBudget)
        if let duplicate = OracleLawRegistry.shared.register(law, file: identity.file) {
            config.problem = [config.problem, duplicate].compactMap { $0 }.joined(separator: "; ")
        }
        let outcome = await evaluate(law, histories: histories, cases: cases, config: config, property)
        if let failure = outcome.failure {
            XCTFail(report(outcome, failure, identity: identity, describe: describe), file: file, line: line)
        }
        return outcome
    }

    /// A calibration: the check in `body`, given a wrong answer, must reject
    /// it. When it does not, it cannot see that kind of bug, and the test
    /// fails.
    public static func calibrate(_ name: String, file: StaticString = #filePath, line: UInt = #line,
                                 _ body: () throws -> Void) {
        do {
            try body()
            XCTFail("Calibration \"\(name)\": the check accepted a wrong answer, so it cannot see this kind of bug.",
                    file: file, line: line)
        } catch is OracleViolation {
            // Rejected, as it must.
        } catch {
            XCTFail("Calibration \"\(name)\": the check threw \(error) instead of judging the answer.",
                    file: file, line: line)
        }
    }

    // MARK: - One run

    private struct Once {
        let failure: (kind: OracleFailureKind, signature: FailureSignature)?
        let situations: Set<String>
    }

    private static func once<History>(_ history: History,
                                      _ property: (History, OracleContext) async throws -> Void) async -> Once {
        let context = OracleContext()
        do {
            try await property(history, context)
            return Once(failure: nil, situations: context.situations)
        } catch let violation as OracleViolation {
            return Once(failure: (.violation(violation), FailureSignature(kind: "violation", label: violation.what)),
                        situations: context.situations)
        } catch {
            let type = String(reflecting: Swift.type(of: error))
            return Once(failure: (.threw("\(type): \(error)"), FailureSignature(kind: "threw", label: type)),
                        situations: context.situations)
        }
    }
}

/// How a law failed.
public enum OracleFailureKind: Equatable, Sendable {
    /// A check found the code doing something other than the model.
    case violation(OracleViolation)
    /// The code threw where the law expects an answer.
    case threw(String)
    /// A history made by hand did not reach what it names.
    case unreached([String])
    /// The law could not run: why.
    case refused(String)
}
