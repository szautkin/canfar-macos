// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest

extension CatalogueMirror {
    /// One of the built-in mirrors by its id: its place in the list is the person's order, not a name.
    static func builtIn(_ id: String) throws -> CatalogueMirror {
        try XCTUnwrap(defaults.first { $0.id == id }, "no built-in mirror \(id)")
    }
}
