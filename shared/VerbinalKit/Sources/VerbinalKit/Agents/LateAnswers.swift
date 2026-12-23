// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A read's answer that came after the assistant was told to ask again
/// (plan 58 E). It was thrown away before, so the repeat started over and
/// waited its whole time again. Now it is kept for `keep` seconds, by the
/// tool and its arguments, and a repeat while the first still runs waits for
/// that one instead of starting another. Each caller has its own. Failures
/// are not kept: asked again, a failed read is tried again.
final class LateAnswers: @unchecked Sendable {
    struct Key: Hashable, Sendable {
        let tool: String
        let arguments: Data
        /// Who asked: one caller's answer is not another's.
        let caller: String

        /// The arguments in one spelling, so key order does not matter.
        init(tool: String, arguments: Data, caller: String = "") {
            self.tool = tool
            self.caller = caller
            // Arguments left out are the empty object, as the tool reads them.
            let arguments = arguments.isNullOrEmpty ? Data("{}".utf8) : arguments
            self.arguments = (try? JSONSerialization.jsonObject(with: arguments))
                .flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]) } ?? arguments
        }
    }

    static let keep: TimeInterval = 600

    private let lock = NSLock()
    private let now: @Sendable () -> Date
    private var kept: [Key: (result: ToolResult, at: Date)] = [:]
    /// Calls under way that began before `forget()`: their answers are not kept.
    private var stale: Set<Key> = []
    /// Calls under way, each with whoever waits for it.
    private var running: [Key: [UUID: CheckedContinuation<ToolResult?, Never>]] = [:]

    init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    /// The kept answer to this very call, while it is fresh.
    func answer(for key: Key) -> ToolResult? {
        lock.withLock {
            guard let entry = kept[key] else { return nil }
            guard now().timeIntervalSince(entry.at) <= Self.keep else {
                kept[key] = nil
                return nil
            }
            return entry.result
        }
    }

    /// Something changed: no answer read before it is given after it.
    func forget() {
        lock.withLock {
            kept = [:]
            stale = Set(running.keys)
        }
    }

    /// Marks the call under way; false when it already was.
    func begin(_ key: Key) -> Bool {
        lock.withLock {
            guard running[key] == nil else { return false }
            running[key] = [:]
            stale.remove(key)
            return true
        }
    }

    /// The call ended: those waiting get its result, and an answer that
    /// came too late for its caller is kept.
    func end(_ key: Key, result: ToolResult, late: Bool) {
        let waiting: [CheckedContinuation<ToolResult?, Never>] = lock.withLock {
            let waiting = running.removeValue(forKey: key).map { Array($0.values) } ?? []
            if late, stale.remove(key) == nil, Self.keepable(result) { kept[key] = (result, now()) }
            kept = kept.filter { now().timeIntervalSince($0.value.at) <= Self.keep }
            return waiting
        }
        for continuation in waiting { continuation.resume(returning: result) }
    }

    /// What a repeat learns of the call it waited for.
    enum Waited {
        case answer(ToolResult)
        /// Not ended within the wait.
        case stillRunning
        /// Ended before it could be waited for, keeping no answer: ask it anew.
        case notKept
    }

    /// The running call's result, if it ends within `seconds` and the caller still wants it.
    func wait(for key: Key, upTo seconds: TimeInterval) async -> Waited {
        let id = UUID()
        let timer = HeldTask()
        defer { timer.cancel() }
        let result: ToolResult? = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ToolResult?, Never>) in
                let added: Bool = lock.withLock {
                    // Cancelled already: its handler has run, and found nothing to release.
                    guard running[key] != nil, !Task.isCancelled else { return false }
                    running[key]?[id] = continuation
                    return true
                }
                guard added else { return continuation.resume(returning: nil) }
                timer.hold(Task {
                    do {
                        try await Task.sleep(for: .seconds(seconds))
                    } catch {
                        return
                    }
                    release(id, of: key)
                })
            }
        } onCancel: {
            release(id, of: key)
        }
        if let result { return .answer(result) }
        if let kept = answer(for: key) { return .answer(kept) }
        return lock.withLock { running[key] != nil } || Task.isCancelled ? .stillRunning : .notKept
    }

    /// Stops waiter `id` waiting, with no answer.
    private func release(_ id: UUID, of key: Key) {
        let mine = lock.withLock { running[key]?.removeValue(forKey: id) }
        mine?.resume(returning: nil)
    }

    private static func keepable(_ result: ToolResult) -> Bool {
        switch result {
        case .data, .image: true
        default: false
        }
    }
}
