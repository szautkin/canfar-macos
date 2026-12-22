// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A single FITS header card (keyword = value / comment).
public struct FITSCard: Sendable {
    public let keyword: String
    public let value: String
    public let comment: String

    public init(keyword: String, value: String, comment: String) {
        self.keyword = keyword
        self.value = value
        self.comment = comment
    }

    /// The value as text: a string's quotes and padding gone.
    /// Only an opening quote and its partner go: the parser has unquoted
    /// already, and a primed filter's name (`g'`) ends in one of its own.
    public var text: String {
        var text = value.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("'") {
            text.removeFirst()
            if text.hasSuffix("'") { text.removeLast() }
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}

/// Parsed FITS header with typed accessors.
public struct FITSHeader: Sendable {
    private var cards: [String: FITSCard] = [:]
    public private(set) var orderedCards: [FITSCard] = []

    public init() {}

    public mutating func add(_ card: FITSCard) {
        cards[card.keyword] = card
        orderedCards.append(card)
    }

    public func string(_ key: String) -> String? {
        cards[key]?.text
    }

    public func int(_ key: String, fallback: Int = 0) -> Int {
        intIfPresent(key) ?? fallback
    }

    /// Nil when the card is missing or holds no integer — where 0 would mean something.
    public func intIfPresent(_ key: String) -> Int? {
        cards[key].flatMap { Int($0.value.trimmingCharacters(in: .whitespaces)) }
    }

    public func double(_ key: String, fallback: Double = 0.0) -> Double {
        guard let card = cards[key] else { return fallback }
        // FITS writes double precision with a D exponent too (`1.5D-07`).
        let text = card.value.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "D", with: "E", options: .caseInsensitive)
        return Double(text) ?? fallback
    }

    public func bool(_ key: String, fallback: Bool = false) -> Bool {
        switch cards[key]?.value.trimmingCharacters(in: .whitespaces) {
        case "T": return true
        case "F": return false
        default: return fallback
        }
    }

    public func contains(_ key: String) -> Bool { cards[key] != nil }

    // Standard image keywords
    public var bitpix: Int { int("BITPIX") }
    public var naxis: Int { int("NAXIS") }
    public var naxis1: Int { int("NAXIS1") }
    public var naxis2: Int { int("NAXIS2") }
    public var bscale: Double { double("BSCALE", fallback: 1.0) }
    public var bzero: Double { double("BZERO", fallback: 0.0) }
}
