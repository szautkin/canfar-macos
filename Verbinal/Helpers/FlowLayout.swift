// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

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
        let maxWidth = proposal.width ?? .infinity
        let rows = Self.rows(subviews, in: maxWidth, spacing: spacing)
        let widest = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: maxWidth.isFinite ? max(maxWidth, widest) : widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in Self.rows(subviews, in: bounds.width, spacing: spacing) {
            var x = bounds.minX
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    /// The views a row at a time, each at its ideal, or at the row's width
    /// when its ideal is wider.
    private static func rows(_ subviews: Subviews, in maxWidth: CGFloat, spacing: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, sub) in subviews.enumerated() {
            var size = sub.sizeThatFits(.unspecified)
            if size.width > maxWidth, maxWidth.isFinite {
                size = sub.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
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
}
