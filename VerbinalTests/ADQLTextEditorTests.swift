// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import XCTest
@testable import Verbinal

@MainActor
final class ADQLTextEditorTests: XCTestCase {

    /// A shorter query from outside keeps the selection within it.
    func testReplacingTheTextKeepsTheSelectionInside() {
        let view = NSTextView()
        view.string = "SELECT * FROM caom2.Plane"
        view.setSelectedRange(NSRange(location: 20, length: 5))
        ADQLTextEditor.replace(with: "SELECT 1", in: view)
        XCTAssertEqual(view.string, "SELECT 1")
        XCTAssertEqual(view.selectedRange(), NSRange(location: 8, length: 0))
    }

    func testARangeBeforeTheStartIsNoRange() {
        XCTAssertNil(ADQLTextEditor.nsRange(-1..<2, in: "SELECT"))
    }
}
