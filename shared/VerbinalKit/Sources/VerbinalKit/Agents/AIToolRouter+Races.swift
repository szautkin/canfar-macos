// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Lock-guarded flag set from the deadline racer (off-actor) and read
/// back by the router.
final class DeadlineFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func set() {
        lock.lock()
        flag = true
        lock.unlock()
    }
    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

/// How an auto-apply raced its call's deadline.
enum AutoApplyRace: Sendable {
    case applied(Data?)
    case failed(String)
    /// The argument named and why: the applier's refusal.
    case refused(String)
    case stillApplying
}

/// A call carrying on past its answer: what shows it, told when it ends —
/// whichever of the two comes first (plan 30 L).
final class CarriedOn: @unchecked Sendable {
    private let lock = NSLock()
    private var finish: (@Sendable (String?) async -> Void)?
    /// How it ended: `.some(nil)` succeeded, `.some(why)` failed.
    private var ended: String??

    func begin(_ finish: @escaping @Sendable (String?) async -> Void) async {
        let already: String?? = lock.withLock {
            self.finish = finish
            return ended
        }
        if let already { await finish(already) }
    }

    /// Ended: nil when it succeeded, else why it failed.
    func end(failure: String?) async {
        let finish: (@Sendable (String?) async -> Void)? = lock.withLock {
            ended = .some(failure)
            return self.finish
        }
        await finish?(failure)
    }
}
