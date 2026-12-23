// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest

/// The condition never came true within the time given.
struct NeverHappened: Error, CustomStringConvertible {
    let description: String
}

/// Waits until `done`, looking every 10 ms, and fails the test when it has not
/// within `limit`: a wait is bounded, and one that runs out is never passed by.
/// `what` is read then, so it can say how far things came.
func eventually(_ what: @autoclosure () -> String, within limit: Duration = .seconds(10),
                isolation: isolated (any Actor)? = #isolation, file: StaticString = #filePath, line: UInt = #line,
                until done: () async throws -> Bool) async throws {
    let deadline = ContinuousClock.now + limit
    while try await !done() {
        if ContinuousClock.now >= deadline {
            let never = NeverHappened(description: "not within \(limit): \(what())")
            XCTFail(never.description, file: file, line: line)
            throw never
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}
