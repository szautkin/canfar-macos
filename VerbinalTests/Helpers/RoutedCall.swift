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
    /// `call`, with what it answered as the JSON object it is; empty when it is not one.
    static func object(_ state: AppState, _ name: String, _ json: String) async -> (ok: Bool, body: [String: Any], text: String) {
        let answer = await call(state, name, json)
        let body = answer.ok ? (try? JSONSerialization.jsonObject(with: Data(answer.text.utf8))) as? [String: Any] : nil
        return (answer.ok, body ?? [:], answer.text)
    }

    static func call(_ state: AppState, _ name: String, _ json: String) async -> (ok: Bool, text: String) {
        let router = AIToolRouter(tools: state.makeAgentTools(), auditSink: CapturingAuditSink())
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                    budget: ProposalBudget(limit: 9))
        let result = await router.dispatch(name: name, rawArguments: Data(json.utf8), context: context)
        // A picture succeeds too, its words in the caption; a change that waits
        // to be approved reads as not done.
        switch result {
        case .data(let data): return (true, String(decoding: data, as: UTF8.self))
        case .image(_, _, let caption): return (true, caption ?? "")
        default: return (false, "\(result)")
        }
    }
}
