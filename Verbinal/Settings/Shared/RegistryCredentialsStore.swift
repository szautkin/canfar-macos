// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit

/// A container registry's host, username and secret, as one feature keeps
/// them. Image Discovery and AI Compute each have their own, apart: the
/// defaults' keys and the Keychain service are the feature's, so setting one
/// does not fill in the other.
///
/// The host and username are in `UserDefaults`; the secret is in the Keychain,
/// one an account (`<host>:<username>`), and is only ever read to be sent.
@MainActor
@Observable
final class RegistryCredentialsStore {

    static let defaultHost = "images.canfar.net"

    private(set) var registryHost = RegistryCredentialsStore.defaultHost
    private(set) var username = ""
    /// A secret is kept for this host and username.
    private(set) var hasSecret = false

    @ObservationIgnored private let hostKey: String
    @ObservationIgnored private let usernameKey: String
    /// The feature, as a recorded change names it.
    @ObservationIgnored private let feature: String
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let secrets: RegistrySecrets
    /// Where each change is recorded: a secret as saved or removed, never its
    /// value (plan 23 C).
    @ObservationIgnored private let changes: ChangeLog

    /// `keyPrefix` begins the feature's keys in the defaults; `feature` is its
    /// name in the log.
    init(feature: String, keyPrefix: String, secrets: RegistrySecrets,
         userDefaults: UserDefaults, changes: ChangeLog) {
        self.feature = feature
        hostKey = "\(keyPrefix).registryHost"
        usernameKey = "\(keyPrefix).username"
        self.secrets = secrets
        self.userDefaults = userDefaults
        self.changes = changes
        if let host = userDefaults.string(forKey: hostKey), !host.isEmpty { registryHost = host }
        if let user = userDefaults.string(forKey: usernameKey), !user.isEmpty { username = user }
        lookForSecret()
    }

    /// Nothing the person set is kept.
    var isDefault: Bool { username.isEmpty && !hasSecret && registryHost == Self.defaultHost }

    // MARK: - Changing them

    /// Blank is the default host. As pasted from a browser: the host alone,
    /// which the test's URL and the Keychain account are made of.
    func setRegistryHost(_ value: String) {
        var host = RegistryImage.normalized(value)
        while host.hasSuffix("/") { host.removeLast() }
        let final = host.isEmpty ? Self.defaultHost : host
        guard final != registryHost else { return }
        userDefaults.set(final, forKey: hostKey)
        registryHost = final
        changes.done("change_setting", "the \(feature) registry host to \(final)")
        lookForSecret()
    }

    func setUsername(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != username else { return }
        userDefaults.set(trimmed, forKey: usernameKey)
        username = trimmed
        changes.done("change_setting", "the \(feature) registry username to \(trimmed.isEmpty ? "none" : trimmed)")
        lookForSecret()
    }

    /// Keeps `value` for the host and username as they are; a blank one
    /// removes the secret kept.
    func setSecret(_ value: String) throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return try clearSecret() }
        // Without a username there is no account to keep it under.
        guard !username.isEmpty else { throw Refusal.usernameRequired }
        try secrets.write(trimmed, account)
        hasSecret = true
        changes.done("save_secret", "the \(feature) registry secret for \(username) at \(registryHost)")
    }

    func clearSecret() throws {
        // Without a username there is no account, so nothing was stored.
        guard !username.isEmpty else { return }
        let hadSecret = hasSecret
        try secrets.remove(account)
        hasSecret = false
        guard hadSecret else { return }
        changes.done("remove_secret", "the \(feature) registry secret for \(username) at \(registryHost)")
    }

    /// The default host, no username and no secret. The feature records its reset.
    func reset() throws {
        try clearSecret()
        userDefaults.removeObject(forKey: hostKey)
        userDefaults.removeObject(forKey: usernameKey)
        registryHost = Self.defaultHost
        username = ""
    }

    // MARK: - Using them

    /// The username and secret to pull an image with; nil when either is
    /// missing or the Keychain cannot be read: the image is then asked for
    /// without them, as a public one is.
    func login() -> (username: String, secret: String)? {
        guard let secret = try? secret() else { return nil }
        return (username, secret)
    }

    /// Asks the registry whether it takes them, before a session that could
    /// not pull its image waits minutes in Pending.
    func test(session: URLSession = .shared) async -> OCIRegistryAuthProbe.Outcome {
        let kept: String?
        do {
            kept = try secret()
        } catch {
            // The secret may well be there: not the words for one that is missing.
            return .missingConfiguration(reason: String(localized: "The Keychain could not be read: \(error.localizedDescription)"))
        }
        return await OCIRegistryAuthProbe.test(host: registryHost, user: username, secret: kept ?? "", session: session)
    }

    // MARK: - The secret

    private var account: String { "\(registryHost):\(username)" }

    /// An empty item is no secret.
    private func secret() throws -> String? {
        guard !username.isEmpty, let secret = try secrets.read(account), !secret.isEmpty else { return nil }
        return secret
    }

    /// Looks for one kept for the host and username now. A Keychain that
    /// cannot be read holds nothing up.
    private func lookForSecret() {
        hasSecret = ((try? secret()) ?? nil) != nil
    }

    enum Refusal: LocalizedError {
        case usernameRequired

        var errorDescription: String? {
            switch self {
            case .usernameRequired: String(localized: "Set a registry username before storing a secret.")
            }
        }
    }
}

/// Where a store's secrets are kept, by account.
struct RegistrySecrets {
    let read: (_ account: String) throws -> String?
    let write: (_ secret: String, _ account: String) throws -> Void
    let remove: (_ account: String) throws -> Void

    /// The Mac's Keychain, under a service of the feature's own.
    static func keychain(service: String) -> RegistrySecrets {
        RegistrySecrets(
            read: { try KeychainStorage.readGeneric(service: service, account: $0) },
            write: { try KeychainStorage.writeGeneric($0, service: service, account: $1) },
            remove: { try KeychainStorage.deleteGeneric(service: service, account: $0) })
    }
}
