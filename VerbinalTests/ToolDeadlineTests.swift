// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit
@testable import Verbinal

/// Plan 23 L7: a read tool never gives up on CADC before the request
/// would — its deadline follows the request timeouts — unless it has a
/// reason of its own, named here.
final class ToolDeadlineTests: XCTestCase {

    /// Stop early on purpose: get_data_links falls back to the CAOM-2
    /// inventory in time; a preview image is not worth a two-minute wait;
    /// the health probes take 15 s each, all at once.
    private static let reasoned: Set<String> = ["get_data_links", "get_preview_image", "get_service_health"]

    @MainActor
    func testEveryReadToolWaitsAtLeastAsLongAsItsRequests() {
        var checked = 0
        var seenReasoned: Set<String> = []
        for tool in AppState().makeAgentTools() {
            let read: TimeInterval? = (tool as? any JSONReadTool)?.toolTimeoutSeconds
                ?? (tool as? any OwnDeadline)?.toolTimeoutSeconds
            guard let deadline = read else { continue }
            checked += 1
            XCTAssertLessThan(deadline, AIToolRouter.dispatchCeiling(for: type(of: tool).verbClass),
                              "\(tool.name): the router would give up first")
            if Self.reasoned.contains(tool.name) {
                seenReasoned.insert(tool.name)
                XCTAssertLessThan(deadline, RequestTimeout.standard, "\(tool.name) keeps its reason")
            } else {
                XCTAssertGreaterThan(deadline, RequestTimeout.standard,
                                     "\(tool.name) would stop before its request's own timeout")
            }
        }
        XCTAssertEqual(seenReasoned, Self.reasoned, "a name here is of no read tool")
        XCTAssertGreaterThan(checked, 60, "the read tools were not found")
    }

    func testTheDeadlineIsInsideTheRoutersCeiling() {
        XCTAssertEqual(RequestTimeout.toolDeadline, RequestTimeout.standard + 10)
        XCTAssertLessThan(RequestTimeout.toolDeadline, AIToolRouter.dispatchCeiling(for: .read), "the router's read ceiling")
    }
}

/// The read tools that keep a deadline of their own, being no `JSONReadTool`.
private protocol OwnDeadline { var toolTimeoutSeconds: TimeInterval { get } }
extension GetPreviewImageTool: OwnDeadline {}
extension RunCodeOutputTool: OwnDeadline {}
