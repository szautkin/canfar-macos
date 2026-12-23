// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
import OracleKit
@testable import Verbinal

// The oracle of the sync across Macs (O1): a history played.

/// Plays a history, and records what the laws read.
final class SyncWorld {
    static let folder = SyncCollectionWorld.research.folder
    /// The most rounds the quiet syncs take before the Macs are taken as
    /// never settling.
    static let quietRounds = 8

    static func key(_ item: Int) -> String { "ivo://cadc.nrc.ca/ORACLE?\(item)/oracle-\(item)" }
    static func path(_ item: Int) -> String { folder + "/" + ResearchItem.fileName(for: key(item)) }

    /// Item `item`'s file, in the history's collection.
    private func path(_ item: Int) -> String {
        switch history.world {
        case .research: Self.path(item)
        case .records: history.world.folder + "/" + SyncRecord<OracleRecord>.fileName(for: Self.key(item))
        }
    }

    private let history: SyncHistory
    private let context: OracleContext
    private let storage = OracleStorage()
    private let gate = CallGate()
    private let clock = WorldClock()
    private var macs: [OracleMac] = []
    private let directory: URL
    private var run = SyncRun()
    /// Mac → "item/field" → the pair waiting at the step before.
    private var pairsBefore: [Int: [String: (mine: JSONValue?, theirs: JSONValue?)]] = [:]
    /// Mac → item → the fields in conflict at the step before.
    private var fieldsBefore: [Int: [Int: Set<String>]] = [:]

