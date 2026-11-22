// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A file open in Spec Viewer, with the spectra it offers and the one shown
/// (plan 55 tier 1). An ESPaDOnS product offers four; most files, one.
struct SpecSource: Identifiable, Equatable {
    let id: UUID
    /// The file on this Mac.
    let url: URL
    /// What it is known by — `vos:`, `caom:`, or its path (`FileOrigins`).
    let identity: String
    let choices: [SpectrumChoice]
    /// The id of the choice shown.
    var chosen: String
    /// What the person said of it that its file does not say, or says
    /// otherwise (plan 59 M4): kept with the project, laid over every choice.
    var facts: SourceFacts
    /// Who said each fact: the person, or an assistant, its author (2026-11-12).
    var factsBy: [SourceFacts.Name: MadeBy] = [:]

    init(url: URL, identity: String, choices: [SpectrumChoice], facts: SourceFacts = SourceFacts(), id: UUID = UUID()) {
        self.id = id
        self.url = url
        self.identity = identity
        self.choices = choices
        self.facts = facts
        chosen = choices.first?.id ?? ""
    }

    var choice: SpectrumChoice? { choices.first { $0.id == chosen } ?? choices.first }
    /// The spectrum shown, as the file reads.
    var asRead: Spectrum1D? { choice?.spectrum }
    /// The spectrum shown, what the person said laid over it: what the plot
    /// draws and a run sends.
    var spectrum: Spectrum1D? { asRead?.saying(facts) }
    /// Each of its facts and whose it is: read, taken, said or overridden.
    var shownFacts: [SourceFacts.Shown] { asRead.map { SourceFacts.shown($0, said: facts, by: factsBy) } ?? [] }

    /// What the person reads: the object when the header names it, else the file.
    var title: String { spectrum?.observation.object ?? url.lastPathComponent }

    /// What the list says under its title: the spectrum shown (with the short
    /// run id for a derived product so two runs are told apart) and when it
    /// was observed — two epochs of one star are told apart.
    var listDetail: String {
        var name = choice?.name
        if let run = spectrum?.provenance.run?.run, !run.isEmpty, let existing = name, !existing.isEmpty {
            name = "\(existing) (\(run.suffix(4)))"
        }
        return [name, spectrum?.observation.dateObs].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}

/// A run's product, as the person reads where it came from (plan 66 piece 0):
/// "Stack epochs, run 20261110-020504-c1ef, from 1525350i.fits, 1573200i.fits".
extension Spectrum1D.RunProduct {
    var said: String {
        // The descriptor's English title is a key of the app's strings, as the Inspector says it.
        let title = Bundle.main.localizedString(forKey: self.title, value: self.title, table: nil)
        guard !sources.isEmpty else { return String(localized: "\(title), run \(run)") }
        return String(localized: "\(title), run \(run), from \(sources.joined(separator: ", "))")
    }
}
