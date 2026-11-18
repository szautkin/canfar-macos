// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What the person says of a source that its file does not say (plan 59 M4,
/// U16): set here by the Source pane, a caution's remedy and
/// `set_spectrum_facts` alike, kept with the project, and laid over what is
/// drawn and what a run sends.
extension SpecViewerModel {
    /// The facts said of the source `id`: a spectrum's or a photometry table's.
    func facts(of id: UUID) -> SourceFacts? {
        sources.first { $0.id == id }?.facts ?? photometry.first { $0.id == id }?.facts
    }

    /// Says `said` of the source `id`, `by` the person or an assistant,
    /// keeping what was said before of the rest.
    func say(_ said: SourceFacts, of id: UUID, by: MadeBy = .person) {
        guard let facts = facts(of: id) else { return }
        setFacts(facts.merging(said), of: id, by: by)
    }

    /// The source open whose identity is `identity`, of any kind.
    func sourceID(identity: String) -> UUID? {
        sources.first { $0.identity == identity }?.id ?? photometry.first { $0.identity == identity }?.id
            ?? images.first { $0.identity == identity }?.id
    }
}
