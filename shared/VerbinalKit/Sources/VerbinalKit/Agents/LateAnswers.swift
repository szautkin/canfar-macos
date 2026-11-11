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
/// that one instead of starting another. Failures are not kept: asked again,
/// a failed read is tried again.
final class LateAnswers: @unchecked Sendable {
    struct Key: Hashable, Sendable {
        let tool: String
        let arguments: Data

        /// The arguments in one spelling, so key order does not matter.
        init(tool: String, arguments: Data) {
            self.tool = tool
            self.arguments = (try? JSONSerialization.jsonObject(with: arguments))
                .flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys]) } ?? arguments
        }
    }

    static let keep: TimeInterval = 600

    private let lock = NSLock()
    private let now: @Sendable () -> Date
    private var kept: [Key: (result: ToolResult, at: Date)] = [:]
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

    /// Marks the call under way; false when it already was.
    func begin(_ key: Key) -> Bool {
        lock.withLock {
            guard running[key] == nil else { return false }
            running[key] = [:]
            return true
        }
    }

    /// The call ended: those waiting get its result, and an answer that
    /// came too late for its caller is kept.
    func end(_ key: Key, result: ToolResult, late: Bool) {
        let waiting: [CheckedContinuation<ToolResult?, Never>] = lock.withLock {
            let waiting = running.removeValue(forKey: key).map { Array($0.values) } ?? []
            if late, Self.keepable(result) { kept[key] = (result, now()) }
            kept = kept.filter { now().timeIntervalSince($0.value.at) <= Self.keep }
            return waiting
        }
        for continuation in waiting { continuation.resume(returning: result) }
    }

    /// The running call's result, if it ends within `seconds`; nil otherwise.
    func wait(for key: Key, upTo seconds: TimeInterval) async -> ToolResult? {
        let id = UUID()
        return await withCheckedContinuation { (continuation: CheckedContinuation<ToolResult?, Never>) in
            let added: Bool = lock.withLock {
                guard running[key] != nil else { return false }
                running[key]?[id] = continuation
                return true
            }
            guard added else {
                continuation.resume(returning: answer(for: key))
                return
            }
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                let mine: CheckedContinuation<ToolResult?, Never>? = lock.withLock { running[key]?.removeValue(forKey: id) }
                mine?.resume(returning: nil)
            }
        }
    }

    private static func keepable(_ result: ToolResult) -> Bool {
        switch result {
        case .data, .image: true
        default: false
        }
    }
}
