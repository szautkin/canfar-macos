// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit

extension XCTestCase {
    /// A file name for a store of this test's own, in the test run's folder;
    /// the file is removed when the test ends.
    func temporaryStoreName(_ stem: String) -> String {
        let name = "test-\(stem)-\(UUID().uuidString).json"
        let url = AppSupport.directory.appendingPathComponent("Verbinal").appendingPathComponent(name)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return name
    }

    /// Defaults of this test's own, emptied when the test ends.
    func temporaryDefaults(_ stem: String) throws -> UserDefaults {
        let name = "\(stem).\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return defaults
    }

    /// Removes the test run's store files whose names begin with `prefix`.
    func removeStoreFiles(beginning prefix: String) {
        let folder = AppSupport.directory.appendingPathComponent("Verbinal")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
