// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log

/// One open session's log: its entries in order, each given its token and
/// written to its file as it happens (plan 23 L2). Past its 2 MB, the
/// oldest calls, requests, tasks and app entries go first, changes and
/// decisions last, and the log says how many went.
actor SessionJournal {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "SessionLog")

    let header: SessionLogHeader
    private let store: SessionLogStore
    private let url: URL?
    private let maxBytes: Int
    private(set) var entries: [SessionLogEntry] = []
    private var nextToken = 1
    private var bytes = 0
    /// Calls under way: a request of theirs is told in the call's entry.
    private var callsInFlight: Set<UUID> = []
    private(set) var isClosed = false
    /// The file's lock while the session is open (`SessionLogStore.hold`).
    private var held: FileHandle?

    nonisolated var session: UUID { header.session }

    init(header: SessionLogHeader, store: SessionLogStore, maxBytes: Int = SessionLogRetention.maxSessionBytes) {
        self.header = header
        self.store = store
        self.maxBytes = maxBytes
        do {
            let url = try store.create(header)
            self.url = url
            held = SessionLogStore.hold(url)
        } catch {
            Self.logger.error("session log not created: \(error.localizedDescription, privacy: .public)")
            url = nil
        }
    }

    /// Continues the log kept at `url` (plan 34 S): its entries, and the
    /// tokens after theirs. Nil when it is not a log.
    init?(continuing url: URL, store: SessionLogStore, maxBytes: Int = SessionLogRetention.maxSessionBytes) {
        guard let (header, entries) = store.read(url) else { return nil }
        self.header = header
        self.store = store
        self.maxBytes = maxBytes
        self.url = url
        self.entries = entries
        nextToken = (entries.map(\.token).max() ?? 0) + 1
        bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        held = SessionLogStore.hold(url)
    }

    /// A journal let go without a close — the app quitting — lets go of
    /// its file, so the next launch closes it as abandoned.
    deinit {
        try? held?.close()
    }

    // MARK: - Recording

    /// Gives `entry` its token, keeps it, writes it; returns it as kept.
    @discardableResult
    func record(_ entry: SessionLogEntry) -> SessionLogEntry {
        guard !isClosed else { return entry }
        var entry = entry
        entry.token = nextToken
        nextToken += 1
        entries.append(entry)
        if let url {
            do {
                bytes = try store.append(entry, to: url)
            } catch {
                Self.logger.error("session log entry not written: \(error.localizedDescription, privacy: .public)")
            }
            // Not at the close: the closing entry stays the last, which says how it ended.
            if bytes > maxBytes, entry.kind != .closed { trim() }
        }
        return entry
    }

    func callBegan(_ call: UUID) { callsInFlight.insert(call) }
    func callEnded(_ call: UUID) { callsInFlight.remove(call) }
    func isInFlight(_ call: UUID?) -> Bool { call.map(callsInFlight.contains) ?? false }

    /// Records the session's end; nothing after.
    func close(_ how: SessionLogLine.Ending) {
        record(SessionLogLine.closed(how))
        isClosed = true
        try? held?.close()
        held = nil
    }

    /// Drops the oldest entries of the kinds that matter least until the
    /// log is within three quarters of its limit, then rewrites the file.
    private func trim() {
        guard let url else { return }
        let target = maxBytes * 3 / 4
        let sizes = entries.map { SessionLogStore.line(SessionLogRecord(entry: $0)).count }
        var total = SessionLogStore.line(SessionLogRecord(header: header)).count + sizes.reduce(0, +)
        var gone = [Bool](repeating: false, count: entries.count)
        for keepChanges in [true, false] {
            for index in entries.indices where total > target && !gone[index] {
                let kind = entries[index].kind
                // The session's opening, and its terms (plan 25), always stay.
                let lesser = kind != .opened && kind != .started
                    && (!keepChanges || (kind != .action && kind != .decision))
                if lesser {
                    gone[index] = true
                    total -= sizes[index]
                }
            }
        }
        var kept = zip(entries, gone).filter { !$0.1 }.map(\.0)
        let dropped = entries.count - kept.count
        guard dropped > 0 else { return }
        var note = SessionLogLine.trimmed(dropped)
        note.token = nextToken
        kept.append(note)
        do {
            // The file first: what it still holds is not forgotten here.
            bytes = try store.rewrite(url, header: header, entries: kept)
        } catch {
            Self.logger.error("session log not trimmed: \(error.localizedDescription, privacy: .public)")
            return
        }
        entries = kept
        nextToken += 1
        // Rewritten is another file: the lock moves to it.
        try? held?.close()
        held = SessionLogStore.hold(url)
    }

    // MARK: - Reading

    /// Entries after `token`; `expired` when the one right after it was
    /// dropped — the reader missed some.
    func entries(since token: Int) -> (entries: [SessionLogEntry], expired: Bool) {
        let kept = entries.filter { $0.token > token }
        let next = token + 1
        return (kept, token > 0 && next < nextToken && kept.first?.token != next)
    }
}
