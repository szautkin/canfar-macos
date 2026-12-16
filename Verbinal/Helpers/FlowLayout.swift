// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O4 (FlowLayoutOracleTests): read docs/oracles.md before changing it.

import SwiftUI

/// Views in rows that wrap when the width runs out — Image Discovery's
/// filter chips, Spec Viewer's toolbar on a narrow pane (plan 55 tier 1.4).
/// The `Layout` protocol, not a dependency, for a 30-line calculation.
///
/// A view wider than the row is offered the row's width, so one that can
/// say less does (a `ViewThatFits`: "Line" for "Mark Line"); and the width
/// the widest needs is reported, so what stands beside the rows keeps clear
/// of them. Told the room it has and kept to its own ideal, the drag picker
/// ran 18 points under the plot's Export… at 720 (QA 84, 84-H-4).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        Self.size(of: Self.rows(Self.sizers(subviews), in: proposal.width ?? .infinity, spacing: spacing),
                  width: proposal.width ?? .infinity, spacing: spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = Self.rows(Self.sizers(subviews), in: bounds.width, spacing: spacing)
        for (index, frame) in Self.frames(of: rows, spacing: spacing) {
            subviews[index].place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                                  proposal: ProposedViewSize(frame.size))
        }
    }

    /// A view as the rows see it: its ideal size, and its size when offered a width.
    struct Sizer {
        let ideal: CGSize
        let offered: (CGFloat) -> CGSize
    }

    struct Row {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private static func sizers(_ subviews: Subviews) -> [Sizer] {
        subviews.map { sub in
            Sizer(ideal: sub.sizeThatFits(.unspecified), offered: { sub.sizeThatFits(ProposedViewSize(width: $0, height: nil)) })
        }
    }

    /// The views a row at a time, each at its ideal, or at the row's width
    /// when its ideal is wider.
    static func rows(_ sizers: [Sizer], in maxWidth: CGFloat, spacing: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, sizer) in sizers.enumerated() {
            var size = sizer.ideal
            if size.width > maxWidth, maxWidth.isFinite {
                size = sizer.offered(maxWidth)
            }
            let x = row.items.isEmpty ? 0 : row.width + spacing
            if x + size.width > maxWidth, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = (row.items.isEmpty ? 0 : row.width + spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }

    /// Where each view goes, by its index, from the top leading corner.
    static func frames(of rows: [Row], spacing: CGFloat) -> [(Int, CGRect)] {
        var frames: [(Int, CGRect)] = []
        var y: CGFloat = 0
        for row in rows {
            var x: CGFloat = 0
            for (index, size) in row.items {
                frames.append((index, CGRect(origin: CGPoint(x: x, y: y), size: size)))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
        return frames
    }

    /// The size the rows take, offered `width`: all of it, or the widest
    /// row's when that is wider.
    static func size(of rows: [Row], width maxWidth: CGFloat, spacing: CGFloat) -> CGSize {
        let widest = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: maxWidth.isFinite ? max(maxWidth, widest) : widest, height: height)
    }
}
