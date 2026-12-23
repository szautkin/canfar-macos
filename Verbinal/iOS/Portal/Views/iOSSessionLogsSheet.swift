// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// A session's events and logs, on iPhone and iPad alike. Opens at once and
/// loads inside, so a tap always answers.
struct iOSSessionLogsSheet: View {
    let session: Session
    var model: SessionListModel

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0
    @State private var events: Result<String, Error>?
    @State private var logs: Result<String, Error>?

    /// What the tab shown has had back; nil while it loads.
    private var fetched: Result<String, Error>? { selectedTab == 0 ? events : logs }

    private var currentContent: String {
        let empty = selectedTab == 0 ? String(localized: "No events available") : String(localized: "No logs available")
        return fetched.map { SessionDisplay.logResultText($0, emptyFallback: empty) } ?? ""
    }

    /// There is text of the session's own, not a note that there is none.
    private var canCopy: Bool {
        guard case .success(let text) = fetched else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Events or logs", selection: $selectedTab) {
                    Text("Events").tag(0)
                    Text("Logs").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding()

                if fetched == nil {
                    Spacer()
                    ProgressView("Loading...")
                    Spacer()
                } else {
                    ScrollView {
                        Text(currentContent)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .background(Color.textFieldBackground)
                    // Pulled down, the tab is asked for again.
                    .refreshable {
                        if selectedTab == 0 { await loadEvents() } else { await loadLogs() }
                    }
                }
            }
            .navigationTitle(session.sessionName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        PlatformClipboard.copy(currentContent)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel(Text("Copy"))
                    .disabled(!canCopy)
                }
            }
        }
        // Apart, so the one that answers first is shown first.
        .task(id: session.id) { await loadEvents() }
        .task(id: session.id) { await loadLogs() }
        .iosSheetChrome()
    }

    private func loadEvents() async { events = await model.getSessionEvents(id: session.id) }
    private func loadLogs() async { logs = await model.getSessionLogs(id: session.id) }
}
