// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest

/// The condition never came true within the time given.
struct NeverHappened: Error, CustomStringConvertible {
    let what: String
    var description: String { "never: \(what)" }
}

/// Waits until `done`, looking every 10 ms, and fails the test when it has not
/// by `timeout`: a wait is bounded, and one that runs out is never passed by.
func eventually(_ what: String, timeout: Duration = .seconds(10), isolation: isolated (any Actor)? = #isolation,
                file: StaticString = #filePath, line: UInt = #line, until done: () async throws -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while try await !done() {
        if clock.now >= deadline {
            XCTFail("never: \(what)", file: file, line: line)
            throw NeverHappened(what: what)
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}
