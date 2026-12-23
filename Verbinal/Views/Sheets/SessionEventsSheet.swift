// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// What one job or session said, fetched together so that the title, the
/// events and the logs cannot come from different ones.
struct EventsAndLogs: Identifiable {
    let id = UUID()
    let title: String
    let events: String
    let logs: String

    init(title: String, events: Result<String, Error>, logs: Result<String, Error>) {
        self.title = title
        self.events = SessionDisplay.logResultText(events, emptyFallback: String(localized: "No events available"))
        self.logs = SessionDisplay.logResultText(logs, emptyFallback: String(localized: "No logs available"))
    }
}

struct SessionEventsSheet: View {
    let title: String
    let events: String
    let logs: String
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = Tab.events
    /// The tab last copied, when the clipboard took it.
    @State private var copiedTab: Tab?

    private enum Tab { case events, logs }

    private var currentContent: String {
        selectedTab == .events ? events : logs
    }

    /// How much is laid out: a long log drawn whole stops the app.
    static let shownLimit = 100_000

    /// The end of `text`, where a log says what happened.
    static func shown(_ text: String, limit: Int = shownLimit) -> (text: Substring, cut: Bool) {
        let tail = text.suffix(limit)
        return (tail, tail.startIndex != text.startIndex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Events / Logs: \(title)")
                .font(.headline)

            Picker("Events or Logs", selection: $selectedTab) {
                Text("Events").tag(Tab.events)
                Text("Logs").tag(Tab.logs)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            let shown = Self.shown(currentContent)
            if shown.cut {
                Text("Only the end of this long text is shown. Copy takes all of it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ScrollView {
                Text(shown.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color.textFieldBackground)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            HStack {
                Button(copiedTab == selectedTab ? "Copied" : "Copy") {
                    copiedTab = PlatformClipboard.copy(currentContent) ? selectedTab : nil
                }
                .help("Copy the current tab's content to the clipboard")

                Spacer()

                Button("Close") {
                    dismiss()
                }
                .buttonStyle(.bordered)
                .keyboardShortcut(.cancelAction)
                .help("Close this dialog (⎋)")
            }
        }
        .padding(20)
        .sheetFrame(minWidth: 600, minHeight: 450)
    }
}
