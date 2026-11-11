// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The round mark of one among several to pick: filled on the one chosen.
struct ChoiceMark: View {
    let chosen: Bool

    var body: some View {
        Image(systemName: chosen ? "largecircle.fill.circle" : "circle")
            .foregroundStyle(chosen ? Color.accentColor : .secondary)
            .accessibilityHidden(true)
    }
}

/// A row that is a choice, and looks it (the person, 2026-11-10: the
/// analyses read as plain text until one was chosen): an edge at rest, a
/// fill under the pointer, a dip when pressed, the accent when chosen.
struct ChoiceRowStyle: ButtonStyle {
    let chosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        Row(label: configuration.label, pressed: configuration.isPressed, chosen: chosen)
    }

    private struct Row: View {
        let label: Configuration.Label
        let pressed: Bool
        let chosen: Bool
        @State private var hovering = false

        private let shape = RoundedRectangle(cornerRadius: 6)

        var body: some View {
            label
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(fill, in: shape)
                .overlay(shape.strokeBorder(edge, lineWidth: 1))
                .contentShape(shape)
                .opacity(pressed ? 0.7 : 1)
                .onHover { hovering = $0 }
        }

        private var fill: Color {
            if chosen { return .accentColor.opacity(0.12) }
            return hovering ? .primary.opacity(0.06) : .clear
        }

        private var edge: Color {
            if chosen { return .accentColor.opacity(0.6) }
            return .primary.opacity(hovering ? 0.3 : 0.15)
        }
    }
}
