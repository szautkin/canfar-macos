// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Several listeners of one value, each an `AsyncStream`. A lock rather than
/// the coordinator's actor: a listener is in, or out, the moment it asks —
/// registering by a task could run after its removal, and stay for good.
final class DiscoveryBroadcast<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var listeners: [UUID: AsyncStream<Element>.Continuation] = [:]
    /// What a new listener hears first; nil to hear only what comes next.
    private var current: Element?

    init(current: Element? = nil) {
        self.current = current
    }

    var listenerCount: Int { lock.withLock { listeners.count } }

    func stream(bufferingPolicy: AsyncStream<Element>.Continuation.BufferingPolicy = .unbounded) -> AsyncStream<Element> {
        AsyncStream(bufferingPolicy: bufferingPolicy) { continuation in
            let id = UUID()
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.withLock { self.listeners[id] = nil }
            }
            lock.withLock {
                listeners[id] = continuation
                if let current { continuation.yield(current) }
            }
        }
    }

    func send(_ value: Element) {
        lock.withLock {
            if current != nil { current = value }
            for continuation in listeners.values { continuation.yield(value) }
        }
    }

    deinit {
        for continuation in listeners.values { continuation.finish() }
    }
}
