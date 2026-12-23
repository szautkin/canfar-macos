// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit

/// MainActor-bound observable store for `ImageDiscoverySettings`: the
/// inspector image, in `UserDefaults` under
/// `com.codebg.Verbinal.imageDiscovery.*`, and the registry's `credentials`,
/// whose secret is in the Keychain under a service of its own.
@MainActor
@Observable
final class ImageDiscoverySettingsService {

    private nonisolated static let keyPrefix = "com.codebg.Verbinal.imageDiscovery"
    private static let keyInspectorImage = "\(keyPrefix).inspectorImage"

    /// The registry the images are read from, and what it is asked with.
    let credentials: RegistryCredentialsStore

    @ObservationIgnored private let userDefaults: UserDefaults

    /// Changed after the write, so the UI shows what is kept.
    private var inspectorImage: String

    /// Where each setting changed is recorded (plan 23 C).
    @ObservationIgnored private let changes: ChangeLog

    init(userDefaults: UserDefaults = .standard, changes: ChangeLog = .shared,
         secrets: RegistrySecrets = .keychain(service: ImageDiscoverySettingsService.keyPrefix)) {
        self.userDefaults = userDefaults
        self.changes = changes
        credentials = RegistryCredentialsStore(feature: "Image Discovery", keyPrefix: Self.keyPrefix, secrets: secrets,
                                               userDefaults: userDefaults, changes: changes)
        let image = userDefaults.string(forKey: Self.keyInspectorImage) ?? ""
        inspectorImage = image.isEmpty ? ImageDiscoverySettings.defaultInspectorImage : image
    }

    var settings: ImageDiscoverySettings {
        ImageDiscoverySettings(registryHost: credentials.registryHost, username: credentials.username,
                               hasSecret: credentials.hasSecret, inspectorImage: inspectorImage)
    }

    func setInspectorImage(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let final = trimmed.isEmpty ? ImageDiscoverySettings.defaultInspectorImage : trimmed
        guard final != inspectorImage else { return }
        userDefaults.set(final, forKey: Self.keyInspectorImage)
        inspectorImage = final
        changes.done("change_setting", "the image inspector to \(final)")
    }

    /// Erase every knob. Useful for "I'm done with this Mac"
    /// teardown; the Settings UI exposes this behind a destructive
    /// Reset button.
    func resetToDefaults() throws {
        let changed = !settings.isAllDefaults
        try credentials.reset()
        userDefaults.removeObject(forKey: Self.keyInspectorImage)
        inspectorImage = ImageDiscoverySettings.defaultInspectorImage
        if changed { changes.done("change_setting", "the Image Discovery settings to their defaults") }
    }

    /// The `x-skaha-registry-auth` header's value for a probe: nil without a
    /// username or a secret, and the probe then goes without it. The secret
    /// is read for each call, and not kept.
    func currentAuthHeader() -> String? {
        credentials.login().map { Data("\($0.username):\($0.secret)".utf8).base64EncodedString() }
    }
}
