// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import XCTest

/// The test a law runs in, as a replay line names it.
struct OracleTestIdentity: Equatable {
    /// The test's source file, as `#filePath` gives it.
    let file: String
    /// The test target: "OracleKitTests", "VerbinalTests".
    let module: String
    let testClass: String
    let method: String

    init(file: String, module: String, testClass: String, method: String) {
        self.file = file
        self.module = module
        self.testClass = testClass
        self.method = method
    }

    init(_ test: XCTestCase, file: String) {
        let type = Swift.type(of: test)
        let reflected = String(reflecting: type)
        let className = String(describing: type)
        let module = reflected.hasSuffix("." + className) ? String(reflected.dropLast(className.count + 1)) : ""
        // XCTest names a test "-[Class method]".
        let method = test.name.split(separator: " ").last.map { String($0.prefix { $0 != "]" }) } ?? test.name
        self.init(file: file, module: module, testClass: className, method: method)
    }
}

enum OracleReplay {
    /// The line that runs the failing law again from the repository's root:
    /// with `historySeed`, only that history; without, the whole test.
    static func command(lawID: String, historySeed: UInt64?, identity: OracleTestIdentity) -> String {
        let test = "\(identity.module).\(identity.testClass)/\(identity.method)"
        // A quote inside a quoted word ends it: close, escape, open again.
        let lawID = lawID.replacingOccurrences(of: "'", with: "'\\''")
        if identity.file.contains("/shared/VerbinalKit/Tests/") {
            let environment = historySeed.map { "ORACLE_LAW='\(lawID)' ORACLE_REPLAY=\(hex($0)) " } ?? ""
            return environment + "swift test --package-path shared/VerbinalKit --filter '\(test)$'"
        }
        // xcodebuild hands TEST_RUNNER_X to the test host as X.
        let environment = historySeed.map { "TEST_RUNNER_ORACLE_LAW='\(lawID)' TEST_RUNNER_ORACLE_REPLAY=\(hex($0)) " } ?? ""
        return environment + "xcodebuild test -project Verbinal.xcodeproj -scheme Verbinal -destination 'platform=macOS' "
            + "-only-testing:\(identity.module)/\(identity.testClass)/\(identity.method)"
    }
}

/// A seed as a replay line writes it.
func hex(_ value: UInt64) -> String {
    let digits = String(value, radix: 16)
    return "0x" + String(repeating: "0", count: max(0, 16 - digits.count)) + digits
}

extension Oracle {
    /// What a failing law says in the test's log: the law, what differed,
    /// the smallest history, and how to run it again.
    static func report<History>(_ outcome: OracleOutcome<History>, _ failure: OracleFailure<History>,
                                identity: OracleTestIdentity, describe: ((History) -> String)?) -> String {
        let law = outcome.law
        var lines = ["Law \"\(law.id)\" does not hold: \(law.statement)", "Authority: \(law.authority)"]
        if !law.limits.isEmpty { lines.append("Limits: " + law.limits.joined(separator: "; ")) }

        switch failure.kind {
        case .violation(let violation):
            lines.append(violation.description)
        case .threw(let error):
            lines.append("The code threw where the law expects an answer: \(error)")
        case .unreached(let situations):
            lines.append("Never reached: \(situations.joined(separator: ", ")). The history made by hand no longer "
                + "gets where it says, so it checks nothing there.")
        case .refused(let problem):
            lines.append("Not run: \(problem)")
        }

        if let history = failure.history {
            if let name = failure.caseName {
                lines.append("History made by hand, \"\(name)\":")
            } else {
                lines.append("Smallest history found (\(failure.choicesAfter) of \(failure.choicesBefore) choices kept, "
                    + "after \(failure.shrinkRuns) shrinking runs):")
            }
            let text = describe?(history) ?? description(of: history)
            lines.append(text.split(separator: "\n", omittingEmptySubsequences: false).map { "  " + $0 }.joined(separator: "\n"))
        }
        if let run = failure.run, let seed = failure.historySeed {
            let of = outcome.config.replay == nil ? outcome.config.runs : 1
            let random = outcome.config.seedIsRandom ? " (random)" : ""
            lines.append("Generated history \(run) of \(of); campaign seed \(hex(outcome.config.seed))\(random); "
                + "history seed \(hex(seed)).")
        }
        if case .refused = failure.kind {} else {
            lines.append((failure.historySeed == nil ? "Rerun" : "Replay") + ", from the repository's root:")
            lines.append("  " + OracleReplay.command(lawID: law.id, historySeed: failure.historySeed, identity: identity))
            if failure.caseName == nil {
                lines.append("Once it is understood, keep this history as an OracleCase named for its finding.")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// A history's steps one a line, numbered; anything else as Swift
    /// describes it.
    static func description<History>(of history: History) -> String {
        guard let steps = history as? [Any] else { return String(describing: history) }
        if steps.isEmpty { return "(no steps)" }
        return steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }
}
