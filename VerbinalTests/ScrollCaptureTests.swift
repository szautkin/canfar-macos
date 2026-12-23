// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import XCTest
@testable import Verbinal

/// What a scroll does over the canvas of the viewers.
@MainActor
final class ScrollCaptureTests: XCTestCase {

    func testASidewaysScrollPans() throws {
        let view = ScrollCaptureNSView()
        var pans: [CGSize] = []
        view.onPan = { pans.append(CGSize(width: $0, height: $1)) }
        let scroll = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                           wheel1: 0, wheel2: 20, wheel3: 0))
        scroll.flags = []
        view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: scroll)))
        XCTAssertEqual(pans.count, 1)
        XCTAssertNotEqual(pans.first?.width, 0)
        XCTAssertEqual(pans.first?.height, 0)
    }
}
