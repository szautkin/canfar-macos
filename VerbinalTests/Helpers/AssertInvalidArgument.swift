// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit

/// `work` is refused as a wrong argument, and nothing else.
func assertInvalidArgument(_ what: String, isolation: isolated (any Actor)? = #isolation,
                           file: StaticString = #filePath, line: UInt = #line,
                           _ work: () async throws -> Void) async {
    do {
        try await work()
        XCTFail("expected invalidArgument for \(what)", file: file, line: line)
    } catch ToolFailureReason.invalidArgument {
    } catch {
        XCTFail("unexpected for \(what): \(error)", file: file, line: line)
    }
}
