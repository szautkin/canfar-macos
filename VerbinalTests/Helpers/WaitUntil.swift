// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

struct WaitedTooLong: Error, CustomStringConvertible {
    let description: String
}

/// Waits until `done` holds, looking every 25 ms; throws, so the test fails,
/// when it has not within `within`.
@MainActor
func waitUntil(_ what: @autoclosure () -> String, within: Duration = .seconds(10), _ done: () throws -> Bool) async throws {
    let end = ContinuousClock.now + within
    while try !done() {
        guard ContinuousClock.now < end else { throw WaitedTooLong(description: "waited \(within) for \(what())") }
        try await Task.sleep(for: .milliseconds(25))
    }
}
