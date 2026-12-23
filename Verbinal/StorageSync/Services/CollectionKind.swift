// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O1 (SyncOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore
import VerbinalKit

/// Any collection of the person's work kept in VOSpace, by one rule (plans
/// 36 3.1, 45) — Research, workflows, guides, queries, runs:
/// - each item is a file in the collection's folder, carrying its history
///   (`SyncRevision`): its revision, the one it was made from, the device
///   that wrote it, and what it says;
/// - each device keeps, for each item, the revision it last synced and what
///   that said (`SyncBase`);
/// - this device's copy, its base and storage's decide — never a clock: a
///   change on one side goes to the other; changes on both merge field by
///   field (`SyncMerge`); a field both changed differently keeps storage's,
///   the first to reach it, and this device's waits as a conflict for the
///   person (`SyncConflict`);
/// - a change wins over a removal, and the person is told;
/// - a write is read again just before, and read back after: VOSpace has no
///   "write only if unchanged", so another device's write is never taken for
///   this one's, nor written over unseen;
/// - fields this build does not know are kept;
/// - nothing moves while `.verbinal` is readable by anyone.
///
/// Each waits until the person chooses to keep it in VOSpace (plan 36 3.2).
struct CollectionKind<Collection: SyncCollection>: StorageKind {
    typealias Item = Collection.Item

    let id: String
    let defaultFolder: String
    let declaredWhenFound = false
    let collection: Collection
    var changes: ChangeLog = .shared
    var now: @Sendable () -> Date = { Date() }

    /// One sync of the collection: what it knows, and what it did.
    struct Pass {
        let context: StorageKindContext
        var bases: [String: SyncBase]
        /// The items taken from storage: one decided twice arrives once.
        var arrived: Set<String> = []
        var sent = 0
        /// Found by this pass.
        var conflicts: [SyncConflict] = []
        /// Those waiting for the person, by id, kept current as the pass
        /// goes (plan 95 D8).
        var waiting: [String: SyncConflict] = [:]

        /// The latest revision read from storage for each item this pass.
        var seen: [String: SyncBase] = [:]
        /// Writes a write of the item holds beyond what is there: those this
        /// device took in whole from a line storage no longer has (plan 95).
        var holds: [String: [String: Int]] = [:]
        /// What the store here was asked to keep.
        var applied = SyncApplied()
        /// Each item's content here when the pass began.
        var here: [String: String] = [:]

        /// The item's fields waiting for the person, if any.
        func fieldsWaiting(_ name: String, of kind: String) -> SyncConflict? {
            waiting[SyncConflict.id(kind: kind, fileName: name, reason: .bothChanged)]
        }
    }

    /// Storage's copy of an item, as this sync knows it.
    private enum There {
        /// Not in storage.
        case absent
        /// As this device's base says: unchanged since it last synced.
        case asBase
        case item(Item)
    }

    /// How a decision ended: done, or overtaken by another device's write —
    /// decided again with what it wrote.
    private enum Decided {
        case done
        case overtaken(Item?)
        /// Sent, but storage still shows what was there before: not sent
        /// again now. The next sync finds it standing, or sends it again.
        case unseen
    }

