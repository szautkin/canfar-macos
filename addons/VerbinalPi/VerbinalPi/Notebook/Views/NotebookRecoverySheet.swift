// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct NotebookRecoverySheet: View {
    @Binding var isPresented: Bool
    @Binding var recoverableFiles: [(url: URL, name: String, date: Date)]
    var tabHost: NotebookTabHostModel
    /// Why each file that did not open was refused; it stays listed to be discarded.
    @State private var failures: [URL: String] = [:]

    var body: some View {
        VStack(spacing: 16) {
            Text("Recover Unsaved Notebooks?")
                .font(.headline)

            Text("The following notebooks were not saved before the app closed:")
                .font(.caption)
                .foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach(recoverableFiles, id: \.url) { file in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.name)
                                    .font(.caption.bold())
                                Text(file.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                if let failure = failures[file.url] {
                                    Label(failure, systemImage: "exclamationmark.triangle")
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                            }
                            Spacer()
                            Button("Recover") {
                                recover(file.url)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            Button("Discard") {
                                discard(file.url)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 6).fill(.background.secondary))
                    }
                }
            }
            .frame(maxHeight: 200)

            HStack {
                Button("Recover All") {
                    for file in recoverableFiles {
                        recover(file.url)
                    }
                }
                .buttonStyle(.borderedProminent)
                Spacer()
                Button("Discard All") {
                    AutoSaveService.discardAll()
                    recoverableFiles = []
                    isPresented = false
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .frame(width: 450)
    }

    private func recover(_ url: URL) {
        do {
            try tabHost.recover(url)
            remove(url)
        } catch {
            failures[url] = "Could not be opened: \(error.localizedDescription)"
        }
    }

    private func discard(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        remove(url)
    }

    private func remove(_ url: URL) {
        recoverableFiles.removeAll { $0.url == url }
        if recoverableFiles.isEmpty { isPresented = false }
    }
}
