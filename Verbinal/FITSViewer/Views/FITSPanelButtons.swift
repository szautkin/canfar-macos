// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The buttons over the FITS Viewer's side panel: Open, and what the panel shows.
/// At their whole size, on a second line when the panel has no room: side by
/// side they need 340 points, and it has 220 to 320 (QA 100, 100-3).
struct FITSPanelButtons: View {
    @Binding var showHeader: Bool
    @Binding var showBookmarks: Bool
    @Binding var showMarks: Bool
    let open: () -> Void

    var body: some View {
        FlowLayout(spacing: 8) {
            button("Open", "doc.badge.plus", action: open)
                .opens("Open FITS File")
            button("Header", "list.bullet.rectangle") { showHeader.toggle() }
                .help("Toggle FITS header panel")
            button("Bookmarks", "bookmark") { showBookmarks.toggle() }
                .help("Toggle coordinate bookmarks panel")
            button("Marks", "pencil.and.outline") { showMarks.toggle() }
                .help("Toggle the marks panel: draw, list and export marks")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
    }

    private func button(_ title: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).font(.caption) }
            .buttonStyle(.bordered).controlSize(.small)
    }
}
