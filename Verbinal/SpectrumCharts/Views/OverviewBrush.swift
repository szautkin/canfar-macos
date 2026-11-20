// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import Foundation

/// What a press and drag on the overview do (plan 55 tier 1.4), apart from
/// the view so it can be tested: in the window, the drag moves it; on an
/// edge, it moves that edge; elsewhere it draws a new window from where it
/// began, and a click there centres the window on it.
struct OverviewBrush {
    enum Grip: Equatable {
        /// The window, held `offset` (in data) from its low end.
        case window(offset: Double)
        case low
        case high
        /// A new window, from this value.
        case new(from: Double)
    }

    /// The whole spectrum, in the unit shown.
    let full: ClosedRange<Double>
    let width: CGFloat
    /// How near an edge a press takes it, in points.
    static let edge: CGFloat = 5
    /// A drag shorter than this draws nothing.
    static let least: CGFloat = 3

    var span: Double { full.upperBound - full.lowerBound }

    func value(_ x: CGFloat) -> Double { full.lowerBound + Double(min(max(x, 0), width) / max(width, 1)) * span }
    func px(_ value: Double) -> CGFloat { CGFloat((value - full.lowerBound) / span) * width }

    /// What a press at `x` holds, with `shown` in view (nil: all of it).
    func grip(at x: CGFloat, shown: ClosedRange<Double>?) -> Grip {
        guard let shown else { return .new(from: value(x)) }
        let a = px(shown.lowerBound), b = px(shown.upperBound)
        // A narrow window is all edges: its middle moves it.
        if b - a > 3 * Self.edge {
            if abs(x - a) <= Self.edge { return .low }
            if abs(x - b) <= Self.edge { return .high }
        }
        if x >= a - Self.edge, x <= b + Self.edge { return .window(offset: value(x) - shown.lowerBound) }
        return .new(from: value(x))
    }

    /// The range to show after `grip` is dragged to `x`; nil: leave it.
    func range(_ grip: Grip, to x: CGFloat, shown: ClosedRange<Double>?) -> ClosedRange<Double>? {
        let least = Double(Self.least / max(width, 1)) * span
        switch grip {
        case .window(let offset):
            guard let shown else { return nil }
            let length = shown.upperBound - shown.lowerBound
            let low = min(max(value(x) - offset, full.lowerBound), full.upperBound - length)
            return low...(low + length)
        case .low:
            guard let shown else { return nil }
            return min(value(x), shown.upperBound - least)...shown.upperBound
        case .high:
            guard let shown else { return nil }
            return shown.lowerBound...max(value(x), shown.lowerBound + least)
        case .new(let from):
            let to = value(x)
            guard abs(px(to) - px(from)) >= Self.least else { return nil }
            return min(from, to)...max(from, to)
        }
    }

    /// A click at `x` (no drag): the window centred there, when zoomed in.
    func click(at x: CGFloat, shown: ClosedRange<Double>?) -> ClosedRange<Double>? {
        guard let shown else { return nil }
        let length = shown.upperBound - shown.lowerBound
        let low = min(max(value(x) - length / 2, full.lowerBound), full.upperBound - length)
        return low...(low + length)
    }
}

/// Where the labels of lines and bands go over the plot (plan 55 tier 1.4):
/// in rows from the top, so none is written over another. Seen on screen
/// (2026-11-04): two lines 0.7 nm apart printed "Test # 12".
enum MarkLabelLayout {
    struct Label {
        let x: CGFloat
        let width: CGFloat
        /// Placed before the others: the mark picked out.
        var first = false
    }

    /// Each label's row, in the order given; nil where every row is taken
    /// there — its line is still drawn.
    static func rows(_ labels: [Label], rows: Int, gap: CGFloat = 6) -> [Int?] {
        var taken = Array(repeating: [ClosedRange<CGFloat>](), count: max(0, rows))
        var out = [Int?](repeating: nil, count: labels.count)
        let order = labels.indices.sorted { a, b in
            labels[a].first != labels[b].first ? labels[a].first : labels[a].x < labels[b].x
        }
        for index in order {
            let label = labels[index]
            let span = label.x...(label.x + label.width + gap)
            guard let row = taken.indices.first(where: { r in !taken[r].contains { $0.overlaps(span) } }) else { continue }
            taken[row].append(span)
            out[index] = row
        }
        return out
    }

    /// Labels written where they were put — a text or callout mark's, each
    /// beside its dot, `beside` points to the right of it — moved apart where
    /// they would be written over one another: each stepped up a row at a time
    /// (down once the top is reached) until it is clear and inside `plot`. A
    /// figure cannot be zoomed to part them: three marks 2 Å apart read
    /// "qa74qa74qa74" (handout 75, 75-FIX-12). Apart is `gap` between words on
    /// one line — two characters of a figure's 10-point face: "qa74 a" and
    /// "qa74 c" stood 6.5 points apart, one space, and read as one string — and
    /// `lead` between lines. No word is written over one of `avoiding` (the
    /// marks' dots), nor over a moved word's leader: placed from the right, as a
    /// word runs right of its dot, each leader rises clear of the words already
    /// there — placed from the left, the leaders crossed them and went unseen
    /// (the third retest). Answers each one's box, in the order given; one
    /// with no clear place is left where it was put.
    static func apart(_ boxes: [CGRect], within plot: CGRect, avoiding obstacles: [CGRect] = [],
                      beside: CGFloat = 5, gap: CGFloat = 12, lead: CGFloat = 2) -> [CGRect] {
        var placed: [CGRect] = []
        var blocked = obstacles
        var out = boxes
        for index in boxes.indices.sorted(by: { boxes[$0].minX > boxes[$1].minX }) {
            let box = boxes[index]
            let step = box.height + lead
            let tries = (0...24).map { -CGFloat($0) * step } + (1...24).map { CGFloat($0) * step }
            let clear = tries.lazy.map { box.offsetBy(dx: 0, dy: $0) }.first { candidate in
                candidate.minY >= plot.minY && candidate.maxY <= plot.maxY
                    && !placed.contains { $0.insetBy(dx: -gap, dy: -lead / 2).intersects(candidate) }
                    && !blocked.contains { $0.intersects(candidate) }
            }
            out[index] = clear ?? box
            placed.append(out[index])
            if let leader = leader(from: box, to: out[index], beside: beside) { blocked.append(leader) }
        }
        return out
    }

    /// Where a moved word's leader runs: from its dot — `beside` left of where
    /// the word was put, below it — to the word's nearer corner. Nil when it
    /// did not move.
    static func leader(from put: CGRect, to moved: CGRect, beside: CGFloat = 5) -> CGRect? {
        guard moved != put else { return nil }
        let dot = CGPoint(x: put.minX - beside, y: put.maxY + 3)
        let end = CGPoint(x: moved.minX - 1, y: moved.midY < dot.y ? moved.maxY : moved.minY)
        return CGRect(x: min(dot.x, end.x) - 1, y: min(dot.y, end.y), width: abs(end.x - dot.x) + 2, height: abs(end.y - dot.y))
    }
}
