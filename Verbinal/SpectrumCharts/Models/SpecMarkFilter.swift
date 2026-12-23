// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The marks the person is looking for (plan 55 tier 1.4): words of their
/// labels or places, a kind, whose. One filter for the list, the plot and
/// the overview, and for the tools.
struct SpecMarkFilter: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case all, lines, bands, labels }
    enum Author: String, CaseIterable, Sendable { case anyone, mine, assistant }

    var text = ""
    var kind = Kind.all
    var author = Author.anyone

    var words: [String] { MarkSummary.searchWords(text) }
    var isActive: Bool { !words.isEmpty || kind != .all || author != .anyone }

    /// `mark` is one looked for, its place read in `unit`.
    func matches(_ mark: Mark, in unit: SpectralUnit) -> Bool { matches(mark, words: words, in: unit) }

    /// `words` are `self.words`, folded once for a list of marks.
    fileprivate func matches(_ mark: Mark, words: [String], in unit: SpectralUnit) -> Bool {
        switch kind {
        case .all: break
        case .lines: guard mark.kind == .line else { return false }
        case .bands: guard mark.kind == .band else { return false }
        case .labels: guard mark.kind == .callout || mark.kind == .text else { return false }
        }
        switch author {
        case .anyone: break
        case .mine: guard mark.author != .agent else { return false }
        case .assistant: guard mark.author == .agent else { return false }
        }
        // No words: no place to write out for each mark.
        return words.isEmpty || MarkSummary.holds(mark, words, place: SpectralMarks.place(of: mark, in: unit))
    }
}

/// A source's marks on its spectral axis, in order along the axis shown,
/// and the ones the filter lets through.
struct SpecMarkList: Equatable {
    let all: [Mark]
    let shown: [Mark]
    /// The marks the filter leaves out, drawn faint; empty with no filter.
    let dimmed: Set<String>

    static let empty = SpecMarkList(all: [], shown: [], dimmed: [])

    init(all: [Mark], shown: [Mark], dimmed: Set<String>) {
        self.all = all
        self.shown = shown
        self.dimmed = dimmed
    }

    init(marks: [Mark], filter: SpecMarkFilter, unit: SpectralUnit) {
        all = SpectralMarks.sorted(marks.filter { $0.anchor.space == .spectral }, in: unit)
        guard filter.isActive else { shown = all; dimmed = []; return }
        let words = filter.words
        var kept: [Mark] = []
        var left: Set<String> = []
        for mark in all {
            if filter.matches(mark, words: words, in: unit) { kept.append(mark) } else { left.insert(mark.id) }
        }
        shown = kept
        dimmed = left
    }
}
