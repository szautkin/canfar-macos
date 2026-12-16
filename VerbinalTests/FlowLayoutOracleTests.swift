// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import OracleKit
@testable import Verbinal

/// Plan 95 O4: FlowLayout's law, on its own arithmetic — no window.
final class FlowLayoutOracleTests: XCTestCase {

    static let law = OracleLaw(
        "O4 FlowLayout",
        "For every list of sizes and every width: every item is at its full size — its ideal, or the size it gives "
            + "itself in the width when its ideal is wider; no item crosses the right edge, unless it alone is wider than "
            + "the width; no two items overlap; the reading order is kept; an item starts a new line only when it does "
            + "not fit on the current one; and the size reported is all the width offered, or the widest line's when "
            + "that is wider, by the height down to the bottom of the last line.",
        authority: "FlowLayout: \"Views in rows that wrap when the width runs out\"; the person's rule: flow full-size "
            + "items, never squeeze; plan 95 O4")

    /// A view: its ideal size, and the narrowest it can say itself in when
    /// offered less (a `ViewThatFits`).
    struct Item: CustomStringConvertible {
        let width: CGFloat
        let height: CGFloat
        let narrowest: CGFloat
        var sizer: FlowLayout.Sizer {
            let (width, height, narrowest) = (width, height, narrowest)
            return FlowLayout.Sizer(ideal: CGSize(width: width, height: height),
                                    offered: { CGSize(width: $0 >= width ? width : max(narrowest, $0), height: height) })
        }
        var description: String { "\(Int(width))×\(Int(height))\(narrowest < width ? " (≥\(Int(narrowest)))" : "")" }
    }

    struct Flow: CustomStringConvertible {
        let items: [Item]
        let width: CGFloat
        let spacing: CGFloat
        var description: String { "\(items) in \(width), spacing \(spacing)" }
    }

    static let items: Gen<Item> = Gen<Double>.double(0...400, specials: [94, 100]).flatMap { width in
        Gen<Double>.double(0...60).flatMap { height in
            Gen<Double>.double(0...width).map { Item(width: CGFloat(width), height: CGFloat(height), narrowest: CGFloat($0)) }
        }
    }

    static let flows: Gen<Flow> = items.array(0...12).flatMap { items in
        Gen<Double>.double(0...900, specials: [100, 300]).flatMap { width in
            Gen<Bool>.bool.flatMap { unbounded in
                Gen<Double>.element(of: [0, 6, 8]).map {
                    Flow(items: items, width: unbounded ? .infinity : CGFloat(width), spacing: CGFloat($0))
                }
            }
        }
    }

    func testFlowLayoutKeepsItsLaw() async {
        let cases = [
            OracleCase<Flow>("three that fill the width exactly", Flow(items: Array(repeating: Item(width: 96, height: 20, narrowest: 96), count: 3),
                                                                       width: 300, spacing: 6)),
            OracleCase("one wider than the width among others", Flow(items: [Item(width: 50, height: 10, narrowest: 50),
                                                                             Item(width: 400, height: 30, narrowest: 350),
                                                                             Item(width: 50, height: 10, narrowest: 50)],
                                                                     width: 300, spacing: 6)),
        ]
        await Oracle.run(Self.law, in: self, histories: Self.flows, cases: cases, runs: 3000, describe: \.description) { flow, _ in
            let rows = FlowLayout.rows(flow.items.map(\.sizer), in: flow.width, spacing: flow.spacing)
            try Self.check(flow, rows: rows, frames: FlowLayout.frames(of: rows, spacing: flow.spacing),
                           size: FlowLayout.size(of: rows, width: flow.width, spacing: flow.spacing))
        }
    }

