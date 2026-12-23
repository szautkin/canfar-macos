// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// One-shot claim gate: exactly one of N racers wins. Class (not actor)
/// because the losers must be able to check synchronously from any
/// executor without an await.
private final class DeadlineOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    /// True exactly once, for the first caller.
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

/// Race `work` against a wall-clock deadline WITHOUT structured joining.
///
/// `withToolTimeout` / `withApplierTimeout` use a throwing task group,
/// and `withThrowingTaskGroup` implicitly awaits ALL children before
/// unwinding — `cancelAll()` only *requests* cancellation. Work that
/// isn't cancellation-responsive (a synchronous mmap fault on a stalled
/// volume, a tight CPU render loop) therefore holds the caller past the
/// "deadline", which is exactly how the MCP serve loop wedged for
/// minutes (2026-07-21 Mac QA, F5).
///
/// This primitive resumes the caller AT the deadline regardless: the
/// work task is cancelled and orphaned — it keeps running in the
/// background until it notices cancellation (or finishes), and its
/// result is discarded. Use only where an abandoned straggler is safe
/// (the router's dispatch backstop); prefer the structured helpers when
/// the work is known to be cancellation-responsive.
///
/// With `cancelsWork: false` the work is not asked to stop — for work
/// that should finish anyway, like a large file an agent opened, where
/// the caller only needs an answer in time ("still loading").
///
/// The caller's own cancellation reaches the work too (unless
/// `cancelsWork` is false): a client that stops waiting for a call stops
/// the call (plan 25). `callerCancels` says so apart from the deadline: an
/// answer given in time while the work carries on, which the caller can
/// still stop (plan 30 L). An infinite `seconds` sets no deadline at all; a
/// negative one is a deadline already past.
public func withHardDeadline<T: Sendable>(
    seconds: TimeInterval,
    cancelsWork: Bool = true,
    callerCancels: Bool? = nil,
    onDeadline: @escaping @Sendable () -> T,
    work: @escaping @Sendable () async -> T
) async -> T {
    let once = DeadlineOnce()
    let held = HeldTask()
    let timer = HeldTask()
    return await withTaskCancellationHandler {
        await withCheckedContinuation { continuation in
            let workTask = Task {
                let value = await work()
                if once.claim() {
                    // Answered: the deadline's timer, and what it holds, go now.
                    timer.cancel()
                    continuation.resume(returning: value)
                }
            }
            held.hold(workTask)
            guard seconds.isFinite else { return }
            // Held to thirty years: more nanoseconds than can be counted would trap.
            let wait = min(max(seconds, 0), 1_000_000_000)
            timer.hold(Task {
                do {
                    try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                } catch {
                    return
                }
                if once.claim() {
                    if cancelsWork { workTask.cancel() }
                    continuation.resume(returning: onDeadline())
                }
            })
        }
    } onCancel: {
        if callerCancels ?? cancelsWork { held.cancel() }
    }
}

/// A task to cancel from elsewhere — which may come before the task exists:
/// the work's, from the caller's cancellation, or a timer, once it is not
/// needed.
final class HeldTask: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelWork: (@Sendable () -> Void)?
    private var cancelled = false

    func hold<T: Sendable>(_ task: Task<T, Never>) {
        let cancelNow = lock.withLock { () -> Bool in
            cancelWork = { task.cancel() }
            return cancelled
        }
        if cancelNow { task.cancel() }
    }

    func cancel() {
        let cancelWork = lock.withLock { () -> (@Sendable () -> Void)? in
            cancelled = true
            return self.cancelWork
        }
        cancelWork?()
    }
}
