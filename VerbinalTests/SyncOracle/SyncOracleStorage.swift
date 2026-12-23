// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
@testable import Verbinal

// The oracle of the sync across Macs (O1): the clock, the storage, and the order of its calls.

// MARK: - The world the histories play in

/// Every Mac's clock: the history's time, moved for one Mac by S5.
final class WorldClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time = Date(timeIntervalSince1970: 1_800_000_000)

    func tick() { lock.withLock { time = time.addingTimeInterval(7) } }

    func now(_ shift: TimeInterval) -> Date { lock.withLock { time.addingTimeInterval(shift) } }
}

/// The storage the Macs share, dated to the millisecond as VOSpace dates
/// it. It notes what the laws and reaches need: deletes, and a write over
/// another Mac's write that Mac had already read back.
actor OracleStorage {
    private struct File {
        var data: Data
        var modified: Date
        var writer: Int?
        var readBack = false
    }

    private var files: [String: File] = [:]
    private var folders: Set<String> = []
    private var clock = Date(timeIntervalSince1970: 1_800_000_000.637)
    private var writeGap: TimeInterval = 1.001
    private(set) var deletes: [String] = []
    private(set) var checkedWritesOverwritten = 0
    /// How many writes the Macs made.
    private(set) var writes = 0
    /// Each file's writers, in order, since it was last deleted.
    private var writers: [String: [Int]] = [:]
    /// Each file's revisions ("rev:hash"): what each was made from, and
    /// whether it was written where the file had been deleted (D19).
    private var revisions: [String: [String: (madeFrom: String?, writtenBack: Bool)]] = [:]
    /// The paths deleted outside Verbinal.
    private var deletedOutside: Set<String> = []
    /// Mac → the revisions it read or wrote.
    private var had: [Int: Set<String>] = [:]
    /// Mac → file → the revision it read or wrote last.
    private var latest: [Int: [String: String]] = [:]
    /// Mac → the revisions it wrote.
    private var wrote: [Int: Set<String>] = [:]
    /// Each file's revisions 1.4.3 wrote: every one before the update (D22).
    private var by143: [String: Set<String>] = [:]

    /// The most writes of other Macs on top of one of `mac`'s own, in any file.
    func writesOnTop(of mac: Int) -> Int {
        writers.values.map { list in list.lastIndex(of: mac).map { list.count - 1 - $0 } ?? 0 }.max() ?? 0
    }

    func setUp(writeGap: TimeInterval, manifest: Data) {
        self.writeGap = writeGap
        put(StorageManifest.path, manifest, by: nil)
    }

    func advance(_ seconds: TimeInterval) { clock = clock.addingTimeInterval(seconds) }

    func file(_ path: String) -> Data? { files[path]?.data }

    /// Every item's file as 1.4.3 wrote it, without write counts (plan 95
    /// tier 2): its date stays, its size changes. → Each one's size before
    /// and after.
    func forgetWriteCounts() -> [String: (before: Int64, after: Int64)] {
        var sizes: [String: (before: Int64, after: Int64)] = [:]
        for (path, made) in revisions { by143[path, default: []].formUnion(made.keys) }
        for (path, file) in files where path != StorageManifest.path {
            guard case .object(var object)? = try? JSONDecoder().decode(JSONValue.self, from: file.data) else {
                XCTFail("The world: \(path) is not an item's file, to be made 1.4.3's")
                continue
            }
            object["writes"] = nil
            guard let data = try? SyncCoding.encoder(pretty: true).encode(JSONValue.object(object)) else {
                XCTFail("The world: \(path) could not be written as 1.4.3's")
                continue
            }
            files[path]?.data = data
            sizes[path] = (Int64(file.data.count), Int64(data.count))
        }
        return sizes
    }

    func deleteOutside(_ path: String) {
        files.removeValue(forKey: path)
        writers[path] = nil
        deletedOutside.insert(path)
    }

    /// A revision's name and what it was made from, as its file says.
    private static func revision(_ data: Data) -> (name: String, madeFrom: String?, marks: Set<String>)? {
        guard case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .int(let rev)? = object["rev"], case .string(let hash)? = object["hash"] else { return nil }
        var madeFrom: String?
        if case .int(let base)? = object["base"], base > 0, case .string(let baseHash)? = object["baseHash"] {
            madeFrom = "\(base):\(baseHash)"
        }
        var marks: Set<String> = []
        if case .object(let writes)? = object["writes"] { marks = Set(writes.keys.filter { $0.hasPrefix("~") }) }
        return ("\(rev):\(hash)", madeFrom, marks)
    }

    /// The mark a write made from revision `name`, which counted no writes,
    /// carries of it.
    private static func mark(_ name: String) -> String {
        let parts = name.split(separator: ":", maxSplits: 1)
        return "~\(parts[0]).\(parts.count > 1 ? parts[1].prefix(16) : "")"
    }

    /// Whether `name`, read by `mac`, was made from a file written back
    /// after a delete, from a revision `mac` never had, with nothing between
    /// it had either (D19).
    private func madeFromOneNeverHad(_ name: String, path: String, by mac: Int) -> Bool {
        var current: String? = name, seen: Set<String> = []
        while let each = current, seen.insert(each).inserted {
            if had[mac]?.contains(each) == true { return false }
            guard let revision = revisions[path]?[each] else { return false }
            if revision.writtenBack {
                guard let from = revision.madeFrom else { return false }
                return had[mac]?.contains(from) != true
            }
            current = revision.madeFrom
        }
        return false
    }

    private func put(_ path: String, _ data: Data, by mac: Int?) {
        let modified = Date(timeIntervalSince1970: (clock.timeIntervalSince1970 * 1000).rounded() / 1000)
        clock = clock.addingTimeInterval(writeGap)
        if let mac, let before = files[path], let writer = before.writer, writer != mac, before.readBack {
            checkedWritesOverwritten += 1
        }
        if let revision = Self.revision(data) {
            let writtenBack = files[path] == nil && deletedOutside.contains(path)
            revisions[path, default: [:]][revision.name] = (revision.madeFrom, writtenBack)
            if let mac {
                had[mac, default: []].insert(revision.name)
                wrote[mac, default: []].insert(revision.name)
                latest[mac, default: [:]][path] = revision.name
            }
        }
        files[path] = File(data: data, modified: modified, writer: mac)
        if let mac {
            writers[path, default: []].append(mac)
            writes += 1
        }
        var parent = (path as NSString).deletingLastPathComponent
        while !parent.isEmpty {
            folders.insert(parent)
            parent = (parent as NSString).deletingLastPathComponent
        }
    }

    func list(_ folder: String) -> [StorageItem]? {
        guard folders.contains(folder) else { return nil }
        let prefix = folder + "/"
        var items: [StorageItem] = []
        for (path, file) in files where path.hasPrefix(prefix) && !path.dropFirst(prefix.count).contains("/") {
            items.append(StorageItem(name: String(path.dropFirst(prefix.count)), size: Int64(file.data.count),
                                     modified: file.modified, isFolder: false))
        }
        for sub in folders where sub.hasPrefix(prefix) && !sub.dropFirst(prefix.count).contains("/") {
            items.append(StorageItem(name: String(sub.dropFirst(prefix.count)), size: nil, modified: nil, isFolder: true))
        }
        return items.sorted { $0.name < $1.name }
    }

    func read(_ path: String, by mac: Int) throws -> Data {
        guard var file = files[path] else { throw URLError(.fileDoesNotExist) }
        if file.writer == mac {
            file.readBack = true
            files[path] = file
        }
        if Self.isUncounted(file.data) { uncountedReads[mac, default: []].insert(path) }
        if let revision = Self.revision(file.data) {
            if madeFromOneNeverHad(revision.name, path: path, by: mac) { unknownBaseReads[mac, default: []].insert(path) }
            if lineGoesThrough143(to: revision, path: path, by: mac) { through143Reads[mac, default: []].insert(path) }
            had[mac, default: []].insert(revision.name)
            latest[mac, default: [:]][path] = revision.name
        }
        return file.data
    }

    /// Mac → the files it read as 1.4.3 wrote them, since the last
    /// checkpoint (plan 95 D18).
    private(set) var uncountedReads: [Int: Set<String>] = [:]
    /// Mac → the files it read that were made from a revision it never had,
    /// written back after a delete, since the last checkpoint (D19).
    private(set) var unknownBaseReads: [Int: Set<String>] = [:]
    /// Mac → the files it read where its own line, back to what both were
    /// made from, goes through a revision 1.4.3 wrote (D22).
    private(set) var through143Reads: [Int: Set<String>] = [:]

    func forgetReads() {
        uncountedReads = [:]
        unknownBaseReads = [:]
        through143Reads = [:]
    }

    /// Whether `mac`'s line on `path`, from what it read or wrote last back
    /// to a revision `read` was made from, passes a revision 1.4.3 wrote; or
    /// ends at this Mac's own 1.4.3 write, which `read` names nowhere.
    private func lineGoesThrough143(to read: (name: String, madeFrom: String?, marks: Set<String>), path: String,
                                    by mac: Int) -> Bool {
        var ancestors: Set<String> = []
        var next: String? = read.name
        while let each = next, ancestors.insert(each).inserted { next = revisions[path]?[each]?.madeFrom }
        var passed = false, seen: Set<String> = []
        next = latest[mac]?[path]
        while let each = next, seen.insert(each).inserted {
            if ancestors.contains(each) {
                if passed { return true }
                // The line's end: this Mac's own write 1.4.3 made, never named by what was read (D22).
                return each != read.name && by143[path]?.contains(each) == true && wrote[mac]?.contains(each) == true
                    && read.madeFrom != each && !read.marks.contains(Self.mark(each))
            }
            if by143[path]?.contains(each) == true { passed = true }
            next = revisions[path]?[each]?.madeFrom
        }
        return false
    }

    /// A revision without write counts: 1.4.3's.
    static func isUncounted(_ data: Data) -> Bool {
        guard case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: data), object["rev"] != nil
        else { return false }
        if case .object(let writes)? = object["writes"], !writes.isEmpty { return false }
        return true
    }

    func write(_ data: Data, to path: String, by mac: Int) { put(path, data, by: mac) }

    func delete(_ path: String) {
        deletes.append(path)
        for key in files.keys where key == path || key.hasPrefix(path + "/") {
            files.removeValue(forKey: key)
            writers[key] = nil
        }
    }
}

