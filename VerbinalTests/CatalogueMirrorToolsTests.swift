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
        } catch {
            XCTAssertTrue("\(error)".contains("nothing to change"), "\(error)")
        }
        do {
            _ = try await tool.plan(.init(order: nil, enable: nil, disable: nil,
                                          add: [.init(name: "Plain", vizier: "http://vizier.example.org/viz-bin", sesame: nil)]),
                                    context: context())
            XCTFail("plain HTTP")
        } catch {
            XCTAssertTrue("\(error)".contains("start with https://"), "\(error)")
        }
        do {
            _ = try await tool.plan(.init(order: nil, enable: nil, disable: nil,
                                          add: [.init(name: "Nowhere", vizier: "https://", sesame: nil)]),
                                    context: context())
            XCTFail("no host")
        } catch {
            XCTAssertTrue("\(error)".contains("start with https://"), "\(error)")
        }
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
        let defaults = try temporaryDefaults("mirror-tools")
        let store = CatalogueMirrorStore(userDefaults: defaults, live: LiveMirrors())
        let payload = SetCatalogueMirrorsTool.Payload(order: ["idia"], enable: [], disable: [], add: [])
        let proposal = PendingProposal(toolName: "set_catalogue_mirrors", kind: "set_catalogue_mirrors", summary: "s",
                                       payload: try JSONEncoder().encode(payload), origin: .external(clientID: "t"))
        try await SetCatalogueMirrorsApplier(store: store, activity: AgentActivityStore(fileName: temporaryStoreName("mirror-activity"))).apply(proposal)
        XCTAssertEqual(store.mirrors.first?.id, "idia")
        XCTAssertEqual(store.live.current.first?.id, "idia", "the next search follows")
        XCTAssertEqual(CatalogueMirrorStore(userDefaults: defaults, live: LiveMirrors()).mirrors.first?.id, "idia", "kept")
    }

    // MARK: - Every control of the Catalogues view has its tool (plan 58 review)

    func testRemoveIsForThePersonsOwnAndRestoreGivesTheAppsList() async throws {
        var mine = CatalogueMirror(id: "mine-x", name: "X", place: "", asu: "https://vizier.example.org/viz-bin")
        mine.enabled = true
        let now = CatalogueMirror.defaults + [mine]
        let tool = SetCatalogueMirrorsTool(current: { now })
        do {
            _ = try await tool.plan(.init(order: nil, enable: nil, disable: nil, add: nil, remove: ["cfa"], restoreDefaults: nil),
                                    context: context())
            XCTFail("the app's own is switched off, not removed")
        } catch {
            XCTAssertTrue("\(error)".contains("disable"), "\(error)")
        }
        let removed = SetCatalogueMirrorsTool.applied(.init(order: [], enable: [], disable: [], add: [], remove: ["mine-x"]), to: now)
        XCTAssertFalse(removed.contains { $0.id == "mine-x" })
        var changed = CatalogueMirror.defaults
        changed[2].enabled = false
        let restored = SetCatalogueMirrorsTool.applied(.init(order: [], enable: [], disable: [], add: [], restoreDefaults: true),
                                                       to: changed + [mine])
        XCTAssertEqual(restored, CatalogueMirror.defaults)
        XCTAssertEqual(SetCatalogueMirrorsTool.summary(.init(order: [], enable: [], disable: [], add: [], remove: ["mine-x"],
                                                             restoreDefaults: true)),
                       "Catalogue mirrors: restore the app's own list; remove mine-x")
    }

    func testCheckNowHasItsTool() async throws {
        var list = CatalogueMirror.defaults
        list[0].enabled = false
        let mirrors = list
        // Which of them are asked is the check's to say: the tool hands it the whole list.
        let tool = CheckCatalogueMirrorsTool(
            mirrors: { mirrors },
            check: { handed in
                handed.map {
                    VizierClient.Check(id: $0.id, name: $0.name, answered: $0.id == "cfa", seconds: $0.id == "cfa" ? 0.4567 : nil,
                                       problem: $0.id == "cfa" ? nil : "The request timed out.")
                }
            })
        let out = try await tool.handle(EmptyArgs(), context: context())
        XCTAssertEqual(out.mirrors.map(\.id), mirrors.map(\.id), "as the check answered, in order")
        XCTAssertEqual(out.mirrors.first { $0.id == "cfa" }?.seconds, 0.5)
        XCTAssertEqual(out.mirrors.first?.problem, "The request timed out.")
        XCTAssertEqual(out.mirrors.first?.answered, false)
        XCTAssertEqual(out.mirrors.first { $0.id == "cfa" }?.answered, true)
    }

    func testTheCheckAsksOnlyTheMirrorsSwitchedOn() async throws {
        var list = CatalogueMirror.defaults
        for index in list.indices { list[index].enabled = list[index].id == "cfa" }
        MockURLProtocol.requestHandler = { _ in throw URLError(.timedOut) }
        defer { MockURLProtocol.requestHandler = nil }
        let checks = await VizierClient.check(list, tap: TAPClient(session: MockURLProtocol.mockSession()),
                                              session: MockURLProtocol.mockSession())
        XCTAssertEqual(checks.map(\.id), ["cfa"])
        XCTAssertEqual(checks.first?.answered, false)
    }
}
