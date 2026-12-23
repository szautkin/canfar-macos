// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// export_cube_figure's plan.
final class ExportCubeFigureToolTests: XCTestCase {

    func testExportCubeFigurePlanValidatesScale() async throws {
        let context = AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(),
                                    budget: ProposalBudget(limit: 9))
        await assertInvalidArgument("scale 9") {
            _ = try await ExportCubeFigureTool().plan(.init(scale: 9), context: context)
        }

        let plan = try await ExportCubeFigureTool().plan(.init(scale: nil), context: context)
        let payload = try JSONDecoder().decode(ExportCubeFigureTool.Payload.self, from: plan.payload)
        XCTAssertEqual(payload.scale, 2)
    }
}
