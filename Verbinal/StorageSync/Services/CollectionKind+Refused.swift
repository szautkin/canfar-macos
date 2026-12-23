// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// An item of another device the store here did not take.
extension CollectionKind {
    func keep(_ item: Item, _ name: String, _ pass: inout Pass) async {
        pass.applied.note(name, before: pass.here[name], applied: item.content)
        await fromAnotherDevice { await collection.apply(item) }
    }

    /// An item the store refused is as it was before this sync: its base does
    /// not move, and nothing of it is left to choose.
    func putBackRefused(_ pass: inout Pass, _ context: StorageKindContext) async -> Set<String> {
        guard !pass.applied.isEmpty else { return [] }
        let now = Dictionary(await collection.items().map { ($0.fileName, $0.content) }, uniquingKeysWith: { first, _ in first })
        let refused = pass.applied.refused(now: now)
        guard !refused.isEmpty else { return [] }
        let had = CollectionSync.bases(from: context.memory)
        for name in refused { pass.bases[name] = had[name] }
        pass.conflicts.removeAll { refused.contains($0.fileName) }
        pass.waiting = pass.waiting.filter { !refused.contains($0.value.fileName) }
        for row in context.waiting where refused.contains(row.fileName) { pass.waiting[row.id] = row }
        pass.imported -= refused.count
        return refused
    }
}
