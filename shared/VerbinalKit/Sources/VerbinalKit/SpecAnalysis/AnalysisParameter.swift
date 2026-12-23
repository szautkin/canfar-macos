// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// One typed parameter of an analysis: its form field, its schema property
/// and its check before a run (design by contract) are all read from it.
public struct AnalysisParameter: Sendable, Equatable {
    /// The key: in the tool's arguments, the request and the recipe's inputs.
    public let name: String
    public let title: String
    /// What it does, in a sentence: the field's help and the schema's text.
    public let help: String
    public let kind: Kind
    /// What a viewer can fill it with from what the person selected, for
    /// them to see and change; nil when it waits for them.
    public let suggested: Suggestion?
    /// A number with no default that a run can go without (plan 66: moments'
    /// rms): given nothing, it is nothing (`null`), not missing.
    public let optional: Bool
    /// A number that means nothing at zero or below (a noise level): refused before the run.
    public let aboveZero: Bool

    public init(_ name: String, _ title: String, _ kind: Kind, help: String, suggested: Suggestion? = nil,
                optional: Bool = false, aboveZero: Bool = false) {
        self.name = name
        self.title = title
        self.kind = kind
        self.help = help
        self.suggested = suggested
        self.optional = optional
        self.aboveZero = aboveZero
    }

    /// A value a viewer offers before the person types one.
    public enum Suggestion: Sendable, Equatable {
        /// The band's strongest departures from its edges' line
        /// (`Spectrum1D.strongestDepartures`), as many as the parameter
        /// `countFrom` says, else one.
        case bandPeaks(countFrom: String?)
        /// The value `value` that a run of `analysis` answered for the same
        /// source, by `rule` (plan 68 T5): Baseline's rms and channels for
        /// Line moments. Never another source's. The form fills it, and an
        /// analysis tool takes it when it is not given (QA 2026-11-14).
        case fromRun(analysis: String, value: String, rule: RunValueRule)
        /// The selected source's band marks, as [from, to] ranges in the
        /// unit shown, those inside the band when the run is on one (plan 68
        /// T7): Baseline's line windows.
        case bandMarks
    }

    /// When a run's value is taken, and from which run.
    public enum RunValueRule: Sendable, Equatable {
        /// From the run that made the spectrum, on its product only: a value
        /// of what that run did to it (the baseline's channels, of the
        /// baseline it took off).
        case onItsProduct
        /// From the run that made the spectrum, else that analysis's latest
        /// run on it — only for a spectrum without usable errors, as given it
        /// takes the place of the file's σ (the rms).
        case withoutErrors

        /// The rule, as the tool's schema says it.
        var said: String {
            switch self {
            case .onItsProduct: "from the run that made the spectrum, on that run's product only"
            case .withoutErrors: "from the run that made the spectrum, else that analysis's latest run on it, for a spectrum without usable errors only — given, it takes the place of the file's σ"
            }
        }
    }

    public enum Kind: Sendable, Equatable {
        case number(unit: Unit, range: ClosedRange<Double>?, default: Double?)
        case integer(range: ClosedRange<Int>, default: Int?)
        /// One of `options`, by its id.
        case choice([Option], default: String)
        case flag(default: Bool)
        /// Up to `max` numbers, in `unit`; none given means none.
        case numbers(unit: Unit, max: Int)
        /// Up to `max` ranges of the axis, [from, to] in `unit` — a baseline's
        /// line windows (plan 66 P2); none given means none.
        case ranges(unit: Unit, max: Int)
    }

    public struct Option: Sendable, Equatable {
        public let id: String
        public let title: String
        public init(_ id: String, _ title: String) {
            self.id = id
            self.title = title
        }
    }

    /// A number's unit: a fixed one, or the spectrum's own, in which the
    /// request's band is also given.
    public enum Unit: Sendable, Equatable {
        case none
        case spectral
        case fixed(String)

        var said: String? {
            switch self {
            case .none: nil
            case .spectral: "in the spectral unit the viewer shows"
            case .fixed(let unit): "in \(unit)"
            }
        }
    }

    /// Whether its values are on the spectral axis, in the unit runs are set
    /// up in: converted to the data's for the recipe, and to the unit shown
    /// for the person.
    public var isSpectral: Bool {
        switch kind {
        case .number(.spectral, _, _), .numbers(.spectral, _), .ranges(.spectral, _): true
        default: false
        }
    }

    /// Whether it must be given: it has no default, and a run cannot go without it.
    public var isRequired: Bool {
        if optional { return false }
        return switch kind {
        case .number(_, _, let value): value == nil
        case .integer(_, let value): value == nil
        case .choice, .flag, .numbers, .ranges: false
        }
    }

    /// Its value when it is not given; nil when it must be.
    public var defaultValue: JSONValue? {
        switch kind {
        case .number(_, _, let value): value.map { .double($0) }
        case .integer(_, let value): value.map { .int($0) }
        case .choice(_, let value): .string(value)
        case .flag(let value): .bool(value)
        case .numbers, .ranges: .array([])
        }
    }

    // MARK: - Checking a value

    /// What is wrong with a parameter's value, said without language so the
    /// person's view and an assistant's answer can each say it their way.
    public enum Problem: Error, Sendable, Equatable {
        case missing
        case notA(String)
        case outOfRange(lower: Double, upper: Double)
        case notAnOption([String])
        case tooMany(max: Int)
        case unknown(takes: [String])

