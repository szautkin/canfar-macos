// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import SwiftUI
import XCTest
@testable import Verbinal

/// The Terms of Use as a test says they stand — accepted, or not yet — on
/// defaults of its own. `ContentView` made its own service on the test host's
/// defaults, where nothing is ever accepted: every screen hosted in a test
/// was under the gate, and passed only because the accessibility tree saw
/// through it (LegalAgreementGateTests caught that, 2026-11-12).
@MainActor
enum TermsForTests {
    /// A service with the Terms `accepted` or not, and the defaults it keeps
    /// them in, removed when `test` ends.
    static func service(accepted: Bool, removedAfter test: XCTestCase) -> (LegalAgreementService, UserDefaults) {
        let suite = "verbinal.tests.legal.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        test.addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let service = LegalAgreementService(defaults: defaults)
        if accepted { service.accept() }
        return (service, defaults)
    }

    /// `ContentView` as it is once the person has agreed: the Terms accepted
    /// and the Welcome card seen, on defaults of the test's own — with the
    /// card unseen, as the test host has it, it comes up over every screen.
    static func agreed(removedAfter test: XCTestCase) -> some View {
        let (legal, defaults) = service(accepted: true, removedAfter: test)
        defaults.set(WelcomePreferences.currentVersion, forKey: WelcomePreferences.seenVersionKey)
        return ContentView(legal: legal).defaultAppStorage(defaults)
    }
}
