// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Displays all FITS header cards for the selected HDU with search filtering.
struct FITSHeaderPanel: View {
    var model: FITSViewerModel
    @State private var filterText = ""

    /// The cards the filter keeps, each with its place in the header.
    private var filteredCards: [(offset: Int, element: FITSCard)] {
        guard let hdu = model.selectedHDU else { return [] }
        let cards = Array(hdu.header.orderedCards.enumerated())
        guard !filterText.isEmpty else { return cards }
        return cards.filter { _, card in
            card.keyword.localizedCaseInsensitiveContains(filterText) ||
            card.value.localizedCaseInsensitiveContains(filterText) ||
            card.comment.localizedCaseInsensitiveContains(filterText)
        }
    }

    var body: some View {
        let cards = filteredCards
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Header")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(cards.count) cards")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)

            TextField("Filter keywords…", text: $filterText)
                .textFieldStyle(.roundedBorder)
                .font(.caption2)
                .padding(.horizontal, 8)

            if cards.isEmpty {
                if filterText.isEmpty {
                    Text("No header cards")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView.search(text: filterText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                List(cards, id: \.offset) { _, card in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack {
                            Text(card.keyword)
                                .font(.system(.caption2, design: .monospaced).bold())
                                .frame(width: 70, alignment: .leading)
                            Text("=")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(card.value)
                                .font(.system(.caption2, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        if !card.comment.isEmpty {
                            Text("/ \(card.comment)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
    }
}
