// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit
@testable import Verbinal

/// A call as an assistant's goes: through the router, which holds the
/// arguments to the tool's schema before the tool runs (plan 30 S), refusing
/// one it does not take. A tool invoked directly never sees that refusal
/// (QA, 2026-11-18).
@MainActor
enum RoutedCall {
    static func call(_ state: AppState, _ name: String, _ json: String) async -> (ok: Bool, text: String) {
        let router = AIToolRouter(tools: state.makeAgentTools(), auditSink: CapturingAuditSink())
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                    budget: ProposalBudget(limit: 9))
        let result = await router.dispatch(name: name, rawArguments: Data(json.utf8), context: context)
        if case .data(let data) = result { return (true, String(decoding: data, as: UTF8.self)) }
        return (false, "\(result)")
    }
}