        public var english: String {
            switch self {
            case .missing: "is needed"
            case .notA(let type): "must be \(type)"
            case .outOfRange(let lower, let upper): "must be from \(Self.format(lower)) to \(Self.format(upper))"
            case .notAnOption(let options): "must be one of \(options.joined(separator: ", "))"
            case .tooMany(let max): "takes at most \(max)"
            case .unknown(let takes): "is not one of its parameters (\(takes.isEmpty ? "it takes none" : takes.joined(separator: ", ")))"
            }
        }

        static func format(_ number: Double) -> String {
            number.wholeText ?? String(number)
        }
    }

    /// `given` as this parameter takes it: a number for an integer that is
    /// whole, an integer for a number — or what is wrong with it.
    public func checked(_ given: JSONValue?) -> Result<JSONValue, Problem> {
        guard let given, given != .null else {
            return defaultValue.map { .success($0) } ?? (optional ? .success(.null) : .failure(.missing))
        }
        switch kind {
        case .number(_, let range, _):
            guard let number = given.number, number.isFinite else { return .failure(.notA("a number")) }
            if aboveZero, number <= 0 { return .failure(.notA("a number above 0")) }
            if let range, !range.contains(number) {
                return .failure(.outOfRange(lower: range.lowerBound, upper: range.upperBound))
            }
            return .success(.double(number))
        case .integer(let range, _):
            let whole: Int?
            switch given {
            case .int(let value): whole = value
            case .double(let value) where value.isFinite && value == value.rounded(): whole = Int(exactly: value)
            default: return .failure(.notA("a whole number"))
            }
            // Too large for an `Int` is out of any range, not a fraction.
            guard let whole, range.contains(whole) else {
                return .failure(.outOfRange(lower: Double(range.lowerBound), upper: Double(range.upperBound)))
            }
            return .success(.int(whole))
        case .choice(let options, _):
            let ids = options.map(\.id)
            guard case .string(let id) = given, ids.contains(id) else { return .failure(.notAnOption(ids)) }
            return .success(given)
        case .flag:
            guard case .bool = given else { return .failure(.notA("true or false")) }
            return .success(given)
        case .numbers(_, let max):
            guard case .array(let items) = given else { return .failure(.notA("a list of numbers")) }
            var numbers: [JSONValue] = []
            for item in items {
                guard let number = item.number, number.isFinite else { return .failure(.notA("a list of numbers")) }
                numbers.append(.double(number))
            }
            guard numbers.count <= max else { return .failure(.tooMany(max: max)) }
            return .success(.array(numbers))
        case .ranges(_, let max):
            let notRanges = Problem.notA("a list of [from, to] ranges")
            guard case .array(let items) = given else { return .failure(notRanges) }
            var ranges: [JSONValue] = []
            for item in items {
                guard case .array(let ends) = item, ends.count == 2, let a = ends[0].number, let b = ends[1].number,
                      a.isFinite, b.isFinite, a != b else { return .failure(notRanges) }
                ranges.append(.array([.double(Swift.min(a, b)), .double(Swift.max(a, b))]))
            }
            guard ranges.count <= max else { return .failure(.tooMany(max: max)) }
            return .success(.array(ranges))
        }
    }

    // MARK: - Schema

    /// Its JSON Schema property, for the tool.
    public var schemaProperty: JSONValue {
        var property: [String: JSONValue] = [:]
        var said = help
        func say(_ unit: Unit) {
            if let unit = unit.said { said += " \(unit.prefix(1).uppercased() + unit.dropFirst())." }
        }
        switch kind {
        case .number(let unit, let range, let value):
            // One type, even where null leaves it out: some clients refuse a list of types, and with it every tool.
            property["type"] = .string("number")
            if aboveZero { property["exclusiveMinimum"] = .int(0) }
            if let range {
                property["minimum"] = .double(range.lowerBound)
                property["maximum"] = .double(range.upperBound)
            }
            if let value { property["default"] = .double(value) }
            say(unit)
        case .integer(let range, let value):
            property["type"] = .string("integer")
            property["minimum"] = .int(range.lowerBound)
            property["maximum"] = .int(range.upperBound)
            if let value { property["default"] = .int(value) }
        case .choice(let options, let value):
            property["type"] = .string("string")
            property["enum"] = .array(options.map { .string($0.id) })
            property["default"] = .string(value)
        case .flag(let value):
            property["type"] = .string("boolean")
            property["default"] = .bool(value)
        case .numbers(let unit, let max):
            property["type"] = .string("array")
            property["items"] = .object(["type": .string("number")])
            property["maxItems"] = .int(max)
            say(unit)
        case .ranges(let unit, let max):
            property["type"] = .string("array")
            property["items"] = .object(["type": .string("array"), "items": .object(["type": .string("number")]),
                                         "minItems": .int(2), "maxItems": .int(2)])
            property["maxItems"] = .int(max)
            say(unit)
        }
        // Where a value can be had (plan 68 T5): taken as the form fills it, unless given — null leaves it out.
        if case .fromRun(let analysis, let value, let rule)? = suggested {
            said += " Not given, it is \(analysis)'s `\(value)`, \(rule.said), as the form fills it (check_analysis `fromRuns` names the run); null leaves it out."
        }
        property["description"] = .string(said)
        return .object(property)
    }
}

extension Double {
    /// A whole number as one is written, "400" for 400.0; nil for any other.
    var wholeText: String? {
        self == rounded() && abs(self) < 1e15 ? String(Int(self)) : nil
    }
}

extension JSONValue {
    /// A JSON number as a `Double`, whichever way it was decoded.
    var number: Double? {
        switch self {
        case .int(let value): Double(value)
        case .double(let value): value
        default: nil
        }
    }
}
