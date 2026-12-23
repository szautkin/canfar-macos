// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The Portal's cards.
enum PortalCard: CaseIterable, Hashable, Sendable {
    case platformLoad, storage, batchJobs, sessions, images, recentLaunches
}

/// Where a card sits on the Portal's grid.
struct PortalCell: Equatable, Hashable, Sendable {
    let row: Int
    let column: Int
    let span: Int
}

/// Where the Portal's cards go — Verbinal for Linux's arrangement, as
/// Windows has it: platform load, storage and batch jobs across the top,
/// active sessions the full width, then CANFAR images beside recent
/// launches; one column below `breakpoint`. The launch form is not a card:
/// Launch Session on Active Sessions opens it in a sheet.
enum PortalLayout {
    static let columns = 3
    /// Narrower than this, the cards stack.
    static let breakpoint: CGFloat = 1000
    /// Between columns and between rows.
    static let spacing: CGFloat = 16

    /// A card's width when it spans `span` of the columns across `width`:
    /// the columns share the width equally, spacing between them. Given,
    /// not left to the grid to work out from the cards' contents — which let
    /// one column take the whole window and push the others off the edge.
    static func width(ofSpan span: Int, in width: CGFloat) -> CGFloat {
        let column = max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let spanned = min(max(span, 1), columns)
        // Never past the width there is: with none, the spacing alone overran it.
        return min(max(0, width), column * CGFloat(spanned) + spacing * CGFloat(spanned - 1))
    }

    static let wide: [PortalCard: PortalCell] = [
        .platformLoad: PortalCell(row: 0, column: 0, span: 1),
        .storage: PortalCell(row: 0, column: 1, span: 1),
        .batchJobs: PortalCell(row: 0, column: 2, span: 1),
        .sessions: PortalCell(row: 1, column: 0, span: 3),
        .images: PortalCell(row: 2, column: 0, span: 2),
        .recentLaunches: PortalCell(row: 2, column: 2, span: 1),
    ]

    /// One column, in the same order as wide.
    static let narrow: [PortalCard: PortalCell] = Dictionary(uniqueKeysWithValues:
        PortalCard.allCases.enumerated().map { ($1, PortalCell(row: $0, column: 0, span: columns)) })

    static func arrangement(forWidth width: CGFloat) -> [PortalCard: PortalCell] {
        width >= breakpoint ? wide : narrow
    }

    /// The arrangement row by row, each row's cards left to right. A card
    /// not `present` keeps its place in a row others share — the next card
    /// must not slide into its column — and a row with none present goes.
    static func rows(_ arrangement: [PortalCard: PortalCell],
                     present: Set<PortalCard> = Set(PortalCard.allCases)) -> [[(card: PortalCard, cell: PortalCell)]] {
        Dictionary(grouping: arrangement.map { (card: $0.key, cell: $0.value) }, by: \.cell.row)
            .sorted { $0.key < $1.key }
            .map { $0.value.sorted { $0.cell.column < $1.cell.column } }
            .filter { row in row.contains { present.contains($0.card) } }
    }
}

/// Lays the Portal's cards out by an arrangement, across `width`. A layout of
/// its own, not a `Grid` of rows: there a card moving to another row was a new
/// view, and lost its filter and its open sheet.
struct PortalGrid: Layout {
    struct CardKey: LayoutValueKey {
        static let defaultValue: PortalCard? = nil
    }

    let arrangement: [PortalCard: PortalCell]
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let heights = rows(subviews).map(\.height)
        let gaps = PortalLayout.spacing * CGFloat(max(0, heights.count - 1))
        return CGSize(width: width, height: heights.reduce(0, +) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = PortalLayout.width(ofSpan: 1, in: width) + PortalLayout.spacing
        var y = bounds.minY
        for row in rows(subviews) {
            for (subview, cell) in row.cards {
                subview.place(at: CGPoint(x: bounds.minX + column * CGFloat(cell.column), y: y), anchor: .topLeading,
                              proposal: ProposedViewSize(width: PortalLayout.width(ofSpan: cell.span, in: width),
                                                         height: row.height))
            }
            y += row.height + PortalLayout.spacing
        }
    }

    /// The rows that hold a card, top down, each as tall as its tallest. A card
    /// not there keeps its column empty; a row with none is not there at all.
    private func rows(_ subviews: Subviews) -> [(height: CGFloat, cards: [(LayoutSubview, PortalCell)])] {
        let placed = subviews.compactMap { subview -> (LayoutSubview, PortalCell)? in
            guard let card = subview[CardKey.self], let cell = arrangement[card] else { return nil }
            return (subview, cell)
        }
        let bySubview = Dictionary(uniqueKeysWithValues: placed.map { ($0.1, $0.0) })
        return PortalLayout.rows(arrangement, present: Set(subviews.compactMap { $0[CardKey.self] }))
            .map { row in
                let cards = row.compactMap { entry in bySubview[entry.cell].map { ($0, entry.cell) } }
                let height = cards.map { subview, cell in
                    subview.sizeThatFits(ProposedViewSize(width: PortalLayout.width(ofSpan: cell.span, in: width),
                                                          height: nil)).height
                }.max() ?? 0
                return (height, cards)
            }
    }
}
