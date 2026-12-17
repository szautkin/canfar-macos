// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

extension AgentsService {
    /// The events each connection serves (plan 96): the Mac's catalogue. iOS serves no assistant, and
    /// leaves out the Mac's agent code.
    #if os(macOS)
    static let eventCatalogue: EventCatalogue? = AppEventCatalogue.catalogue
    #else
    static let eventCatalogue: EventCatalogue? = nil
    #endif

    /// `session` ended: its streams of events end, saying why (plan 96 E6).
    func sessionEnded(_ session: UUID) async { await connections.sessionEnded(session) }

    /// The person stops one of `session`'s streams of events (plan 96 D4): it ends, saying why.
    func endStream(_ stream: JSONRPCID, of session: UUID, telling reason: String) async {
        await connections.endStream(stream, serving: session, telling: reason)
    }
}
