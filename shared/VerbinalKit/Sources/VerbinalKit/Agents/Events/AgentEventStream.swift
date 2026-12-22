// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (EventsStreamOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore

/// One thing that happened, as an assistant is told it (plan 96): a name from the catalogue, when,
/// and data of ids, states and numbers — never words a service or another person wrote (E5).
public struct EventOccurrence: Sendable, Equatable {
    public let token: UInt64
    public let name: String
    public let timestamp: Date
    public let data: [String: JSONValue]
    /// The assistant session whose work it was; nil for the person's and the app's own.
    public let session: UUID?

    public init(token: UInt64, name: String, timestamp: Date, data: [String: JSONValue], session: UUID?) {
        self.token = token
        self.name = name
        self.timestamp = timestamp
        self.data = data
        self.session = session
    }

    /// When it happened, as the extension writes it: ISO 8601, to the millisecond.
    public var timestampText: String { timestamp.formatted(Self.written) }

    private static let written = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
}

/// One read of the stream (the Events extension's poll answer).
public struct EventPage: Sendable, Equatable {
    public let events: [EventOccurrence]
    /// Where the next read starts: after the last event this one looked at.
    public let cursor: String
    /// Where this read started: the cursor it was given, or, past a gap, the first position kept.
    public let start: String
    /// Events may have been skipped: the cursor was from another launch of Verbinal, or older than
    /// what the stream keeps. Reading on from the new cursor is safe.
    public let truncated: Bool
    /// More events match beyond this page: read again at once.
    public let hasMore: Bool
}

/// Everything that happens in the app, as assistants are told it (plan 96 tier 1): one stream, in
/// order, the newest `capacity` kept. A cursor is `<launch>.<token>`: a position in this launch's
/// stream. A reader goes on from the cursor it was given and gets each matching event once, in order;
/// when it cannot — a cursor from another launch, or older than what is kept — it is told
/// `truncated`, and goes on from the oldest event kept.
public actor AgentEventStream {
    public nonisolated let launch: String
    public nonisolated let capacity: Int
    /// A slice, so dropping the oldest moves nothing. Its tokens are one after another.
    private var buffer: ArraySlice<EventOccurrence> = []
    private var next: UInt64 = 1
    private var waiters: [UUID: Waiter] = [:]

    /// A reader waiting for its first match, woken with the position up to which nothing it asks for
    /// came: the event that woke it is next.
    private struct Waiter {
        let matches: @Sendable (EventOccurrence) -> Bool
        let wake: CheckedContinuation<UInt64, Never>
    }

    /// It keeps the newest `capacity` events, and at least one.
    public init(capacity: Int = 5_000, launch: String = AgentEventStream.newLaunch()) {
        self.capacity = max(1, capacity)
        self.launch = launch
    }

    /// A launch's name: 8 hex digits, another each time Verbinal starts.
    public static func newLaunch() -> String {
        String(format: "%08x", UInt32.random(in: .min ... .max))
    }

    /// The last event's token; 0 before any.
    public var head: UInt64 { next - 1 }

    /// Readers waiting for an event now.
    public var waitingReaders: Int { waiters.count }

    public nonisolated func cursor(at token: UInt64) -> String { "\(launch).\(token)" }

    /// The event's id: the cursor just after it.
    public nonisolated func eventID(_ occurrence: EventOccurrence) -> String { cursor(at: occurrence.token) }

    @discardableResult
    public func append(_ name: String, _ data: [String: JSONValue], session: UUID?, at timestamp: Date = Date()) -> UInt64 {
        let occurrence = EventOccurrence(token: next, name: name, timestamp: timestamp, data: data, session: session)
        next += 1
        buffer.append(occurrence)
        if buffer.count > capacity { buffer.removeFirst() }
        for (id, waiter) in waiters where waiter.matches(occurrence) {
            waiters[id] = nil
            waiter.wake.resume(returning: occurrence.token - 1)
        }
        return occurrence.token
    }

    /// The events after `cursor` that match, at most `limit`. No cursor reads from the oldest event kept.
    /// One that matches but is older than `floor` is skipped, and the page says so (`truncated`).
    public func read(after cursor: String?, limit: Int, notBefore floor: Date? = nil,
                     matching: (EventOccurrence) -> Bool) -> EventPage {
        let oldest = (buffer.first?.token ?? next) - 1
        var start = oldest
        var truncated = false
        if let cursor {
            if let token = token(of: cursor), token <= head {
                start = max(token, oldest)
                truncated = token < oldest
            } else {
                truncated = true
            }
        }
        var events: [EventOccurrence] = []
        var last = start
        var hasMore = false
        for occurrence in buffer.dropFirst(Int(start - oldest)) {
            if matching(occurrence) {
                if let floor, occurrence.timestamp < floor {
                    truncated = true
                } else if events.count == max(1, limit) {
                    hasMore = true
                    break
                } else {
                    events.append(occurrence)
                }
            }
            last = occurrence.token
        }
        return EventPage(events: events, cursor: self.cursor(at: last), start: self.cursor(at: start),
                         truncated: truncated, hasMore: hasMore)
    }

    /// As `read`; when nothing matches yet, waits up to `seconds` for an event that does. What came
    /// while it waited that it does not ask for is no gap: it reads on from the event that woke it, or,
    /// its time up, from the newest.
    public func read(after cursor: String?, limit: Int, waiting seconds: Double, notBefore floor: Date? = nil,
                     matching: @escaping @Sendable (EventOccurrence) -> Bool) async -> EventPage {
        let first = read(after: cursor, limit: limit, notBefore: floor, matching: matching)
        guard first.events.isEmpty, seconds > 0 else { return first }
        let id = UUID()
        let deadline = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            await self?.wake(id)
        }
        let quiet = await withTaskCancellationHandler {
            await withCheckedContinuation { (wake: CheckedContinuation<UInt64, Never>) in
                if Task.isCancelled { return wake.resume(returning: head) }
                waiters[id] = Waiter(matches: matching, wake: wake)
            }
        } onCancel: {
            Task { await self.wake(id) }
        }
        deadline.cancel()
        let then = read(after: self.cursor(at: quiet), limit: limit, notBefore: floor, matching: matching)
        // Events it asks for may have left the stream while it woke: then it starts at the oldest kept.
        return EventPage(events: then.events, cursor: then.cursor, start: then.truncated ? then.start : first.start,
                         truncated: first.truncated || then.truncated, hasMore: then.hasMore)
    }

    /// The wait is over, with nothing it asks for come: up to the newest event.
    private func wake(_ id: UUID) {
        waiters.removeValue(forKey: id)?.wake.resume(returning: head)
    }

    /// The token in a cursor of this launch; nil for another launch's, or no cursor.
    private func token(of cursor: String) -> UInt64? {
        let parts = cursor.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0] == Substring(launch) else { return nil }
        return UInt64(parts[1])
    }
}
