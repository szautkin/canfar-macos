// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A source as another workspace takes it (plan 69): its file, what was said
/// of it, and the spectrum chosen of the ones it offers — what a project
/// keeps of a member.
struct SpecSourceFile: Equatable, Sendable {
    let url: URL
    var said = SourceFacts()
    /// The spectrum chosen (`hdu1`, an ESPaDOnS product's "Normalized"); nil: the first.
    var choice: String?
}

extension SpecViewerModel {
    /// The source `id` as another workspace takes it; nil when none is open by that id.
    func sourceFile(_ id: UUID) -> SpecSourceFile? {
        if let source = sources.first(where: { $0.id == id }) {
            return SpecSourceFile(url: source.url, said: source.facts, choice: source.chosen)
        }
        if let table = photometry.first(where: { $0.id == id }) { return SpecSourceFile(url: table.url, said: table.facts) }
        if let image = images.first(where: { $0.id == id }) { return SpecSourceFile(url: image.url) }
        return nil
    }
}
