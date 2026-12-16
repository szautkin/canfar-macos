// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
#if os(macOS)
import AppKit
#endif

/// The language: what formats use, and the relaunch a new one needs. The
/// preference itself, and its writing, are `AppState`'s (its Localization).
extension AppState {
    /// Effective locale for date/number/currency formatting. Does NOT change
    /// which lproj Bundle.main reads from; that's driven by AppleLanguages
    /// and is only consulted at launch.
    var locale: Locale {
        let id = preferredLocaleIdentifier
        if id == "system" { return .current }
        return Locale(identifier: id)
    }

    /// Quit-and-relaunch Verbinal so the new AppleLanguages value takes
    /// effect for bundle-resolved strings.
    func relaunch() {
        #if os(macOS)
        let bundleURL = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
        #endif
    }
}
