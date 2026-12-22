// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import XCTest

/// The code did not do what the model says (plan 95): at which check, and
/// both sides.
public struct OracleViolation: Error, Equatable, Sendable, CustomStringConvertible {
    /// The check, as its oracle names it: "the note's tags on Mac B".
    public let what: String
    public let expected: String
    public let observed: String

    public init(what: String, expected: String, observed: String) {
        self.what = what
        self.expected = expected
        self.observed = observed
    }

    /// Where the two first differ, line by line, when either takes more
    /// than one line; nil otherwise.
    public var difference: String? {
        let expectedLines = expected.components(separatedBy: "\n")
        let observedLines = observed.components(separatedBy: "\n")
        guard expectedLines.count > 1 || observedLines.count > 1 else { return nil }
        let common = min(expectedLines.count, observedLines.count)
        let first = (0..<common).first { expectedLines[$0] != observedLines[$0] } ?? common
        // Two values unequal that read the same (a NaN): no line to point at.
        guard first < max(expectedLines.count, observedLines.count) else { return nil }
        func line(_ lines: [String]) -> String { first < lines.count ? lines[first] : "(nothing more)" }
        var (wanted, seen) = (line(expectedLines), line(observedLines))
        let (bare, seenBare) = (wanted.trimmingCharacters(in: .whitespaces), seen.trimmingCharacters(in: .whitespaces))
        // Lines apart only in their blanks are quoted, blanks and all.
        (wanted, seen) = bare == seenBare ? ("\"\(wanted)\"", "\"\(seen)\"") : (bare, seenBare)
        return "line \(first + 1): expected \(wanted); observed \(seen)"
    }

    public var description: String {
        var text = "Violation: \(what)\n  expected: \(Self.indented(expected))\n  observed: \(Self.indented(observed))"
        if let difference { text += "\n  first difference: \(difference)" }
        return text
    }

    private static func indented(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: "\n            ")
    }
}

extension Oracle {
    /// The check: `observed` is what the code did, `expected` what the model
    /// says. Throws a violation naming `what` when they differ.
    public static func check<T: Equatable>(_ observed: T, _ expected: T, _ what: String) throws {
        guard observed != expected else { return }
        throw OracleViolation(what: what, expected: dumped(expected), observed: dumped(observed))
    }

    /// A constraint: `holds` must be true at this checkpoint. `observed`
    /// says what was seen when it is not.
    public static func require(_ holds: Bool, _ what: String, observed: @autoclosure () -> String = "") throws {
        guard !holds else { return }
        throw OracleViolation(what: what, expected: "it holds", observed: observed())
    }

    /// For a calibration: the violation the check in `body` throws on the
    /// wrong answer it is given, or nil when it lets the wrong answer
    /// through and so cannot see that kind of bug. A check that throws
    /// anything else judged nothing: that fails the test here, whether it
    /// wants a violation or none.
    public static func rejection(file: StaticString = #filePath, line: UInt = #line,
                                 _ body: () throws -> Void) -> OracleViolation? {
        do {
            try body()
            return nil
        } catch let violation as OracleViolation {
            return violation
        } catch {
            XCTFail("The check threw \(error) instead of judging the answer.", file: file, line: line)
            return nil
        }
    }

    /// A value as `dump` writes it: every field, nested ones too. A value of
    /// one line goes without the "- " `dump` puts before it.
    static func dumped<T>(_ value: T) -> String {
        var text = ""
        dump(value, to: &text)
        text = text.trimmingCharacters(in: .newlines)
        if !text.contains("\n"), text.hasPrefix("- ") { return String(text.dropFirst(2)) }
        return text
    }
}
