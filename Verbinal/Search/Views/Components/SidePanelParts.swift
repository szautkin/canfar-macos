// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// A side panel section's title and its Clear, which asks first: the list
/// cannot be brought back.
struct SidePanelHeader: View {
    let title: LocalizedStringKey
    let symbol: String
    let canClear: Bool
    /// What the confirmation is called, for an assistant to close it by.
    let confirmationName: String
    let question: String
    let onClear: () -> Void
    @State private var confirming = false

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
                .font(.caption.bold())
            Spacer()
            if canClear {
                Button("Clear") { confirming = true }
                    .font(.caption2)
                    .buttonStyle(.borderless)
                    .uiPresented(confirmationName, .confirmation, isPresented: $confirming)
                    .confirmationDialog(question, isPresented: $confirming) {
                        Button("Clear", role: .destructive, action: onClear)
                    }
            }
        }
    }
}

/// A card's name and date; a double click on the name renames it. Return
/// keeps the new name, Escape or clicking away leaves the old one.
struct SidePanelName: View {
    let name: String
    let date: Date
    let attribution: AgentAttribution?
    let rename: (String) -> Void
    @State private var isEditing = false
    @State private var draft = ""
    @FocusState private var focused: Bool

    /// The name to keep; nil for one that is blank.
    static func accepted(_ draft: String) -> String? {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        HStack {
            if isEditing {
                TextField("Name", text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption2)
                    .focused($focused)
                    .onAppear { focused = true }
                    .onSubmit {
                        if let new = Self.accepted(draft) { rename(new) }
                        isEditing = false
                    }
                    #if os(macOS)
                    .onExitCommand { isEditing = false }
                    #endif
                    .onChange(of: focused) { _, has in
                        if !has { isEditing = false }
                    }
            } else {
                Text(name)
                    .font(.caption2.bold())
                    .lineLimit(1)
                    .help(name)  // a long name is cut on one line: whole on hover (QA 79, 79-S-4)
                    .onTapGesture(count: 2) {
                        draft = name
                        isEditing = true
                    }
            }
            #if os(macOS)
            if let attribution {
                AgentAttributionBadge(attribution: attribution)
            }
            #endif
            Spacer()
            Text(SharedFormatters.monthDayShortTime.string(from: date))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }
}

extension View {
    /// The box round one entry of a side panel list.
    func sidePanelCard() -> some View {
        padding(8)
            .background(RoundedRectangle(cornerRadius: 6).fill(.background.secondary))
    }
}
