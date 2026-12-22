// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct NotebookRootView: View {
    /// The addon-shell owns the tab host so it can open files handed in via
    /// `AddonBeacon` activations. Pass it down as a parameter rather than
    /// owning it with `@State` here.
    var tabHost: NotebookTabHostModel
    @State private var showRecovery = false
    @State private var recoverableFiles: [(url: URL, name: String, date: Date)] = []

    var body: some View {
        VStack(spacing: 0) {
            if tabHost.tabs.isEmpty {
                welcomePage
            } else {
                // Tab bar
                tabBar
                Divider()
                // Active notebook
                if let model = tabHost.activeTab {
                    NotebookView(model: model, tabHost: tabHost)
                        // One view per notebook, so its key monitor acts on that one.
                        .id(model.id)
                }
            }
        }
        .task { PythonDiscoveryService.shared.discoverIfNeeded() }
        .onChange(of: PythonDiscoveryService.shared.pythonPath) { _, _ in
            // Notebooks opened before Python was found.
            for tab in tabHost.tabs { tab.checkDependencies() }
        }
        .task {
            if tabHost.tabs.isEmpty {
                let files = AutoSaveService.findRecoverableFiles()
                if !files.isEmpty {
                    recoverableFiles = files
                    showRecovery = true
                }
            }
        }
        .sheet(isPresented: $showRecovery) {
            NotebookRecoverySheet(
                isPresented: $showRecovery,
                recoverableFiles: $recoverableFiles,
                tabHost: tabHost
            )
        }
    }

    // MARK: - Tab Bar

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Array(tabHost.tabs.enumerated()), id: \.element.id) { index, tab in
                    HStack(spacing: 4) {
                        Button { tabHost.activeTabIndex = index } label: {
                            Text(tab.tabTitle)
                                .font(.caption)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .background(index == tabHost.activeTabIndex ? Color.accentColor.opacity(0.15) : .clear)
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                        Button { tabHost.closeTab(at: index) } label: {
                            Image(systemName: "xmark").font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 2)
                }

                Button { tabHost.newTab() } label: {
                    Image(systemName: "plus").font(.caption)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
        }
        .frame(height: 28)
        .background(.bar)
    }

    // MARK: - Welcome Page

    private var welcomePage: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "terminal")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Notebook")
                .font(.title2)
            Text("Create or open a Jupyter notebook.")
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button("New Notebook") { tabHost.newTab() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                Button("Open File") {
                    do { try tabHost.openWithPicker() }
                    catch { tabHost.lastError = "Failed to open: \(error.localizedDescription)" }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .keyboardShortcut("o", modifiers: .command)
            }

            if let error = tabHost.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal)
            }

            if PythonDiscoveryService.shared.isSearching {
                HStack(spacing: 4) {
                    ProgressView().scaleEffect(0.6)
                    Text("Looking for Python...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if PythonDiscoveryService.shared.didSearch && !PythonDiscoveryService.shared.isAvailable {
                VStack(spacing: 4) {
                    Label("Python 3 not found", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                    Text("brew install python3")
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            } else if let path = PythonDiscoveryService.shared.pythonPath {
                Label(path, systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.green)
            }

            // Recent notebooks
            if !tabHost.recentNotebooks.entries.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recent Notebooks")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    ForEach(tabHost.recentNotebooks.entries.prefix(5)) { entry in
                        Button {
                            do { try tabHost.openFile(url: entry.resolvedURL()) }
                            catch { tabHost.lastError = error.localizedDescription }
                        } label: {
                            HStack {
                                Image(systemName: "doc.text")
                                    .font(.caption2)
                                Text(entry.name)
                                    .font(.caption)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)
            }

            Spacer()
        }
    }
}
