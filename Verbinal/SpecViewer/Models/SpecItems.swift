// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// An image open in Spec Viewer (plan 55 2.10): a source of the photometry
/// analyses, with what its header says of it. Drawn in photometry mode's
/// image pane later (5.1); until then, its facts, and FITS Viewer to look.
struct SpecImage: Identifiable, Equatable {
    let id: UUID
    let url: URL
    /// What it is known by — `vos:`, `caom:`, or its path (`FileOrigins`).
    let identity: String
    let facts: FITSImageFacts

    init(url: URL, identity: String, facts: FITSImageFacts, id: UUID = UUID()) {
        self.id = id
        self.url = url
        self.identity = identity
        self.facts = facts
    }

    /// What the person reads: the object when the header names it, else the file.
    var title: String { facts.object ?? url.lastPathComponent }

    /// What the list says under its title: through what, and when.
    var listDetail: String { [facts.filter, facts.observed].compactMap { $0 }.joined(separator: " · ") }
}

/// A table of photometry open in Spec Viewer (plan 55 2.10): an SED's flux
/// points, drawn on log axes.
struct SpecPhotometry: Identifiable, Equatable {
    let id: UUID
    let url: URL
    let identity: String
    let table: PhotometryTable
    /// What the person said of it (plan 59 M4): its magnitudes' system.
    var facts: SourceFacts
    /// Who said it: the person, or an assistant, its author (2026-11-12).
    var factsBy: [SourceFacts.Name: MadeBy] = [:]

    init(url: URL, identity: String, table: PhotometryTable, facts: SourceFacts = SourceFacts(), id: UUID = UUID()) {
        self.id = id
        self.url = url
        self.identity = identity
        self.table = table
        self.facts = facts
    }

    var title: String { url.deletingPathExtension().lastPathComponent }

    var listDetail: String { String(localized: "\(table.points.count) bands") }
}

/// What a file opened in Spec Viewer turned out to hold.
enum SpecItem: Equatable {
    case spectrum(SpecSource)
    case image(SpecImage)
    case photometry(SpecPhotometry)

    var id: UUID {
        switch self {
        case .spectrum(let source): source.id
        case .image(let image): image.id
        case .photometry(let table): table.id
        }
    }

    var kind: AnalysisDescriptor.DataKind {
        switch self {
        case .spectrum: .spectrum
        case .image: .image
        case .photometry: .photometry
        }
    }
}
