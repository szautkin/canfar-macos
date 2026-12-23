// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The plans of the AI Guide's tools.
final class GuideToolPlanTests: XCTestCase {

    func testGuideToolPlansValidate() async throws {
        let context = AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(),
                                    budget: ProposalBudget(limit: 9))
        await assertInvalidArgument("blank toolName") {
            _ = try await SetToolDescriptionTool().plan(.init(toolName: " ", description: "x"), context: context)
        }

        let add = try await AddGuideToolTool().plan(
            .init(name: "team_conventions", description: "House rules", body: "Always…"), context: context)
        XCTAssertEqual(add.kind, "add_guide_tool")

        await assertInvalidArgument("bad UUID") {
            _ = try await DeleteGuideToolTool().plan(.init(id: "not-a-uuid"), context: context)
        }
    }
}