    init(_ history: SyncHistory, context: OracleContext, directory: URL) {
        self.history = history
        self.context = context
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func play() async throws -> SyncRun {
        for index in 0..<history.macs {
            let shift = history.shift.map { $0.mac == index ? $0.seconds : 0 } ?? 0
            let now: @Sendable () -> Date = { [clock] in clock.now(shift) }
            let store: any OracleStore = switch history.world {
            case .research: ResearchStore(now: now)
            case .records: await RecordStore(now: now)
            }
            macs.append(OracleMac(index, store: store, storage: storage, gate: gate, clock: clock, shift: shift,
                                  directory: directory))
        }
        await storage.setUp(writeGap: Double(history.writeGap) / 1000, manifest: history.world.manifest)
        // Setup: Mac A has the items, and every Mac syncs once, A first.
        for item in 0..<history.items {
            var values: [SyncField: FieldValue] = [:]
            for field in SyncField.allCases {
                let value = run.model.newValue(field)
                values[field] = value
                run.model.enter(.value(field, value), item: item, mac: 0, step: 0, inHand: [])
            }
            await macs[0].store.make(item, key: Self.key(item), values, at: macs[0].now())
        }
        for mac in macs { await mac.sync.sync(.signedIn) }
        if history.from143, history.updatedAfter == 0 { await update143() }
        await checkpoint(0)
        for (index, step) in history.steps.enumerated() {
            await perform(step, number: index + 1)
            clock.tick()
            await checkpoint(index + 1)
            if history.from143, history.updatedAfter == index + 1 { await update143() }
        }
        // Quiet: nobody edits, and every Mac syncs in turn, at least twice,
        // until a round writes nothing: a write answers another (decided 3)
        // that an earlier Mac in the round sees only in the next.
        var round = 0, wrote = true
        while wrote, round < Self.quietRounds {
            let before = await storage.writes
            for (index, mac) in macs.enumerated() {
                await syncs(index)
                await mac.sync.sync(.asked)
                run.model.synced([index])
            }
            round += 1
            wrote = await storage.writes != before || round < 2
            if wrote, round >= 2 { context.reach("a third quiet round") }
        }
        run.settled = !wrote
        await checkpoint(history.steps.count + 1)
        run.deletes = await storage.deletes
        run.end = await end()
        return run
    }

    /// What 1.4.3 left, in storage and on each Mac; then each Mac starts the
    /// build that counts writes.
    private func update143() async {
        let sizes = await storage.forgetWriteCounts()
        for mac in macs {
            Self.forgetWriteCounts(in: mac.stateFile, sizes: sizes, folder: history.world.folder)
            await mac.store.forgetWriteCounts()
            mac.relaunch()
        }
        context.reach(history.updatedAfter == 0 ? "data left by 1.4.3" : "an update from 1.4.3 between steps")
    }

    /// A Mac's state as 1.4.3 kept it: its bases without write counts or
    /// earlier revisions. A stamp of the file as it was is of the file as
    /// it is; one of an older file stays as it was, as 1.4.3 kept it.
    private static func forgetWriteCounts(in file: URL, sizes: [String: (before: Int64, after: Int64)], folder: String) {
        var state = StorageSyncState.load(from: file)
        for (id, var kind) in state.kinds {
            for (key, value) in kind.memory {
                guard var base = try? JSONDecoder().decode(SyncBase.self, from: Data(value.utf8)) else {
                    XCTFail("The world: \(key) is not a base, to be made 1.4.3's")
                    continue
                }
                base.writes = nil
                base.earlier = nil
                base.parent?.writes = nil
                guard let data = try? JSONEncoder().encode(base) else {
                    XCTFail("The world: \(key) could not be written as 1.4.3's")
                    continue
                }
                kind.memory[key] = String(decoding: data, as: UTF8.self)
            }
            // Its stamps to the second, as 1.4.3 kept them (plan 95 D9).
            for (name, stamp) in kind.items {
                let size = sizes[folder + "/" + name].flatMap { $0.before == stamp.size ? $0.after : nil } ?? stamp.size
                kind.items[name] = StorageItem.Stamp(size: size, modified: stamp.modified, exact: false)
            }
            state.kinds[id] = kind
        }
        state.save(to: file)
    }

    private func item(ofFile name: String) -> Int? {
        let item = (0..<history.items).first { path($0).hasSuffix("/" + name) }
        // Skipped, its conflict would be judged by no law.
        if item == nil { XCTFail("The world: a conflict on \(name), which is no item of this history") }
        return item
    }

    // MARK: Steps

    private func perform(_ step: SyncStep, number: Int) async {
        switch step {
        case let .edit(mac, item, field):
            guard let fields = await macs[mac].store.fields(Self.key(item)) else {
                context.reach("an edit of an item the Mac does not have")
                return
            }
            // A cleared field typed in again; a note, a new one, its other fields empty.
            if fields[field]?.isCleared == true { context.reach("an edit after a clear") }
            let value = run.model.newValue(field)
            run.model.enter(.value(field, value), item: item, mac: mac, step: number,
                            inHand: inHand(field, of: fields, on: mac, item: item))
            await macs[mac].store.type(value, in: field, of: Self.key(item), at: macs[mac].now())

        case let .clear(mac, item, field):
            guard let fields = await macs[mac].store.fields(Self.key(item)) else {
                context.reach("a clear of an item the Mac does not have")
                return
            }
            // Research clears the note whole; a record, one field (D16).
            let cleared = history.world == .research ? SyncField.allCases : field.map { [$0] } ?? SyncField.allCases
            guard cleared.contains(where: { fields[$0]?.isCleared != true }) else {
                context.reach(history.world == .research ? "a clear of a note already cleared" : "a clear of a field already cleared")
                return
            }
            context.reach("a clear")
            let clear = run.model.newClear()
            for each in cleared {
                run.model.enter(.value(each, .cleared(clear)), item: item, mac: mac, step: number,
                                inHand: inHand(each, of: fields, on: mac, item: item))
            }
            await macs[mac].store.clear(cleared, of: Self.key(item), at: macs[mac].now())

        case let .remove(mac, item):
            guard let fields = await macs[mac].store.fields(Self.key(item)) else {
                context.reach("a removal of an item the Mac does not have")
                return
            }
            removal(of: item, on: mac, fields: fields, step: number)
            await macs[mac].store.drop(Self.key(item))

        case let .sync(mac):
            await syncs(mac)
            await macs[mac].sync.sync(.changed)
            run.model.synced([mac])

        case let .race(first, second, order):
            context.reach("a race")
            let overwrittenBefore = await storage.checkedWritesOverwritten
            await gate.begin([first, second], order: order)
            let one = macs[first].sync, two = macs[second].sync, gate = self.gate
            async let firstDone: Void = { await one.sync(.changed); await gate.finish(first) }()
            async let secondDone: Void = { await two.sync(.changed); await gate.finish(second) }()
            _ = await (firstDone, secondDone)
            await gate.end()
            run.model.synced([first, second])
            if await storage.checkedWritesOverwritten > overwrittenBefore { context.reach("a checked write overwritten") }

        case let .relaunch(mac):
            context.reach("a relaunch")
            macs[mac].relaunch()

        case let .choose(mac, index, mine):
            await choose(on: mac, index: index, mine: mine, step: number)

        case let .wait(milliseconds):
            await storage.advance(Double(milliseconds) / 1000)

        case let .deleteInStorage(item):
            context.reach("a file deleted in storage")
            await storage.deleteOutside(path(item))
        }
    }

    /// `mac` is about to sync: the situations that reaches.
    private func syncs(_ mac: Int) async {
        if await storage.writesOnTop(of: mac) >= 2 { context.reach("two writes on a Mac's own before it syncs") }
    }

    /// What the person has before them in `field` of an item on `mac`: what
    /// it reads, and what they typed there last.
    private func inHand(_ field: SyncField, of fields: [SyncField: FieldValue], on mac: Int, item: Int) -> Set<SyncModel.Node> {
        var inHand: Set<SyncModel.Node> = [.value(field, fields[field] ?? .asRead)]
        if let own = run.model.latest[mac]?[item]?[field] { inHand.insert(.value(field, own)) }
        return inHand
    }

    /// The person removes `item` on `mac`, with all it holds before them.
    private func removal(of item: Int, on mac: Int, fields: [SyncField: FieldValue], step: Int) {
        let inHand = SyncField.allCases.reduce(into: Set<SyncModel.Node>()) { $0.formUnion(self.inHand($1, of: fields, on: mac, item: item)) }
        run.model.enter(run.model.newRemoval(), item: item, mac: mac, step: step, inHand: inHand)
    }

    private func choose(on mac: Int, index: Int, mine: Bool, step: Int) async {
        let conflicts = await macs[mac].sync.status().conflicts.sorted { $0.id < $1.id }
        guard !conflicts.isEmpty else {
            context.reach("a choice with nothing to choose")
            return
        }
        let conflict = conflicts[index % conflicts.count]
        guard let item = item(ofFile: conflict.fileName) else { return }
        for id in SyncLawChecks.identities(of: conflict, item: item) { run.chosen.append((step, mac, id)) }
        let record = await macs[mac].store.fields(Self.key(item))
        let made = run.model.newChoice(on: mac)
        let choice = mine ? "Keep This Mac's" : "Keep the Other's"
        switch conflict.reason {
        case .bothChanged:
            context.reach(choice)
            var expected: [SyncField: FieldValue] = [:]
            for field in conflict.fields {
                if field.path == ["note"] { context.reach("a choice on the whole note") }
                for (name, shown, theirs) in SyncLawChecks.pairs(path: field.path, mine: field.mine, theirs: field.theirs) ?? [] {
                    // D8 (a): this Mac's side is what it has when the person
                    // chooses: what they typed since, or what waited.
                    let here = record.map { $0[name] ?? .asRead }
                    let now = here.flatMap { $0.holds(theirs) ? nil : $0 } ?? shown
                    if now != shown { context.reach("a choice after a newer edit") }
                    var inHand: Set<SyncModel.Node> = [.value(name, shown), .value(name, theirs), .value(name, now)]
                    if let own = run.model.latest[mac]?[item]?[name] { inHand.insert(.value(name, own)) }
                    let chosen = mine ? now : theirs
                    // A clear as read, chosen: this Mac's own, or the other's, any.
                    if chosen == .asRead, mine, let own = run.model.latest[mac]?[item]?[name], own.isCleared {
                        run.model.supersede(inHand, by: .value(name, own), item: item, choice: made)
                    } else {
                        run.model.supersede(inHand, byRead: chosen, name, item: item, choice: made)
                    }
                    expected[name] = chosen
                }
            }
            await macs[mac].sync.resolve(conflict.id, choosing: mine ? .mine : .theirs)
            let after = await macs[mac].store.fields(Self.key(item))
            for (name, value) in expected.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let observed = after.map { $0[name] ?? .asRead }
                guard observed?.holds(value) != true else { continue }
                run.choices.append(OracleViolation(
                    what: "\(choice) leaves a field at another value than the one chosen",
                    expected: "Mac \(SyncStep.name(mac)), step \(step), item \(item)'s \(name): \(value)",
                    observed: "Mac \(SyncStep.name(mac)), step \(step), item \(item)'s \(name): \(observed?.description ?? "no item")"))
            }

        case .removedThere, .removedHere:
            // Removed there: "mine" keeps it. Removed here: "mine" removes it again.
            let removes = (conflict.reason == .removedThere) != mine
            context.reach(removes ? "Remove It" : "a removal notice answered OK")
            if removes, let record {
                removal(of: item, on: mac, fields: record, step: step)
            } else if let record {
                // The person keeps the item as it is: every removal of it is answered.
                for entry in run.model.entries where entry.item == item {
                    guard case .removal = entry.node else { continue }
                    for field in SyncField.allCases {
                        run.model.supersede([entry.node], byRead: record[field] ?? .asRead, field, item: item, choice: made)
                    }
                }
            }
            await macs[mac].sync.resolve(conflict.id, choosing: mine ? .mine : .theirs)
        }
    }

