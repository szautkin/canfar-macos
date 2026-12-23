// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// A session type's picture on its tint: the session card's and a recent launch's.
struct SessionTypeIcon: View {
    let type: String
    /// The tile's side, and the picture's within it.
    let side: CGFloat
    let artSide: CGFloat
    /// The symbol's, for a type with no picture.
    let font: Font
    let cornerRadius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius)
                .fill(SessionDisplay.typeColor(type).opacity(0.15))
            if let asset = SessionDisplay.typeImageAsset(type) {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: artSide, height: artSide)
            } else {
                Image(systemName: SessionDisplay.typeIcon(type))
                    .font(font)
                    .foregroundStyle(SessionDisplay.typeColor(type))
            }
        }
        .frame(width: side, height: side)
    }
}