/// The order of two racing Macs' storage calls: each call waits for its
/// turn, and holds it until it returns, so a history replays the same.
actor CallGate {
    private var racing: [Int] = []
    private var order: [Int] = []
    private var finished: Set<Int> = []
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]

    func begin(_ macs: [Int], order: [Int]) {
        racing = macs
        self.order = order
        finished = []
    }

    func end() {
        racing = []
        order = []
    }

    /// Whose call goes now: the order's next Mac still syncing, then the
    /// first still syncing.
    private var turn: Int? {
        while let next = order.first, finished.contains(racing[next]) { order.removeFirst() }
        if let next = order.first { return racing[next] }
        return racing.first { !finished.contains($0) }
    }

    func enter(_ mac: Int) async {
        guard racing.contains(mac), turn != mac else { return }
        // A second wait would take the first one's place, and the first would never go on.
        guard waiting[mac] == nil else { return XCTFail("The world: two storage calls of Mac \(mac) at once; the gate holds one") }
        await withCheckedContinuation { waiting[mac] = $0 }
    }

    func leave(_ mac: Int) {
        guard racing.contains(mac) else { return }
        if let next = order.first, racing[next] == mac { order.removeFirst() }
        wake()
    }

    func finish(_ mac: Int) {
        finished.insert(mac)
        wake()
    }

    private func wake() {
        if let now = turn, let waiter = waiting.removeValue(forKey: now) { waiter.resume() }
    }
}

/// One Mac's way to storage: through the gate.
struct GatedRemote: StorageRemote {
    let storage: OracleStorage
    let gate: CallGate
    let mac: Int

    private func call<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        await gate.enter(mac)
        do {
            let value = try await body()
            await gate.leave(mac)
            return value
        } catch {
            await gate.leave(mac)
            throw error
        }
    }

    func list(_ folder: String) async throws -> [StorageItem]? { try await call { await storage.list(folder) } }
    func read(_ path: String) async throws -> Data { try await call { try await storage.read(path, by: mac) } }
    func write(_ data: Data, to path: String) async throws { try await call { await storage.write(data, to: path, by: mac) } }
    func isPublic(_ folder: String) async throws -> Bool { try await call { false } }
    func hasHome() async throws -> Bool { try await call { true } }
    func delete(_ path: String) async throws { try await call { await storage.delete(path) } }
}
