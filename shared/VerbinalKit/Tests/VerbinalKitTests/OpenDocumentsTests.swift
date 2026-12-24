// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Plan 99, T1 and T2: closing one that is not in front changes nothing
/// else; closing the one in front shows the one used last before it.
final class OpenDocumentsTests: XCTestCase {
    private struct Page: Identifiable { let id: String }

    private func row(_ names: String...) -> OpenDocuments<Page> {
        var open = OpenDocuments<Page>()
        for name in names { open.add(Page(id: name)) }
        return open
    }

    private func names(_ open: OpenDocuments<Page>) -> [String] { open.all.map(\.id) }

    func testWithNoneOpenThereIsNoFront() {
        let open = OpenDocuments<Page>()
        XCTAssertNil(open.front)
        XCTAssertNil(open.frontIndex)
        XCTAssertNil(open.neighbour(1))
    }

    func testOneOpenedGoesToTheEndAndInFront() {
        let open = row("a", "b", "c")
        XCTAssertEqual(names(open), ["a", "b", "c"])
        XCTAssertEqual(open.front?.id, "c")
        XCTAssertEqual(open.frontIndex, 2)
    }

    func testClosingAnotherLeavesTheFront() {
        for closed in ["a", "c"] {
            var open = row("a", "b", "c")
            open.show("b")
            open.close(closed)
            XCTAssertEqual(open.front?.id, "b", "closed \(closed)")
        }
    }

    func testClosingTheFrontShowsTheOneUsedLast() {
        var open = row("a", "b", "c", "d")
        open.show("a")
        open.show("c")
        open.close("c")
        XCTAssertEqual(open.front?.id, "a", "not its neighbour")
        open.close("a")
        XCTAssertEqual(open.front?.id, "d")
        open.close("d")
        XCTAssertEqual(open.front?.id, "b")
        open.close("b")
        XCTAssertNil(open.front)
    }

    func testOneThatIsNotOpenChangesNothing() {
        var open = row("a", "b")
        open.show("x")
        open.close("x")
        open.closeOthers(than: "x")
        XCTAssertEqual(names(open), ["a", "b"])
        XCTAssertEqual(open.front?.id, "b")
    }

    func testOpenedAgainItComesToTheFrontInItsPlace() {
        var open = row("a", "b")
        open.add(Page(id: "a"))
        XCTAssertEqual(names(open), ["a", "b"])
        XCTAssertEqual(open.front?.id, "a")
    }

    func testCloseOthersLeavesTheOneAskedForInFront() {
        var open = row("a", "b", "c")
        open.closeOthers(than: "b")
        XCTAssertEqual(names(open), ["b"])
        XCTAssertEqual(open.front?.id, "b")
    }

    func testTheNeighboursGoRound() {
        var open = row("a", "b", "c")
        XCTAssertEqual(open.neighbour(1)?.id, "a")
        XCTAssertEqual(open.neighbour(-1)?.id, "b")
        open.show("a")
        XCTAssertEqual(open.neighbour(-1)?.id, "c")
        XCTAssertNil(row("a").neighbour(1), "none to go to")
    }

    func testReplacingKeepsTheFrontWhileItIsThere() {
        var open = row("a", "b", "c")
        open.show("b")
        open.replace(with: [Page(id: "d"), Page(id: "b"), Page(id: "a")])
        XCTAssertEqual(names(open), ["d", "b", "a"])
        XCTAssertEqual(open.front?.id, "b")
        open.close("b")
        XCTAssertEqual(open.front?.id, "a", "used, where d never was")
        XCTAssertEqual(OpenDocuments([Page(id: "x"), Page(id: "y")]).front?.id, "x")
    }

    /// Any run of opening, showing and closing: the front is one of the row,
    /// each document is there once, and the row keeps the order of opening.
    func testAnyRunOfChangesKeepsTheRowSound() {
        var draw = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            var open = OpenDocuments<Page>()
            var shown: [String] = [], steps: [String] = []
            for step in 0..<30 {
                let known = open.all.map(\.id) + ["none"]
                let id = known.randomElement(using: &draw)!
                switch Int.random(in: 0..<3, using: &draw) {
                case 0:
                    open.add(Page(id: "\(step)")); shown.append("\(step)"); steps.append("add \(step)")
                case 1:
                    open.show(id); steps.append("show \(id)")
                    if id != "none" { shown.append(id) }
                default:
                    open.close(id); shown.removeAll { $0 == id }; steps.append("close \(id)")
                }
                XCTAssertEqual(open.front?.id, shown.last, "\(steps)")
                XCTAssertEqual(open.all.compactMap { Int($0.id) }, open.all.compactMap { Int($0.id) }.sorted(), "\(steps)")
                XCTAssertEqual(Set(names(open)), Set(shown), "\(steps)")
            }
        }
    }
}