    static func check(_ flow: Flow, rows: [FlowLayout.Row], frames: [(Int, CGRect)], size: CGSize) throws {
        let e: CGFloat = 1e-9
        try Oracle.check(frames.map(\.0), Array(flow.items.indices), "Every item, in reading order")
        let rowOf = Dictionary(uniqueKeysWithValues: rows.enumerated().flatMap { k, row in row.items.map { ($0.0, k) } })
        for (index, frame) in frames where frame.maxX > flow.width + e {
            let alone = rows[rowOf[index] ?? 0].items.count == 1
            try Oracle.require(alone && frame.width > flow.width, "Nothing past the right edge but one wider than the width, alone",
                               observed: "item \(index) at \(frame) in \(flow.width)")
        }
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] {
                let both = a.1.intersection(b.1)
                try Oracle.require(both.isNull || both.width <= e || both.height <= e, "No two items overlap",
                                   observed: "items \(a.0) at \(a.1) and \(b.0) at \(b.1)")
            }
            if i + 1 < frames.count {
                let next = frames[i + 1]
                let sameRow = rowOf[a.0] == rowOf[next.0]
                try Oracle.require(sameRow ? next.1.minX >= a.1.maxX - e : next.1.minY >= a.1.minY + (rows[rowOf[a.0] ?? 0].height) - e,
                                   "The reading order kept on screen", observed: "item \(next.0) at \(next.1) after \(a.1)")
            }
        }
        for k in rows.indices.dropFirst() {
            let first = rows[k].items[0].1
            try Oracle.require(rows[k - 1].width + flow.spacing + first.width > flow.width + e,
                               "A new line only for an item that does not fit on the one before",
                               observed: "line \(k) starts with \(first.width) wide; the one before is \(rows[k - 1].width) of \(flow.width)")
        }
        for (index, frame) in frames {
            let item = flow.items[index]
            let full = item.width > flow.width ? item.sizer.offered(flow.width) : CGSize(width: item.width, height: item.height)
            try Oracle.require(abs(frame.width - full.width) <= e && abs(frame.height - full.height) <= e,
                               "Every item at full size: its ideal, or the size it gives itself in the width when that is wider",
                               observed: "item \(index) at \(frame.size); its ideal \(item.width)×\(item.height) in \(flow.width)")
        }
        let right = frames.map(\.1.maxX).max() ?? 0
        let width = flow.width.isFinite ? max(flow.width, right) : right
        try Oracle.require(abs(size.width - width) <= e, "The width reported is all that was offered, or the widest line's when wider",
                           observed: "\(size.width) for lines reaching \(right) in \(flow.width)")
        let bottom = frames.map(\.1.maxY).max() ?? 0
        try Oracle.require(abs(size.height - bottom) <= e, "The height reported reaches the bottom of the last line",
                           observed: "\(size.height) for a bottom at \(bottom)")
    }

    func testFlowLayoutChecksRejectWrongAnswers() {
        let three = Flow(items: Array(repeating: Item(width: 100, height: 20, narrowest: 100), count: 3), width: 250, spacing: 6)
        func row(_ items: [(Int, CGSize)]) -> FlowLayout.Row {
            FlowLayout.Row(items: items, width: items.map(\.1.width).reduce(0, +) + 6 * CGFloat(items.count - 1),
                           height: items.map(\.1.height).max() ?? 0)
        }
        let s = CGSize(width: 100, height: 20)
        let right = [row([(0, s), (1, s)]), row([(2, s)])]
        XCTAssertNil(Oracle.rejection {
            try Self.check(three, rows: right, frames: FlowLayout.frames(of: right, spacing: 6), size: CGSize(width: 250, height: 46))
        })
        Oracle.calibrate("FlowLayout: past the edge, not alone") {
            let wrong = [row([(0, s), (1, s), (2, s)])]
            try Self.check(three, rows: wrong, frames: FlowLayout.frames(of: wrong, spacing: 6), size: CGSize(width: 250, height: 20))
        }
        Oracle.calibrate("FlowLayout: two in one place") {
            try Self.check(three, rows: right, frames: [(0, CGRect(x: 0, y: 0, width: 100, height: 20)),
                                                        (1, CGRect(x: 50, y: 0, width: 100, height: 20)),
                                                        (2, CGRect(x: 0, y: 26, width: 100, height: 20))], size: CGSize(width: 250, height: 46))
        }
        Oracle.calibrate("FlowLayout: out of order") {
            try Self.check(three, rows: right, frames: Array(FlowLayout.frames(of: right, spacing: 6).reversed()),
                           size: CGSize(width: 250, height: 46))
        }
        Oracle.calibrate("FlowLayout: a line broken early") {
            let early = [row([(0, s)]), row([(1, s), (2, s)])]
            try Self.check(three, rows: early, frames: FlowLayout.frames(of: early, spacing: 6), size: CGSize(width: 250, height: 46))
        }
        Oracle.calibrate("FlowLayout: an item squeezed below its full size") {
            try Self.check(three, rows: right, frames: [(0, CGRect(x: 0, y: 0, width: 80, height: 20)),
                                                        (1, CGRect(x: 86, y: 0, width: 100, height: 20)),
                                                        (2, CGRect(x: 0, y: 26, width: 100, height: 20))], size: CGSize(width: 250, height: 46))
        }
        Oracle.calibrate("FlowLayout: a width reported short of what was offered") {
            try Self.check(three, rows: right, frames: FlowLayout.frames(of: right, spacing: 6), size: CGSize(width: 206, height: 46))
        }
        Oracle.calibrate("FlowLayout: a height short of the last line") {
            try Self.check(three, rows: right, frames: FlowLayout.frames(of: right, spacing: 6), size: CGSize(width: 250, height: 20))
        }
    }
}
