// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os

private let storageFolderLogger = Logger(subsystem: "com.codebg.Verbinal", category: "StorageFolder")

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

    /// Whether `path`, relative to the person's home, is in their storage
    /// now; nil when it could not be asked — signed out, or no answer.
    /// Asked before Show in Storage is offered: it opened folders that were
    /// not there yet (the person, 2026-11-12).
    func storageFolderExists(_ path: String) async -> Bool? {
        guard !username.isEmpty else { return nil }
        let storage = VOSpaceBrowserService(network: network, endpoints: liveEndpoints)
        do {
            return try await storage.node(username: username, path: path) != nil
        } catch is CancellationError {
            return nil
        } catch {
            storageFolderLogger.error("Could not ask storage for \(path, privacy: .public): \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}
