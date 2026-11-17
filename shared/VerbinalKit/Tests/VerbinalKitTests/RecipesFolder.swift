// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Where the analyses' recipes and their tests are kept in the repository:
/// said once, for the kit's tests that read them (plan 69).
enum RecipesFolder {
    /// The repository's root, from this file: Tests/VerbinalKitTests/ in shared/VerbinalKit/.
    static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    /// The folder, from the repository's root.
    static let path = "Verbinal/SpecViewer/Analyses"

    /// `relative` in it: "Resources/verbinal_analysis/recipes", "tests/fixtures/unit_texts.json".
    static func url(_ relative: String) -> URL {
        repository.appendingPathComponent("\(path)/\(relative)")
    }
}
