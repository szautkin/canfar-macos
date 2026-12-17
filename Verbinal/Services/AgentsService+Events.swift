// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit

extension AgentsService {
    /// The events each connection serves (plan 96): the Mac's catalogue. iOS serves no assistant, and
    /// leaves out the Mac's agent code.
    #if os(macOS)
    static let eventCatalogue: EventCatalogue? = AppEventCatalogue.catalogue
    #else
    static let eventCatalogue: EventCatalogue? = nil
    #endif
}