    // MARK: Observing

    /// After each step: the conflicts found (S3), the removal notices
    /// shown (S4), and the situations reached.
    private func checkpoint(_ step: Int) async {
        let uncountedReads = await storage.uncountedReads
        let unknownBaseReads = await storage.unknownBaseReads
        let through143Reads = await storage.through143Reads
        await storage.forgetReads()
        for (mac, each) in macs.enumerated() {
            var pairs: [String: (mine: JSONValue?, theirs: JSONValue?)] = [:]
            var fields: [Int: Set<String>] = [:]
            for conflict in await each.sync.status().conflicts {
                guard let item = item(ofFile: conflict.fileName) else { continue }
                for id in SyncLawChecks.identities(of: conflict, item: item) { run.shown.append((step, mac, id)) }
                if conflict.reason != .bothChanged {
                    run.notices.append((step, item))
                    context.reach("a removal notice")
                }
                for field in conflict.fields {
                    let id = "\(item)/\(field.path.joined(separator: "."))"
                    pairs[id] = (field.mine, field.theirs)
                    fields[item, default: []].insert(field.field)
                    if let before = pairsBefore[mac]?[id] {
                        if before.mine == field.mine, before.theirs == field.theirs { continue }
                        if carriesForward(before, to: field, item: item) {
                            context.reach("a conflict carried forward")
                            continue
                        }
                    }
                    context.reach("a conflict")
                    // Found against what 1.4.3 wrote: 1.4.3's (D18).
                    if uncountedReads[mac]?.contains(path(item)) == true {
                        context.reach("a conflict on 1.4.3's writes")
                        continue
                    }
                    // Made from a revision this Mac never had, written back after a delete (D19).
                    if unknownBaseReads[mac]?.contains(path(item)) == true {
                        context.reach("a conflict on a base this Mac never had")
                        continue
                    }
                    // This Mac's line goes through a revision 1.4.3 wrote (D22).
                    if through143Reads[mac]?.contains(path(item)) == true {
                        context.reach("a conflict past a revision 1.4.3 wrote")
                        continue
                    }
                    if field.path == ["note"] { context.reach("a conflict on the whole note") }
                    if let found = Oracle.rejection({
                        try SyncLawChecks.conflictIsTrue(mac: mac, item: item, path: field.path, mine: field.mine,
                                                         theirs: field.theirs, model: run.model)
                    }) {
                        run.falseConflicts.append(OracleViolation(what: found.what, expected: found.expected,
                                                                  observed: "step \(step), " + found.observed))
                    }
                }
            }
            for (item, now) in fields {
                if let earlier = fieldsBefore[mac]?[item], !earlier.isEmpty, !now.isSubset(of: earlier) {
                    context.reach("a second conflict on an item")
                }
                if run.notices.contains(where: { $0.step == step && $0.item == item }) {
                    context.reach("a removal notice beside a field choice")
                }
            }
            pairsBefore[mac] = pairs
            fieldsBefore[mac] = fields
        }
    }

