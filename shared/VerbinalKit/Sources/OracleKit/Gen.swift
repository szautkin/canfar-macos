// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A generator (plan 95): makes a value from choices. All choices are 0 for
/// the simplest value, so the shrinker needs to know only the choices.
public struct Gen<Value> {
    public let generate: (Choices) -> Value

    public init(_ generate: @escaping (Choices) -> Value) {
        self.generate = generate
    }

    public func map<T>(_ transform: @escaping (Value) -> T) -> Gen<T> {
        Gen<T> { transform(self.generate($0)) }
    }

    public func flatMap<T>(_ next: @escaping (Value) -> Gen<T>) -> Gen<T> {
        Gen<T> { choices in next(self.generate(choices)).generate(choices) }
    }

    public static func constant(_ value: Value) -> Gen<Value> {
        Gen { _ in value }
    }

    /// One of `values`; the first is the simplest.
    public static func element(of values: [Value]) -> Gen<Value> {
        precondition(!values.isEmpty, "no value to choose from")
        return Gen { choices in values[Int(choices.draw(below: UInt64(values.count)))] }
    }

    /// One of the generators, each as often as the others; the first is the
    /// simplest.
    public static func oneOf(_ generators: [Gen<Value>]) -> Gen<Value> {
        weighted(generators.map { (1, $0) })
    }

    /// One of the generators, each as often as its weight says; the first is
    /// the simplest.
    public static func weighted(_ generators: [(weight: Int, gen: Gen<Value>)]) -> Gen<Value> {
        precondition(!generators.isEmpty && generators.allSatisfy { $0.weight > 0 }, "weights must be positive")
        let total = generators.reduce(0) { $0 + $1.weight }
        return Gen { choices in
            var pick = Int(choices.draw(below: UInt64(total)))
            for generator in generators {
                if pick < generator.weight { return generator.gen.generate(choices) }
                pick -= generator.weight
            }
            preconditionFailure("a pick below the total falls in a weight")
        }
    }

    /// Lists with a length in `count`: half-way through it on average. Each
    /// element past the least is preceded by a choice to go on, and 0 stops,
    /// so deleting choices shortens the list.
    public func array(_ count: ClosedRange<Int> = 0...20) -> Gen<[Value]> {
        Gen<[Value]>.history(count, from: (), step: { _ in self }, apply: { _, _ in })
    }

    /// A history (plan 95): each step generated from the state the steps
    /// before it made, so a step is made only where it can happen (choosing
    /// "mine" only when there is a conflict). `apply` moves that state on; it
    /// is the generator's, not the model's. When shrinking drops a step, the
    /// steps after it are generated again from the new state, so every
    /// history stays one that can happen.
    public static func history<State, Step>(
        _ count: ClosedRange<Int>, from initial: State,
        step: @escaping (State) -> Gen<Step>, apply: @escaping (inout State, Step) -> Void
    ) -> Gen<[Step]> where Value == [Step] {
        precondition(count.lowerBound >= 0, "a length is never negative")
        // Going on with a chance of extra/(extra + 1) makes `extra` steps past
        // the least, on average.
        let extra = Double(count.upperBound - count.lowerBound) / 2
        // Never 0, which a very wide count would round to: no list would stop early.
        let stop = max(1, UInt64((1_000_000 / (extra + 1)).rounded()))
        return Gen { choices in
            var state = initial
            var steps: [Step] = []
            while steps.count < count.upperBound {
                if steps.count >= count.lowerBound, !choices.goesOn(stopping: stop, in: 1_000_000) { break }
                let next = step(state).generate(choices)
                apply(&state, next)
                steps.append(next)
            }
            return steps
        }
    }
}

extension Gen where Value == Int {
    /// Integers in `range`: 0 first when it is there, else the bound nearest
    /// to it; then outward, a positive before its negative.
    public static func int(_ range: ClosedRange<Int>) -> Gen<Int> {
        precondition(range.lowerBound > Int.min / 2 && range.upperBound < Int.max / 2, "a range this wide has no simplest order")
        let count = UInt64(range.upperBound - range.lowerBound) + 1
        return Gen { choices in ordered(choices.draw(below: count), in: range) }
    }

    /// The `choice`-th integer of `range`, simplest first.
    static func ordered(_ choice: UInt64, in range: ClosedRange<Int>) -> Int {
        let low = range.lowerBound, high = range.upperBound
        if low >= 0 { return low + Int(choice) }
        if high <= 0 { return high - Int(choice) }
        let below = UInt64(-low), above = UInt64(high), both = min(below, above)
        if choice <= 2 * both {
            let distance = Int((choice + 1) / 2)
            return choice % 2 == 1 ? distance : -distance
        }
        let further = Int(both) + Int(choice - 2 * both)
        return above > below ? further : -further
    }
}

extension Gen where Value == Bool {
    /// False first.
    public static var bool: Gen<Bool> {
        Gen { choices in choices.draw(below: 2) == 1 }
    }
}

extension Gen where Value == Double {
    /// Numbers in `range`. The simplest is 0 when it is there, else the
    /// lower bound. A tenth of them are the range's edges, -0 and
    /// `specials`, where numeric code breaks. The rest are spread evenly.
    public static func double(_ range: ClosedRange<Double>, specials: [Double] = []) -> Gen<Double> {
        precondition(range.lowerBound.isFinite && range.upperBound.isFinite, "a range needs finite bounds")
        let simplest = range.contains(0) ? 0 : range.lowerBound
        var edges = [range.lowerBound, range.upperBound] + specials.filter { range.contains($0) }
        if range.contains(0) { edges.append(-0.0) }
        return Gen { choices in
            switch choices.draw(below: 10) {
            case 0:
                return simplest
            case 1:
                return edges[Int(choices.draw(below: UInt64(edges.count)))]
            default:
                let unit = Double(choices.draw(below: 1 << 53)) / Double(UInt64(1) << 53)
                let span = range.upperBound - range.lowerBound
                // A span past the largest number would give infinity, or NaN.
                return span.isFinite ? range.lowerBound + unit * span
                    : range.lowerBound * (1 - unit) + range.upperBound * unit
            }
        }
    }
}

extension Gen where Value == String {
    /// Strings of `alphabet`'s characters, with a length in `length`.
    public static func string(from alphabet: String, _ length: ClosedRange<Int> = 0...12) -> Gen<String> {
        let characters = Array(alphabet)
        precondition(!characters.isEmpty, "an alphabet needs a character")
        return Gen<Character>.element(of: characters).array(length).map { String($0) }
    }

    /// Text as people and services give it: plain words most of the time,
    /// and now and then a case where text code breaks. "" is the simplest.
    public static var text: Gen<String> {
        weighted([
            (1, constant("")),
            (6, string(from: "abcdefghijklmnopqrstuvwxyz ABCXYZ0123456789-_", 1...16)),
            (3, element(of: oddTexts)),
        ])
    }

    /// Where text code breaks: blanks, accents composed and not, emoji made
    /// of several scalars, right to left, a NUL, line breaks, quotes, path
    /// and URL characters, markup, separators, and a long line.
    public static var oddTexts: [String] {
        [
            " ", "  padded  ", "é", "e\u{0301}", "Données de l’étoile", "😀", "👩‍🔬", "שלום", "a\u{0000}b",
            "line\nbreak", "tab\there", "\"quoted\"", "it's", "a/b", "../up", "%20", "<tag>", "a,b;c",
            String(repeating: "long ", count: 60),
        ]
    }
}
