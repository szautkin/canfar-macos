// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit

/// A tool that changes what is on screen and nothing stored: it decodes,
/// answers and refuses as a read does, and is classed `.viewState`.
protocol JSONViewStateTool: JSONReadTool {}

extension JSONViewStateTool {
    static var verbClass: VerbClass { .viewState }
}
