// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Marks on a spectrum (plan 55 tier 1.4): made in the unit the spectrum
/// is shown in and kept as wavelengths in metres (`Mark.Anchor.Space
/// .spectral`), so a mark stays on its feature whatever unit is shown next.
enum SpectralMarks {
    /// A line mark at `value` in `unit`.
    static func line(at value: Double, unit: SpectralUnit, text: String, author: Mark.Author, id: String) -> Mark? {
        guard let metres = unit.metres(value) else { return nil }
        return Mark(id: id, kind: .line, anchor: .init(space: .spectral, x: metres, y: 0), extent: nil, text: text,
                    author: author, style: nil, createdAt: Date())
    }

    /// A band mark over `range` in `unit` — its ends as wavelengths, so a
    /// frequency range is the same stretch of the spectrum.
    static func band(_ range: ClosedRange<Double>, unit: SpectralUnit, text: String, author: Mark.Author, id: String) -> Mark? {
        guard let a = unit.metres(range.lowerBound), let b = unit.metres(range.upperBound), a != b else { return nil }
        let half = abs(b - a) / 2
        return Mark(id: id, kind: .band, anchor: .init(space: .spectral, x: (a + b) / 2, y: 0),
                    extent: .init(halfWidth: half, halfHeight: half), text: text, author: author, style: nil, createdAt: Date())
    }

    /// A label at `value` in `unit` and `flux` in the file's own flux unit.
    static func label(at value: Double, flux: Double, unit: SpectralUnit, text: String, author: Mark.Author, id: String,
                      callout: Bool) -> Mark? {
        guard let metres = unit.metres(value), flux.isFinite else { return nil }
        return Mark(id: id, kind: callout ? .callout : .text, anchor: .init(space: .spectral, x: metres, y: flux), extent: nil,
                    text: text, author: author, style: nil, createdAt: Date())
    }

    /// Where a spectral mark is in `unit`: a band's two ends, or a single
    /// place as a range of nothing. Nil for a mark not on a spectrum.
    static func span(of mark: Mark, in unit: SpectralUnit) -> ClosedRange<Double>? {
        guard mark.anchor.space == .spectral else { return nil }
        let half = mark.kind == .band ? (mark.extent?.halfWidth ?? 0) : 0
        guard let a = unit.value(fromMetres: mark.anchor.x - half), let b = unit.value(fromMetres: mark.anchor.x + half) else {
            return nil
        }
        return min(a, b)...max(a, b)
    }

    /// Where it is, in `unit`: "656.28 nm", a band "655.9–656.6 nm".
    static func place(of mark: Mark, in unit: SpectralUnit) -> String {
        guard let span = span(of: mark, in: unit) else { return MarkSummary.place(mark.anchor) }
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...7)).grouping(.never)
        return mark.kind == .band
            ? "\(span.lowerBound.formatted(f))–\(span.upperBound.formatted(f)) \(unit.label)"
            : "\(span.lowerBound.formatted(f)) \(unit.label)"
    }

    /// The list row's second line: its kind and place in the unit shown,
    /// and an assistant's saying so.
    static func detail(_ mark: Mark, in unit: SpectralUnit) -> String {
        let body = "\(MarkSummary.kindName(mark.kind)) · \(place(of: mark, in: unit))"
        return mark.author == .agent ? String(localized: "\(body) — by the assistant") : body
    }

    /// Along the axis as `unit` draws it, left to right — in GHz the reverse
    /// of wavelength.
    static func sorted(_ marks: [Mark], in unit: SpectralUnit) -> [Mark] {
        let keyed = marks.map { (mark: $0, at: span(of: $0, in: unit)?.lowerBound ?? .infinity) }
        return keyed.sorted { $0.at != $1.at ? $0.at < $1.at : $0.mark.id < $1.mark.id }.map(\.mark)
    }

    /// The mark after `current` in `marks` (`forward`), or before it; from the
    /// first or the last when none is current, round at the ends.
    static func step(_ marks: [Mark], from current: String?, forward: Bool) -> Mark? {
        guard !marks.isEmpty else { return nil }
        guard let current, let index = marks.firstIndex(where: { $0.id == current }) else {
            return forward ? marks.first : marks.last
        }
        return marks[(index + (forward ? 1 : marks.count - 1)) % marks.count]
    }
}
