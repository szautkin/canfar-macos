// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the conflicts' rows say of the items here.
extension CollectionKind {
    func gone(of conflicts: [SyncConflict]) async -> Set<String> {
        guard !conflicts.isEmpty else { return [] }
        let here = Set(await collection.items().map(\.fileName))
        return Set(conflicts.filter { !here.contains($0.fileName) }.map(\.id))
    }

    func titles(of conflicts: [SyncConflict]) async -> [String: String] {
        guard !conflicts.isEmpty else { return [:] }
        let here = Dictionary(await collection.items().map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
        return Dictionary(conflicts.compactMap { conflict in here[conflict.fileName].map { (conflict.id, collection.title(of: $0)) } },
                          uniquingKeysWith: { first, _ in first })
    }
}

extension CollectionKind {
    func exportedCount() async -> Int {
        Set(await collection.items().filter { $0.removedAt == nil }.map(\.fileName)).count
    }
}
