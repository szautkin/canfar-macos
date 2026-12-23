// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Marks in words: the rows of the Marks list, and what Copy Position puts
/// on the clipboard. Kept apart from the panel because the wording is the
/// part worth testing — a row that does not say *where* a mark is cannot
/// find one whose subject is off screen.
enum MarkSummary {

    static func kindName(_ kind: Mark.Kind) -> String {
        switch kind {
        case .circle: return String(localized: "circle")
        case .rect: return String(localized: "box")
        case .callout: return String(localized: "callout")
        case .text: return String(localized: "text")
        case .band: return String(localized: "band")
        case .line: return String(localized: "line")
        }
    }

    /// The row's headline: its words, or its kind when it has none — an
    /// empty row cannot be clicked on purpose.
    static func title(_ mark: Mark) -> String {
        let text = mark.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "(\(kindName(mark.kind)))" : text
    }

    /// Where it is, in the space it is pinned in, named — "512, 384" is
    /// three different places as a pixel, a degree or a voxel.
    static func place(_ anchor: Mark.Anchor) -> String {
        // A synced or old mark may hold a number no `Int` can: it has no words.
        let whole = { (v: Double) in Int(exactly: v.rounded()) }
        switch anchor.space {
        case .imagePixel:
            guard let x = whole(anchor.x), let y = whole(anchor.y) else { return "—" }
            return String(localized: "pixel \(x), \(y)")
        case .sky:
            return Sexagesimal.searchPair(ra: anchor.x, dec: anchor.y) ?? "—"
        case .data:
            guard let x = whole(anchor.x), let y = whole(anchor.y), let z = whole(anchor.z) else { return "—" }
            return String(localized: "voxel \(x), \(y), channel \(z)")
        case .spectral:
            return spectralPlace(anchor.x)
        }
    }

    /// A wavelength in metres as an astronomer writes it: Å in the UV and
    /// optical, µm in the infrared, GHz in the radio.
    static func spectralPlace(_ metres: Double, locale: Locale = .current) -> String {
        guard metres.isFinite, metres > 0 else { return "—" }
        let f = FloatingPointFormatStyle<Double>(locale: locale).precision(.significantDigits(1...8)).grouping(.never)
        if metres < 1e-6 { return "λ \((metres * 1e10).formatted(f)) Å" }
        if metres < 1e-3 { return "λ \((metres * 1e6).formatted(f)) µm" }
        return "ν \((PhysicalConstants.codata2018.speedOfLight / metres / 1e9).formatted(f)) GHz"
    }

    /// The row's second line. Only an agent's marks say whose they are: a
    /// list where every row ends "by you" says nothing.
    static func detail(_ mark: Mark) -> String {
        let body = "\(kindName(mark.kind)) — \(place(mark.anchor))"
        return mark.author == .agent ? String(localized: "\(body) — by the assistant") : body
    }

    /// The marks whose words or place hold `filter` — someone looking
    /// through thirty marks may remember where one was, not what it said.
    static func filtered(_ marks: [Mark], by filter: String) -> [Mark] {
        let words = searchWords(filter)
        guard !words.isEmpty else { return marks }
        return marks.filter { holds($0, words, place: detail($0)) }
    }

    /// What is looked for, word by word, folded as `holds` reads a mark.
    static func searchWords(_ text: String) -> [String] {
        folded(text).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Every word is in the mark's words, its kind or `place`: "Ha", "H alpha"
    /// and "Hα" all find "Hα"; "OIII" finds "[O III]"; "656" finds a line at
    /// 656.28 nm (plan 55 tier 1.4).
    static func holds(_ mark: Mark, _ words: [String], place: String) -> Bool {
        guard !words.isEmpty else { return true }
        let text = folded(mark.text)
        let haystack = [text, text.filter { !$0.isWhitespace && $0 != "-" }, mark.kind.rawValue,
                        folded(kindName(mark.kind)), folded(place)].joined(separator: " ")
        return words.allSatisfy { haystack.contains($0) }
    }

    /// Lowercase, without accents, Greek letters by their names.
    static func folded(_ text: String) -> String {
        let plain = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        guard plain.contains(where: { greek[$0] != nil }) else { return plain }
        return plain.reduce(into: "") { out, c in out += greek[c] ?? String(c) }
    }

    private static let greek: [Character: String] = [
        "α": "alpha", "β": "beta", "γ": "gamma", "δ": "delta", "ε": "epsilon", "ζ": "zeta", "η": "eta", "θ": "theta",
        "ι": "iota", "κ": "kappa", "λ": "lambda", "μ": "mu", "µ": "mu", "ν": "nu", "ξ": "xi", "ο": "omicron", "π": "pi",
        "ρ": "rho", "σ": "sigma", "τ": "tau", "υ": "upsilon", "φ": "phi", "χ": "chi", "ψ": "psi", "ω": "omega",
    ]

    /// Copy Position: the sky as the Search box reads it, when there is one
    /// (`sky`, for a pixel mark on an image with a WCS); otherwise the
    /// pixel or voxel, labelled so it is not taken for degrees.
    static func clipboardText(_ mark: Mark, sky: (ra: Double, dec: Double)?) -> String {
        if let sky, let pair = Sexagesimal.searchPair(ra: sky.ra, dec: sky.dec) { return pair }
        let n = { (v: Double) in String(format: "%.2f", v) }
        switch mark.anchor.space {
        case .sky:
            // The anchor is itself the place on the sky, in degrees.
            return Sexagesimal.searchPair(ra: mark.anchor.x, dec: mark.anchor.y)
                ?? "ra=\(mark.anchor.x), dec=\(mark.anchor.y) deg"
        case .imagePixel: return "x=\(n(mark.anchor.x)), y=\(n(mark.anchor.y)) px"
        case .data: return "x=\(n(mark.anchor.x)), y=\(n(mark.anchor.y)), channel=\(n(mark.anchor.z))"
        case .spectral: return spectralPlace(mark.anchor.x, locale: Locale(identifier: "en_US_POSIX"))
        }
    }
}
