// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Which control an agent meant. An agent names a control in whatever words
/// it has; they must land on exactly one or on none — pointing confidently
/// at the wrong thing is worse than saying the name did not match.
enum UIPointerMatcher {

    /// One thing on screen that can be pointed at.
    struct Target: Sendable, Equatable {
        /// Stable across runs and languages.
        let id: String
        /// What it says to a person — localized, so not the identifier, but
        /// very often what an agent was told to look for.
        let label: String
        /// Where it lives ("search", "settings.agent", …).
        let screen: String
        /// A control a person acts on — what a name means when a caption and
        /// its control share it.
        var control = true
        /// Where it is in the caller's list, to find it again.
        var index = 0
    }

    /// Case, spaces and punctuation (an ellipsis, a colon) are not part of
    /// what somebody meant.
    static func normalise(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    /// The one target meant, or nil when none matched or several did equally
    /// well. Tiers, strongest first, each resolved before the next: the id,
    /// the label, the label's leading part ("CFHT" in "CFHT, 15 items"), a
    /// label containing the words, an id containing them. In a
    /// tier, a caption and the one control it names are one answer: the
    /// control.
    static func best(_ targets: [Target], for query: String) -> Target? {
        let hits = matches(targets, for: query)
        return hits.count == 1 ? hits[0] : nil
    }

    /// What `query` names, in the first tier that names anything: one is
    /// the answer, two or more equally a question, none a miss. A miss and
    /// a question are told apart: "nothing is called" is not "two are"
    /// (QA 77, 77-A-1).
    static func matches(_ targets: [Target], for query: String) -> [Target] {
        let wanted = normalise(query)
        guard !wanted.isEmpty else { return [] }
        let known = targets.map { (target: $0, id: normalise($0.id), label: normalise($0.label)) }
        let tiers: [((target: Target, id: String, label: String)) -> Bool] = [
            { $0.id == wanted },
            { $0.label == wanted },
            { normalise(lead($0.target.label)) == wanted },
            { $0.label.contains(wanted) },
            { $0.id.contains(wanted) },
        ]
        for tier in tiers {
            let hits = known.filter(tier).map(\.target)
            if hits.count == 1 { return hits }
            let controls = hits.filter(\.control)
            if hits.count > 1, controls.count == 1 { return controls }
            if hits.count > 1 { return hits }   // two is a question, not an answer
        }
        return []
    }

    /// A label's leading part: up to its first comma, dash or dot — the
    /// name a person says of "CFHT, 15 items, expanded" or "notebook1,
    /// astroml:latest".
    static func lead(_ label: String) -> String {
        let stops = [",", " — ", " · ", " - ", " ("]
        let cut = stops.compactMap { label.range(of: $0)?.lowerBound }.min()
        return cut.map { String(label[..<$0]) } ?? label
    }

    /// What to offer after a miss: names sharing a word first, then the rest.
    static func candidates(_ targets: [Target], for query: String, limit: Int = 12) -> [Target] {
        let all = query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        // Short words only when there is nothing longer: "RA", "OK".
        let long = all.filter { $0.count >= 3 }
        let words = Set(long.isEmpty ? all : long)
        var near: [Target] = [], rest: [Target] = []
        for target in targets {
            let label = normalise(target.label), id = normalise(target.id)
            if words.contains(where: { label.contains($0) || id.contains($0) }) { near.append(target) } else { rest.append(target) }
        }
        return Array((near + rest.sorted { $0.id < $1.id }).prefix(limit))
    }
}
