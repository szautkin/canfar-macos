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

    init(url: URL, identity: String, choices: [SpectrumChoice], id: UUID = UUID()) {
        self.id = id
        self.url = url
        self.identity = identity
        self.choices = choices
        chosen = choices.first?.id ?? ""
    }

    var choice: SpectrumChoice? { choices.first { $0.id == chosen } ?? choices.first }
    var spectrum: Spectrum1D? { choice?.spectrum }

    /// What the person reads: the object when the header names it, else the file.
    var title: String { spectrum?.observation.object ?? url.lastPathComponent }

    /// What the list says under its title: the spectrum shown and when it
    /// was observed — two epochs of one star are told apart.
    var listDetail: String {
        [choice?.name, spectrum?.observation.dateObs].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }
}
