// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Opening Storage at a folder, from anywhere in the app.
extension AppState {
    /// Storage to open at a folder in the person's home; the view that holds
    /// the Storage browser applies it and clears it.
    struct StorageFolderRequest: Equatable, Sendable {
        let id = UUID()
        let path: String
    }

    /// Opens Storage at `path`, relative to the person's home.
    func showStorageFolder(_ path: String) {
        storageFolderRequest = StorageFolderRequest(path: path)
        navigateTo(.storage)
    }
}
