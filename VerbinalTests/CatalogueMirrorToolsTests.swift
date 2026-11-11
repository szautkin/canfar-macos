// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// An assistant's change to the catalogue mirrors (plan 58 D3): proposed, of
/// the kind "Verbinal's settings", applied to the list as it is then.
@MainActor
final class CatalogueMirrorToolsTests: XCTestCase {
    private func context() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8))
    }

    func testItIsTheSettingsKindAndAsksByDefault() {
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "set_catalogue_mirrors"), .settings)
        XCTAssertFalse(ChangePermissions.defaults.allows(.settings))
    }

    func testAnUnknownMirrorIsRefused() async {
        let tool = SetCatalogueMirrorsTool(current: { CatalogueMirror.defaults })
        do {
            _ = try await tool.plan(.init(order: ["nowhere"], enable: nil, disable: nil, add: nil), context: context())
            XCTFail("no such mirror")
        } catch {
            XCTAssertTrue("\(error)".contains("nowhere"), "\(error)")
        }
        do {
            _ = try await tool.plan(.init(order: nil, enable: nil, disable: nil, add: nil), context: context())
            XCTFail("nothing to change")
        } catch {}
        do {
            _ = try await tool.plan(.init(order: nil, enable: nil, disable: nil,
                                          add: [.init(name: "Plain", vizier: "http://vizier.example.org/viz-bin", sesame: nil)]),
                                    context: context())
            XCTFail("plain HTTP")
        } catch {}
    }

    func testTheChangeIsMadeToTheListAsItIsThen() {
        var now = CatalogueMirror.defaults
        now[3].enabled = false   // the person switched IDIA off after the proposal was made
        let payload = SetCatalogueMirrorsTool.Payload(order: ["cfa"], enable: ["naoj"], disable: ["cds-u-strasbg"],
                                                      add: [.init(name: "Mine", vizier: "https://vizier.example.org/viz-bin", sesame: nil)])
        let after = SetCatalogueMirrorsTool.applied(payload, to: now)
        XCTAssertEqual(after.first?.id, "cfa", "asked first")
        XCTAssertEqual(after.first { $0.id == "naoj" }?.enabled, true)
        XCTAssertEqual(after.first { $0.id == "cds-u-strasbg" }?.enabled, false)
        XCTAssertEqual(after.first { $0.id == "idia" }?.enabled, false, "what the person did meanwhile stays")
        XCTAssertEqual(after.last?.id, "mine-mine", "added at the end")
        XCTAssertEqual(SetCatalogueMirrorsTool.summary(payload),
                       "Catalogue mirrors: ask cfa first; switch on naoj; switch off cds-u-strasbg; add Mine")
    }

    func testTheApplierChangesTheStore() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "mirror-tools-\(UUID())"))
        let store = CatalogueMirrorStore(userDefaults: defaults, live: LiveMirrors())
        let payload = SetCatalogueMirrorsTool.Payload(order: ["idia"], enable: [], disable: [], add: [])
        let proposal = PendingProposal(toolName: "set_catalogue_mirrors", kind: "set_catalogue_mirrors", summary: "s",
                                       payload: try JSONEncoder().encode(payload), origin: .external(clientID: "t"))
        try await SetCatalogueMirrorsApplier(store: store, activity: AgentActivityStore()).apply(proposal)
        XCTAssertEqual(store.mirrors.first?.id, "idia")
        XCTAssertEqual(store.live.current.first?.id, "idia", "the next search follows")
        XCTAssertEqual(CatalogueMirrorStore(userDefaults: defaults, live: LiveMirrors()).mirrors.first?.id, "idia", "kept")
    }
}
