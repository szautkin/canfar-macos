// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// What is typed in Settings' registry fields, before it is saved, and the
/// connection test under way. Kept by Save or Return, not by each keystroke.
@MainActor
@Observable
final class RegistryCredentialsForm {
    var host = ""
    var username = ""
    var secret = ""
    /// Why the secret, or the settings, could not be saved.
    var problem: String?
    private(set) var savedSecret = false
    private(set) var isTesting = false
    private(set) var outcome: OCIRegistryAuthProbe.Outcome?
    @ObservationIgnored private var testing: Task<Void, Never>?

    /// The fields as `store` has them, with nothing said of an earlier save
    /// or test.
    func show(_ store: RegistryCredentialsStore) {
        host = store.registryHost
        username = store.username
        secret = ""
        problem = nil
        savedSecret = false
        dropTest()
    }

    func saveHost(in store: RegistryCredentialsStore) {
        guard host != store.registryHost else { return }
        store.setRegistryHost(host)
        host = store.registryHost
        // It spoke of another host's credentials.
        dropTest()
    }

    func saveUsername(in store: RegistryCredentialsStore) {
        guard username != store.username else { return }
        store.setUsername(username)
        username = store.username
        dropTest()
    }

    /// A secret of spaces is no secret, and one needs a username.
    var canSaveSecret: Bool { !Self.isBlank(secret) && !Self.isBlank(username) }

    /// Keeps the secret for the host and username on screen, which it is
    /// filed under. Blanks remove nothing: that is Remove Secret's.
    func saveSecret(in store: RegistryCredentialsStore) {
        guard canSaveSecret else { return }
        saveHost(in: store)
        saveUsername(in: store)
        do {
            try store.setSecret(secret)
            secret = ""
            problem = nil
            savedSecret = true
            dropTest()
        } catch {
            problem = error.localizedDescription
            savedSecret = false
        }
    }

    func removeSecret(from store: RegistryCredentialsStore) {
        do {
            try store.clearSecret()
            problem = nil
            savedSecret = false
            dropTest()
        } catch {
            problem = error.localizedDescription
        }
    }

    func canTest(_ store: RegistryCredentialsStore) -> Bool {
        !isTesting && !Self.isBlank(host) && !Self.isBlank(username) && store.hasSecret
    }

    /// Tests the host and username on screen, saved first, with the secret
    /// kept for them.
    func test(_ store: RegistryCredentialsStore, session: URLSession = .shared) {
        saveHost(in: store)
        saveUsername(in: store)
        dropTest()
        isTesting = true
        testing = Task {
            let outcome = await store.test(session: session)
            // Dropped since: it speaks of credentials no longer there.
            guard !Task.isCancelled else { return }
            self.outcome = outcome
            self.isTesting = false
        }
    }

    /// Forgets the last test, and one under way.
    func dropTest() {
        testing?.cancel()
        testing = nil
        isTesting = false
        outcome = nil
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
