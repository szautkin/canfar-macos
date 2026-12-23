// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit

/// MainActor-bound observable store for `AIComputeSettings`: the image and
/// size of the session the agent `run_code` tool runs on, in `UserDefaults`
/// under `com.codebg.Verbinal.aiCompute.*`, and the registry's `credentials`.
///
/// Sibling of `ImageDiscoverySettingsService`, with keys and a Keychain
/// service of its own: the compute image's credentials are not the
/// inspector's.
@MainActor
@Observable
final class AIComputeSettingsService {

    private nonisolated static let keyPrefix = "com.codebg.Verbinal.aiCompute"
    private static let keyImage  = AIComputeImage.imageDefaultsKey
    private static let keyCores  = AIComputeImage.coresDefaultsKey
    private static let keyRam    = AIComputeImage.ramDefaultsKey

    /// The registry the compute image is pulled from, and what it is asked with.
    let credentials: RegistryCredentialsStore

    @ObservationIgnored private let userDefaults: UserDefaults

    /// The image and size; the registry's part is `credentials`'.
    private var own = AIComputeSettings()

    /// Where each setting changed is recorded (plan 23 C).
    @ObservationIgnored private let changes: ChangeLog

    init(userDefaults: UserDefaults = .standard, changes: ChangeLog = .shared,
         secrets: RegistrySecrets = .keychain(service: AIComputeSettingsService.keyPrefix)) {
        self.userDefaults = userDefaults
        self.changes = changes
        credentials = RegistryCredentialsStore(feature: "AI Compute", keyPrefix: Self.keyPrefix, secrets: secrets,
                                               userDefaults: userDefaults, changes: changes)
        if let img = userDefaults.string(forKey: Self.keyImage), !img.isEmpty {
            own.image = RegistryImage.normalized(img)
        }
        // `object(forKey:)` so an explicitly-saved 1 isn't confused with
        // "never set" (which `integer(forKey:)` also reports as 0).
        if let cores = userDefaults.object(forKey: Self.keyCores) as? Int, cores >= 1 {
            own.cores = cores
        }
        if let ram = userDefaults.object(forKey: Self.keyRam) as? Int, ram >= 1 {
            own.ram = ram
        }
    }

    var settings: AIComputeSettings {
        var settings = own
        settings.registryHost = credentials.registryHost
        settings.username = credentials.username
        settings.hasSecret = credentials.hasSecret
        return settings
    }

    // MARK: - Write knobs

    /// Set the compute image. Empty genuinely unsets it (disabling
    /// `run_code`) — there is no built-in fallback image.
    func setImage(_ value: String) {
        // As pasted from a browser: no scheme or spaces, which a reference cannot have.
        let trimmed = RegistryImage.normalized(value)
        guard trimmed != own.image else { return }
        if trimmed.isEmpty {
            userDefaults.removeObject(forKey: Self.keyImage)
        } else {
            userDefaults.set(trimmed, forKey: Self.keyImage)
        }
        own.image = trimmed
        // It decides whether run_code can run, and on what (plan 23 C).
        changes.done("change_setting", trimmed.isEmpty ? "the AI Compute image to none — run_code is off"
                                                       : "the AI Compute image to \(trimmed)")
    }

    /// Set the default core count for the compute instance. Clamped to
    /// >= 1 (a 0-core request is the shared/flexible pool, which the
    /// compute watcher isn't sized for). Persisted to the same key the
    /// non-isolated `AIComputeImage.resolvedResources()` reads.
    func setCores(_ value: Int) {
        let clamped = max(1, value)
        guard clamped != own.cores else { return }
        userDefaults.set(clamped, forKey: Self.keyCores)
        own.cores = clamped
        changes.done("change_setting", "the AI Compute cores to \(clamped)")
    }

    /// Set the default RAM (GB) for the compute instance. Same >= 1
    /// clamp + shared-key contract as `setCores`.
    func setRam(_ value: Int) {
        let clamped = max(1, value)
        guard clamped != own.ram else { return }
        userDefaults.set(clamped, forKey: Self.keyRam)
        own.ram = clamped
        changes.done("change_setting", "the AI Compute RAM to \(clamped) GB")
    }

    func resetToDefaults() throws {
        let changed = !settings.isAllDefaults
        try credentials.reset()
        userDefaults.removeObject(forKey: Self.keyImage)
        userDefaults.removeObject(forKey: Self.keyCores)
        userDefaults.removeObject(forKey: Self.keyRam)
        own = AIComputeSettings()
        if changed { changes.done("change_setting", "the AI Compute settings to their defaults") }
    }
}