    /// A pair waiting before, moved on to later values of each side: the
    /// person typed again here, or the other side changed again there.
    private func carriesForward(_ before: (mine: JSONValue?, theirs: JSONValue?), to field: SyncMerge.Conflict,
                                item: Int) -> Bool {
        guard let old = SyncLawChecks.pairs(path: field.path, mine: before.mine, theirs: before.theirs),
              let new = SyncLawChecks.pairs(path: field.path, mine: field.mine, theirs: field.theirs), !new.isEmpty else { return false }
        func later(_ name: SyncField, _ old: FieldValue, _ new: FieldValue) -> Bool {
            let olds = run.model.nodes(name, old, item: item), news = run.model.nodes(name, new, item: item)
            return olds.contains { a in news.contains { run.model.isAncestorOrSelf(a, of: $0, item: item, may: true) } }
        }
        return new.allSatisfy { pair in
            old.contains { $0.field == pair.field && later(pair.field, $0.mine, pair.mine) && later(pair.field, $0.theirs, pair.theirs) }
        }
    }

    private func end() async -> SyncEnd {
        var end = SyncEnd()
        for item in 0..<history.items {
            guard let data = await storage.file(path(item)) else {
                end.storage.append(.absent)
                continue
            }
            end.storage.append(history.world.stored(data))
        }
        for mac in macs {
            var records: [[SyncField: FieldValue]?] = []
            for item in 0..<history.items { records.append(await mac.store.fields(Self.key(item))) }
            end.records.append(records)
            var waiting: [SyncEnd.Waiting] = []
            for conflict in await mac.sync.status().conflicts {
                guard let item = item(ofFile: conflict.fileName) else { continue }
                if conflict.fields.isEmpty {
                    waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: "", mine: "", theirs: ""))
                }
                for field in conflict.fields {
                    guard let pairs = SyncLawChecks.pairs(path: field.path, mine: field.mine, theirs: field.theirs) else {
                        waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: field.field,
                                             mine: String(describing: field.mine), theirs: String(describing: field.theirs)))
                        continue
                    }
                    for (name, mine, theirs) in pairs {
                        waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: "\(field.path[0]).\(name)",
                                             mine: mine.description, theirs: theirs.description))
                    }
                }
            }
            end.waiting.append(waiting.sorted())
        }
        return end
    }
}
