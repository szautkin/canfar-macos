// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

extension AIToolContext {
    /// An assistant's call, as a tool's test makes it: proposals in memory.
    static func test(proposals: any ProposalStore = InMemoryProposalStore(),
                     budget: ProposalBudget = ProposalBudget(limit: 9)) -> AIToolContext {
        AIToolContext(origin: .external(clientID: "test"), proposals: proposals, budget: budget)
    }
}

/// A tool call's JSON arguments.
func jsonArguments(_ fields: [String: Any], file: StaticString = #filePath, line: UInt = #line) -> Data {
    do { return try JSONSerialization.data(withJSONObject: fields) } catch {
        XCTFail("no JSON: \(error)", file: file, line: line)
        return Data()
    }
}
