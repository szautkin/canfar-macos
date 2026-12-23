// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
@testable import Verbinal

/// Registry secrets in a dictionary, never the Mac's Keychain; `locked` is a
/// Keychain that cannot be read.
final class SecretsVault {
    var kept: [String: String] = [:]
    var locked = false
    struct Locked: LocalizedError { var errorDescription: String? { "The Keychain is locked." } }

    var secrets: RegistrySecrets {
        func open() throws { if locked { throw Locked() } }
        return RegistrySecrets(read: { try open(); return self.kept[$0] },
                               write: { try open(); self.kept[$1] = $0 },
                               remove: { try open(); self.kept[$0] = nil })
    }
}
