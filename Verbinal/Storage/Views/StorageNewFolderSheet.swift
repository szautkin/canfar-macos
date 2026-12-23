// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct StorageNewFolderSheet: View {
    var model: StorageBrowserModel
    @Binding var isPresented: Bool
    @State private var folderName = ""
    @FocusState private var nameFieldFocused: Bool
    /// The sheet's wait for the folder being made; Cancel stops waiting.
    @State private var creating: Task<Void, Never>?
    @State private var problem: String?

    private var isNameEmpty: Bool {
        folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("New Folder")
                .font(.headline)
            TextField("Folder name", text: $folderName)
                .textFieldStyle(.roundedBorder)
                .focused($nameFieldFocused)
                .onSubmit { createFolder() }
                .disabled(creating != nil)
            if let problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Cancel") {
                    creating?.cancel()
                    folderName = ""
                    isPresented = false
                }
                .buttonStyle(.bordered)
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Create") {
                    createFolder()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isNameEmpty || creating != nil)
            }
        }
        .padding()
        .frame(width: 300)
        .onAppear { nameFieldFocused = true }
    }

    private func createFolder() {
        guard !isNameEmpty, creating == nil else { return }
        problem = nil
        // The folder is made whether or not the sheet is still waited on.
        let made = Task { [model, folderName] in await model.createFolder(name: folderName) }
        creating = Task {
            let why = await made.value
            guard !Task.isCancelled else { return }
            creating = nil
            if let why {
                problem = why
            } else {
                folderName = ""
                isPresented = false
            }
        }
    }
}
