// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// A sentence the person reads in their language: its English template — a
/// key of the app's strings, `%@` for each value in order — and the values.
/// Tools read its English. One definition, so the screen and the tools
/// never say two things.
public struct AnalysisSaying: Codable, Sendable, Equatable {
    public let template: String
    public let values: [String]

    public init(_ template: String, _ values: [String] = []) {
        self.template = template
        self.values = values
    }

    public var english: String { Self.fill(template, values) }

    /// `template` with each `%@` replaced by the next of `values`.
    public static func fill(_ template: String, _ values: [String]) -> String {
        var out = ""
        var rest = values[...]
        var remaining = template[...]
        while let range = remaining.range(of: "%@") {
            out += remaining[..<range.lowerBound]
            out += rest.popFirst() ?? ""
            remaining = remaining[range.upperBound...]
        }
        return out + remaining
    }
}

/// A change that answers a caution before a run or a warning after it (plan
/// 59 M3): parameters set, the band set or cleared, facts said of a source
/// (M4), a source left out — and whether it runs again with them at once.
/// The Inspector draws one as a button that applies it; a tool's answer
/// gives it as the calls to make. A recipe sends its remedies beside each
/// warning's `args`, as this reads them.
public struct AnalysisRemedy: Codable, Sendable, Equatable {
    /// What a remedy changes. Each has its button and its tool form (the
    /// parity guardrail holds them to it).
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case parameter, band, fact, leaveOut, runAgain
    }

    /// The band: the whole spectrum, or this one.
    public enum BandChange: Codable, Sendable, Equatable {
        case whole
        case band(AnalysisBand)

        public init(from decoder: Decoder) throws {
            if let text = try? decoder.singleValueContainer().decode(String.self) {
                guard text == "whole" else {
                    throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "a band is \"whole\" or one"))
                }
                self = .whole
                return
            }
            self = .band(try AnalysisBand(from: decoder))
        }

        public func encode(to encoder: Encoder) throws {
            switch self {
            case .whole:
                var container = encoder.singleValueContainer()
                try container.encode("whole")
            case .band(let band):
                try band.encode(to: encoder)
            }
        }
    }

    /// Facts said of one source, by its identity: `{"source": …, "medium": "air"}`.
    public struct FactChange: Codable, Sendable, Equatable {
        public var source: String
        public var facts: SourceFacts

        public init(source: String, facts: SourceFacts) {
            self.source = source
            self.facts = facts
        }

        private enum CodingKeys: String, CodingKey { case source }

        public init(from decoder: Decoder) throws {
            source = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .source)
            facts = try SourceFacts(from: decoder)
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(source, forKey: .source)
            try facts.encode(to: encoder)
        }
    }

    public var code: String
    /// Its English, for tools; the app says it by `code` from the wording.
    public var text: String
    /// The numbers and names in it, by name.
    public var args: [String: JSONValue]?
    /// Parameters it sets, by name.
    public var set: [String: JSONValue]?
    public var band: BandChange?
    public var facts: [FactChange]?
    /// Sources it leaves out, by identity.
    public var leaveOut: [String]?
    /// Runs again with the change at once; else the change waits in the form.
    public var run: Bool

    public init(code: String, text: String, args: [String: JSONValue]? = nil, set: [String: JSONValue]? = nil,
                band: BandChange? = nil, facts: [FactChange]? = nil, leaveOut: [String]? = nil, run: Bool = false) {
        self.code = code
        self.text = text
        self.args = args
        self.set = set
        self.band = band
        self.facts = facts
        self.leaveOut = leaveOut
        self.run = run
    }

    private enum CodingKeys: String, CodingKey { case code, text, args, set, band, facts, leaveOut, run }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        code = try container.decode(String.self, forKey: .code)
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        args = try container.decodeIfPresent([String: JSONValue].self, forKey: .args)
        set = try container.decodeIfPresent([String: JSONValue].self, forKey: .set)
        band = try container.decodeIfPresent(BandChange.self, forKey: .band)
        facts = try container.decodeIfPresent([FactChange].self, forKey: .facts)
        leaveOut = try container.decodeIfPresent([String].self, forKey: .leaveOut)
        run = try container.decodeIfPresent(Bool.self, forKey: .run) ?? false
    }

    /// What it changes.
    public var kinds: Set<Kind> {
        var kinds: Set<Kind> = []
        if !(set ?? [:]).isEmpty { kinds.insert(.parameter) }
        if band != nil { kinds.insert(.band) }
        if !(facts ?? []).isEmpty { kinds.insert(.fact) }
        if !(leaveOut ?? []).isEmpty { kinds.insert(.leaveOut) }
        if run { kinds.insert(.runAgain) }
        return kinds
    }

    /// Its sentence for the person: the wording of its code, filled from its
    /// args; nil for a code this build does not word, which is said in `text`.
    public func saying(analysis: String) -> AnalysisSaying? {
        AnalysisWording.saying(AnalysisWording.remedies, code: code, analysis: analysis, args: args ?? [:])
    }

    /// What is wrong with it as a remedy of `descriptor`: a parameter it does
    /// not have, or a value it would refuse. Empty when it holds.
    public func problems(for descriptor: AnalysisDescriptor) -> [String] {
        var problems: [String] = []
        for (name, value) in (set ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let parameter = descriptor.parameter(name) else {
                problems.append("remedy \(code) sets \(name), which is not one of its parameters")
                continue
            }
            if case .failure(let problem) = parameter.checked(value) {
                problems.append("remedy \(code) sets \(name), which \(problem.english)")
            }
        }
        if band != nil, descriptor.inputs.band == .none { problems.append("remedy \(code) sets a band, which it takes none of") }
        if band == .whole, descriptor.inputs.band == .required { problems.append("remedy \(code) asks for the whole spectrum, and it needs a band") }
        if case .band(let asked)? = band,
           !(asked.lower.isFinite && asked.upper.isFinite && asked.lower < asked.upper && !asked.unit.isEmpty) {
            problems.append("remedy \(code) sets a band that is not [from, to] in a unit")
        }
        if (facts ?? []).contains(where: { $0.source.isEmpty || $0.facts.isEmpty }) {
            problems.append("remedy \(code) says facts of no source, or none of one")
        }
        if let leaveOut, !leaveOut.isEmpty, descriptor.inputs.count.upperBound == 1 || leaveOut.contains("") {
            problems.append("remedy \(code) leaves out a source it cannot")
        }
        // Running again alone would answer the same.
        if kinds.subtracting([.runAgain]).isEmpty { problems.append("remedy \(code) changes nothing") }
        return problems
    }
}