    func sync(_ context: StorageKindContext) async throws -> StorageKindOutcome {
        // The person's words and work: never into a folder anyone can read.
        if let note = try await CollectionSync.publicRefusal(context) { return StorageKindOutcome(note: note) }
        var pass = Pass(context: context, bases: CollectionSync.bases(from: context.memory),
                        waiting: Dictionary(context.waiting.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
        let local = Dictionary(await collection.items().map { ($0.fileName, $0) }, uniquingKeysWith: { first, _ in first })
        pass.here = local.mapValues(\.content)
        let present = Set(context.items.map(\.name).filter { $0.hasSuffix(".json") })
        // With those the store refused before: asked again.
        let held = SyncApplied.held(in: context.memory)
        let changed = Set(context.changed.map(\.name).filter { $0.hasSuffix(".json") }).union(held)

        // What needs a look: changed there, changed or removed here, new on either side.
        let work = Set(local.keys).union(changed).union(pass.bases.keys).sorted().filter { name in
            let base = pass.bases[name]
            if changed.contains(name) || base?.rev == nil || !present.contains(name) { return true }
            guard let base else { return true }
            return local[name].map { $0.content != base.hash } ?? !base.removed
        }
        if !work.isEmpty { await context.progress(0, work.count) }
        for (done, name) in work.enumerated() {
            guard !Task.isCancelled else { break }
            await context.progress(done, work.count)
            let had = pass.bases[name]
            let typed = local[name].map { CollectionSync.content(of: $0) }, before = had?.content
            try await settle(name, mine: local[name], inStorage: present.contains(name),
                             changedThere: changed.contains(name), &pass)
            if let had, var now = pass.bases[name] {
                if now.rev != had.rev || now.hash != had.hash {
                    // What came before it: what storage had, read this pass,
                    // and what this device had before that.
                    var before = had
                    if let seen = pass.seen[name], seen.rev != now.rev || seen.hash != now.hash,
                       seen.rev != had.rev || seen.hash != had.hash {
                        before = seen.after(had)
                    }
                    pass.bases[name] = now.after(before)
                } else if now.earlier == nil, had.earlier != nil {
                    // The same revision, read again: what came before it stays
                    // (plan 95 F20).
                    now.earlier = had.earlier
                    pass.bases[name] = now
                }
            }
            if let row = pass.fieldsWaiting(name, of: id) {
                // Removed here by the person: nothing of it is left to choose.
                pass.waiting[row.id] = typed == nil ? nil
                    : CollectionSync.carried(row, typed: typed, base: before, now: pass.bases[name]?.content)
            }
        }
        let refused = await putBackRefused(&pass, context)
        // One per item: a decision taken again after another device's write says it once.
        let found = Dictionary(pass.conflicts.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        // An item the person removed here since: nothing of it is left to
        // choose (plan 95). Found again this pass, it is here again.
        var conflicts = pass.waiting.filter { local[$0.value.fileName] != nil }
        // A field found again takes its place; the item's other fields still
        // wait for the person (plan 95 F1).
        for conflict in found.values {
            if conflict.reason == .bothChanged, let waiting = conflicts[conflict.id] {
                let paths = Set(conflict.fields.map(\.path))
                conflicts[conflict.id] = conflict.with(fields: waiting.fields.filter { !paths.contains($0.path) } + conflict.fields)
            } else {
                conflicts[conflict.id] = conflict
            }
        }
        return StorageKindOutcome(imported: pass.arrived.count, sent: pass.sent,
                                  memory: CollectionSync.memory(of: pass.bases)
                                      .merging(SyncApplied.memory(of: refused, kind: id, held: held)) { base, _ in base },
                                  conflicts: conflicts.values.sorted { $0.id < $1.id }, found: found.count)
    }

    // MARK: - Deciding

    private func settle(_ name: String, mine: Item?, inStorage: Bool, changedThere: Bool, _ pass: inout Pass) async throws {
        var there: There = .absent
        if inStorage {
            if changedThere || pass.bases[name]?.rev == nil {
                // Unreadable now, or a newer build's format: left as it is, for the next sync.
                guard let item = try await read(name, pass.context), item.format <= Item.format else { return }
                there = .item(item)
            } else {
                there = .asBase
            }
        }
        // Three tries: a write another device overtakes is decided again with what it wrote.
        for _ in 0..<3 {
            switch try await decide(name, mine: mine, there: there, &pass) {
            case .done, .unseen: return
            case .overtaken(let item): there = item.map(There.item) ?? .absent
            }
        }
    }

    private func decide(_ name: String, mine: Item?, there: There, _ pass: inout Pass) async throws -> Decided {
        // Claimed for what was read before; decided again, it is claimed again.
        pass.holds[name] = nil
        switch there {
        case .absent:
            guard let mine else {
                // Removed here, and its file gone from storage: the removal
                // goes there, so the other devices remove it too rather than
                // write it again (plan 95 F5).
                guard let base = pass.bases[name] else { return .done }
                if !base.removed, let removal = removal(from: base, name: name) {
                    return try await write(removal, name: name, after: nil, &pass)
                }
                // Removed, and its mark gone too: this device keeps knowing it
                // removed it, so a device that never saw the removal and
                // writes the item again does not bring it back unasked.
                return .done
            }
            // New here — or its file was deleted from storage: written again.
            return try await write(mine, name: name, after: nil, &pass)

        case .asBase:
            guard var base = pass.bases[name] else { return .done }
            if base.mine {
                // This device's last write is still storage's: it stood. Its
                // stamp is the one it had when read back, to the millisecond,
                // so another device's write since would differ (plan 95 D9).
                base.mine = false
                base.parent = nil
                pass.bases[name] = base
            }
            let after = base.rev.map { Expected(rev: $0, hash: base.hash) }
            if let mine {
                guard mine.content != base.hash else { return .done }
                return try await write(mine, name: name, after: after, &pass)
            }
            guard !base.removed, let removal = removal(from: base, name: name) else { return .done }
            // Removed here: a mark goes, so the other devices remove it too.
            return try await write(removal, name: name, after: after, &pass)

        case .item(let theirs):
            let revision = SyncRevision(of: theirs)
            let had = pass.bases[name]
            var base = had, mine = mine
            pass.seen[name] = CollectionSync.base(of: theirs)
            if let written = base, written.mine {
                if revision.hash == written.hash || (revision.base == written.rev && revision.baseHash == written.hash)
                    || written.leads(to: revision) == true {
                    // It stood; or what is there says what this device wrote,
                    // whoever wrote it again (plan 95 F4); or it was made from
                    // it, however many writes since (plan 95).
                    base?.mine = false
                    base?.parent = nil
                } else if written.leads(to: revision) == nil {
                    if let rev = written.rev, revision.rev > 0, revision.base > rev {
                        // Made from a revision after this write's number: from
                        // this write, or from one that took its place, and
                        // nothing tells which. A field this write changed is
                        // asked where the two differ (plan 95 D23).
                        base = CollectionSync.uncertain(written)
                    } else {
                        // Another device's write took its place unseen, one that
                        // does not count writes: merged from what it was made
                        // from, so nothing of it is lost.
                        base = written.parent.map(SyncBase.init)
                    }
                }
                // Else what both were made from is found in the line below:
                // what it was made from may hold another device's write.
            }
            // What is there was not made from this base: its file deleted,
            // and written again by a device with an older copy (plan 95);
            // when its writes cannot tell, it says it was made from an older
            // one (G21). The merge's base is the latest this device had that
            // it was made from; with none known, there is none, and the
            // person chooses where the two differ.
            if let known = base, revision.hash != known.hash,
               known.leads(to: revision) == false || known.isOlder(than: revision) {
                let line = had?.line ?? []
                base = nil
                if let index = SyncBase.common(with: revision, in: line) {
                    base = line[index]
                    // A value this device took from another device's write,
                    // changed there too: that device asks the person, not
                    // this one, and what is there is taken (plan 95). Taken
                    // whole, those writes go on with this device's.
                    if let typed = mine, let from = line[index].content,
                       let imported = CollectionSync.imported(since: index, in: line, device: pass.context.device.id,
                                                              typed: CollectionSync.content(of: typed)) {
                        let there = CollectionSync.content(of: theirs)
                        var content = CollectionSync.content(of: typed), whole = true
                        for path in imported {
                            let now = CollectionSync.value(at: path[...], in: there)
                            if now != CollectionSync.value(at: path[...], in: from),
                               now != CollectionSync.value(at: path[...], in: content) {
                                CollectionSync.set(now, at: path[...], in: &content)
                                whole = false
                            }
                        }
                        // A structure cleared there, of which this device has only
                        // what it took from others: cleared here too (plan 95 G26).
                        for parent in Set(imported.filter { $0.count > 1 }.map { Array($0.dropLast()) })
                        where CollectionSync.value(at: parent[...], in: there) == nil
                            && CollectionSync.value(at: parent[...], in: content) != nil {
                            let own = CollectionSync.changedPaths(
                                CollectionSync.fields(of: CollectionSync.value(at: parent[...], in: from)),
                                CollectionSync.fields(of: CollectionSync.value(at: parent[...], in: content)), at: parent)
                            guard own.allSatisfy(imported.contains) else { continue }
                            CollectionSync.set(nil, at: parent[...], in: &content)
                            whole = false
                        }
                        if whole, let writes = had?.writes { pass.holds[name] = writes }
                        if content != CollectionSync.content(of: typed),
                           let rebased = CollectionSync.item(Item.self, from: typed, content: content, changedAt: typed.changedAt) {
                            await keep(rebased, name, &pass)
                            mine = rebased
                        }
                    }
                }
            }
            if theirs.removedAt != nil {
                guard let mine else {
                    pass.bases[name] = CollectionSync.base(of: theirs)
                    return .done
                }
                // A choice waiting here is a change here too (plan 95).
                if let base, mine.content == base.hash, pass.fieldsWaiting(name, of: id) == nil {
                    await drop(theirs, name, &pass)
                    pass.arrived.insert(name)
                    pass.bases[name] = CollectionSync.base(of: theirs)
                    return .done
                }
                // Removed there, changed here: the change wins (decided 3), and the person is told.
                pass.conflicts.append(conflict(.removedThere, name: name, item: mine, revision: revision, theirs: theirs))
                // What this device changed goes onto what was removed, field
                // by field, as any merge: what the other device changed
                // before removing it stays (plan 95).
                let result = SyncMerge.merge(base: base?.content, mine: CollectionSync.content(of: mine),
                                             theirs: CollectionSync.content(of: theirs))
                let told = result.conflicts.filter { !CollectionSync.isBookkeeping($0.path) }
                guard let kept = CollectionSync.item(Item.self, from: mine, content: result.merged, changedAt: now()) else {
                    return try await write(mine, name: name, after: Expected(revision), &pass)
                }
                if !told.isEmpty {
                    pass.conflicts.append(conflict(.bothChanged, name: name, item: kept, revision: revision, theirs: theirs,
                                                   fields: told))
                }
                if kept.content != mine.content { await keep(kept, name, &pass) }
                return try await write(kept, name: name, after: Expected(revision), &pass)
            }
            guard let mine else {
                // Removed here: known by the base this device had, even when
                // what is there cannot be told from it (plan 95).
                if let base = base ?? had, !base.removed {
                    if revision.hash == base.hash {
                        // Removed here, unchanged there: the removal goes.
                        let removal = removal(from: base, name: name) ?? marked(theirs)
                        return try await write(removal, name: name, after: Expected(revision), &pass)
                    }
                    // Removed here, changed there: the change wins (decided 3), and the person is told.
                    pass.conflicts.append(conflict(.removedHere, name: name, item: theirs, revision: revision, theirs: theirs))
                } else if let base = base ?? had, base.removed,
                          !(base.leads(to: revision) ?? (revision.base == base.rev && revision.baseHash == base.hash)) {
                    // Removed here, and what is there was not made from the
                    // removal: its device never saw it, its mark deleted from
                    // storage (plan 95). Unchanged from what was removed, the
                    // removal goes again; changed, the change wins (decided 3).
                    if CollectionSync.content(of: theirs) == base.content, let removal = removal(from: base, name: name) {
                        return try await write(removal, name: name, after: Expected(revision), &pass)
                    }
                    pass.conflicts.append(conflict(.removedHere, name: name, item: theirs, revision: revision, theirs: theirs))
                }
                await keep(theirs, name, &pass)
                pass.arrived.insert(name)
                pass.bases[name] = CollectionSync.base(of: theirs)
                return .done
            }
            if mine.content == revision.hash {
                pass.bases[name] = CollectionSync.base(of: theirs)
                return .done
            }
            if let base {
                let mineChanged = mine.content != base.hash
                let theirsChanged = revision.hash != base.hash || (base.rev.map { $0 != revision.rev } ?? false)
                if !mineChanged {
                    await keep(theirs, name, &pass)
                    pass.arrived.insert(name)
                    pass.bases[name] = CollectionSync.base(of: theirs)
                    return .done
                }
                if !theirsChanged {
                    return try await write(mine, name: name, after: Expected(revision), &pass)
                }
            }
            // Changed on both sides — or no common past: merged, field by field.
            return try await merge(mine, theirs, revision: revision, base: base, name: name, &pass)
        }
    }

    /// Both changed: what one side changed goes in (decided 2); a field both
    /// changed differently keeps storage's, and this device's waits for the
    /// person (decided 1).
    private func merge(_ mine: Item, _ theirs: Item, revision: SyncRevision, base: SyncBase?, name: String,
                       _ pass: inout Pass) async throws -> Decided {
        let theirContent = CollectionSync.content(of: theirs)
        let result = SyncMerge.merge(base: base?.content, mine: CollectionSync.content(of: mine), theirs: theirContent)
        let told = result.conflicts.filter { !CollectionSync.isBookkeeping($0.path) }
        let merged = CollectionSync.item(Item.self, from: theirs, content: result.merged, changedAt: now())
        if !told.isEmpty {
            // Named as it reads here now: storage's value where the two differ.
            pass.conflicts.append(conflict(.bothChanged, name: name, item: merged ?? theirs, revision: revision,
                                           theirs: theirs, fields: told))
        }
        if result.merged == theirContent {
            // All of this device's changes are there already, or wait for the person.
            await keep(theirs, name, &pass)
            pass.arrived.insert(name)
            pass.bases[name] = CollectionSync.base(of: theirs)
            return .done
        }
        guard let merged else { return .done }
        await keep(merged, name, &pass)
        pass.arrived.insert(name)
        return try await write(merged, name: name, after: Expected(revision), &pass)
    }

    // MARK: - Reading and writing, checked

    /// The items this device has, each as the sync writes it (plan 85 D6).
    func exported() async -> ExportedItems? {
        let items = await collection.items().filter { $0.removedAt == nil }.sorted { $0.fileName < $1.fileName }
        let files = items.map { ($0.fileName, $0.encoded()) }.filter { !$0.1.isEmpty }
        return ExportedItems(files: Dictionary(files, uniquingKeysWith: { first, _ in first }),
                             titles: items.map(collection.title(of:)))
    }

    /// Nil: not there, or not an item this build can decode. A read that
    /// failed is thrown, so nothing is written over what was not seen.
    private func read(_ name: String, _ context: StorageKindContext) async throws -> Item? {
        try await context.remote.readIfThere("\(context.folder)/\(name)").flatMap { try? Item.decode($0) }
    }

    /// The revision a decision was made from: its number and what it says.
    private struct Expected: Equatable {
        let rev: Int
        let hash: String

        init(rev: Int, hash: String) {
            self.rev = rev
            self.hash = hash
        }

        init(_ revision: SyncRevision) { self.init(rev: revision.rev, hash: revision.hash) }
    }

    /// Writes `item` as the revision after storage's `after` (nil: none
    /// there). Read just before — another device may have written since this
    /// sync looked — and read back after: only this device's write, standing,
    /// moves its base.
    private func write(_ item: Item, name: String, after expected: Expected?, _ pass: inout Pass) async throws -> Decided {
        let context = pass.context
        let data = try await context.remote.readIfThere("\(context.folder)/\(name)")
        let current = data.flatMap { try? Item.decode($0) }
        // A file this build cannot read, or a newer one's: left as it is.
        if data != nil, current.map({ $0.format > Item.format }) ?? true { return .done }
        // What the decision was made from, still there: the same revision,
        // saying the same. Another device's write of that number is not it
        // (plan 95 F2).
        guard current.map({ Expected(SyncRevision(of: $0)) }) == expected else { return .overtaken(current) }
        let storage = expected?.rev
        // What is there may hold fields this build does not know: they go back with it.
        var item = item
        if item.stored == nil, let current { item = item.keepingUnknown(of: current) }
        let previous = pass.bases[name]
        // Made from what is there; with nothing there (its file deleted),
        // from what this device had, so the others know it (plan 95).
        let rev = (storage ?? previous?.rev ?? 0) + 1
        var from = current.map { SyncRevision(of: $0).writes } ?? previous?.writes ?? [:]
        // Made from a revision a build before counted none: its entry goes
        // on with the counts, and that of the one it says it was made from
        // (plan 95 G4).
        if from.isEmpty {
            if let current, case let made = SyncRevision(of: current), made.rev > 0 {
                from[SyncRevision.uncounted(rev: made.rev, hash: current.content)] = 1
                if made.base > 0, let hash = made.baseHash { from[SyncRevision.uncounted(rev: made.base, hash: hash)] = 1 }
            } else if current == nil, let previous, let rev = previous.rev {
                from[SyncRevision.uncounted(rev: rev, hash: previous.hash)] = 1
                if let parent = previous.parent { from[SyncRevision.uncounted(rev: parent.rev, hash: parent.hash)] = 1 }
            }
        }
        var writes = from
        for (device, count) in pass.holds[name] ?? [:] { writes[device] = max(writes[device] ?? 0, count) }
        if !context.device.id.isEmpty {
            writes[context.device.id] = max(from[context.device.id] ?? 0, previous?.writesOf(context.device.id) ?? 0) + 1
        }
        let revision = SyncRevision(rev: rev, base: storage ?? previous?.rev ?? 0,
                                    baseHash: current.map(\.content) ?? previous?.hash, device: context.device.id,
                                    deviceName: context.device.name, hash: item.content, writes: writes)
        let file = CollectionSync.encoded(item, with: revision)
        guard !file.isEmpty else { return .done }  // Never nothing over a file.
        try await send(file, to: "\(context.folder)/\(name)", context)
        // The write's own stamp, listed before it is read back: a write of
        // another device after it then differs, of any size (plan 95 D9).
        let stamp = ((try? await context.remote.list(context.folder)) ?? nil)?.first { $0.name == name }?.stamp
        let back = try await read(name, context)
        // What was there before, still: the write is not to be read yet
        // (plan 44 F — it was a cached copy). Not another device's: its base
        // stays, and the next sync settles it.
        if back.map(SyncRevision.init(of:)) == current.map(SyncRevision.init(of:)) {
            pass.sent += 1
            await context.wrote(name, nil)
            return .unseen
        }
        guard let back else {
            await context.wrote(name, nil)
            return .overtaken(nil)
        }
        let written = SyncRevision(of: back)
        guard written.device == context.device.id, written.rev == revision.rev, written.hash == revision.hash else {
            await context.wrote(name, nil)
            return .overtaken(back)
        }
        await context.wrote(name, stamp)
        pass.sent += 1
        pass.bases[name] = SyncBase(rev: revision.rev, hash: revision.hash, content: CollectionSync.content(of: item),
                                    removed: item.removedAt != nil, mine: true,
                                    // What it was made from: what was there, or with nothing there, what this
                                    // device had — not an older base this device had (plan 95 G9).
                                    parent: current.map { CollectionSync.base(of: $0).asParent } ?? previous?.asParent,
                                    writes: revision.writes)
        return .done
    }

    private func send(_ data: Data, to path: String, _ context: StorageKindContext) async throws {
        try await Initiator.$current.withValue(.app) {
            try await Cause.$current.withValue(Cause(why: "the person keeps their work in VOSpace, for every device")) {
                try await context.remote.write(data, to: path)
            }
        }
    }

    /// A removal mark of what `base` said.
    private func removal(from base: SyncBase, name: String) -> Item? {
        guard let content = base.content,
              let item = CollectionSync.item(Item.self, from: nil, content: content, changedAt: now(),
                                             fileName: name) else { return nil }
        return marked(item)
    }

    private func marked(_ item: Item) -> Item {
        var removed = item
        removed.removedAt = now()
        removed.changedAt = now()
        return removed
    }

    // MARK: - The person's say

    private func conflict(_ reason: SyncConflict.Reason, name: String, item: Item, revision: SyncRevision,
                          theirs: Item, fields: [SyncMerge.Conflict] = []) -> SyncConflict {
        let what = collection.title(of: item)
        Initiator.$current.withValue(.app) {
            Cause.$current.withValue(Cause(why: CollectionSync.why(reason, device: revision.deviceName))) {
                changes.done("sync_\(id)", "\(what): \(CollectionSync.line(reason))")
            }
        }
        return SyncConflict(kind: id, key: item.key, fileName: name, title: what, reason: reason, fields: fields,
                            otherDevice: revision.deviceName, otherChangedAt: theirs.changedAt, at: now())
    }

    /// The person's choice (plan 45, F4). Both changed: this Mac's values go
    /// in as its own change, the next sync sends them; or storage's stay,
    /// already here. Removed there and kept here: removed after all, or kept.
    /// Removed here and brought back: removed again, or kept.
    func resolve(_ conflict: SyncConflict, choosing choice: SyncConflict.Choice) async {
        let current = await collection.items().first { $0.fileName == conflict.fileName }
        switch (conflict.reason, choice) {
        case (.bothChanged, _):
            guard let current else { return }
            var content = CollectionSync.content(of: current)
            var changed = false
            for field in conflict.fields {
                let here = CollectionSync.value(at: field.path[...], in: content)
                // This Mac's side is what it has when the person chooses: what
                // they typed since, or what waited (plan 95 D8 (a)). The other
                // side is storage's, as last taken here.
                var chosen = choice == .mine ? (here != field.theirs ? here : field.mine) : field.theirs
                // A whole structure typed again since: field by field, as a
                // waiting one is kept current (plan 95 D21).
                if choice == .mine, here != field.theirs, let typed = here,
                   CollectionSync.isWhole(field.mine), CollectionSync.isWhole(field.theirs) {
                    chosen = CollectionSync.carried(whole: field.mine, typed: typed, base: field.theirs)
                }
                guard chosen != here else { continue }
                CollectionSync.set(chosen, at: field.path[...], in: &content)
                changed = true
            }
            guard changed, let chosen = CollectionSync.item(Item.self, from: current, content: content, changedAt: now()) else {
                return
            }
            await collection.apply(chosen)
        case (.removedThere, .theirs), (.removedHere, .mine):
            guard let current else { return }
            await collection.remove(key: current.key)
        case (.removedThere, .mine), (.removedHere, .theirs):
            break
        }
    }

    /// A change another device made, kept here as the app's.
    func fromAnotherDevice(_ change: () async -> Void) async {
        await Initiator.$current.withValue(.app) {
            await Cause.$current.withValue(Cause(why: "a change from another device")) { await change() }
        }
    }
}
