// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Which failure a run had, to keep shrinking on the same one: a check's
/// name for a violation, the error's type for a throw. A smaller history
/// that fails some other way is a different finding, not a smaller one.
struct FailureSignature: Equatable {
    let kind: String
    let label: String
}

/// Makes a failing history smaller (plan 95), on its choices alone: drop
/// runs of choices, set them to zero, lower each one, then lower repeated
/// ones together, keeping every change after which the same failure
/// remains. A check's name must not hold the values it saw, or every
/// smaller history would look like another failure. A history is smaller when
/// it has fewer choices, or as many and lower ones; each kept change makes
/// it smaller, so shrinking ends. The result is small, not the smallest
/// there is. It goes the same way every time, so a replay shrinks to the
/// same history.
enum Shrinker {
    struct Result {
        let choices: [UInt64]
        /// How many times the property ran.
        let runs: Int
    }

    /// `attempt` makes a history from the choices it is given and runs it:
    /// its failure, nil when it passed. The shrinker reads which choices the
    /// history used once `attempt` is done, so no caller can report them
    /// before they are drawn. `startFlags` says which of `start` are a
    /// list's choices to go on (`Choices.flags`): they are not values, so
    /// they are not lowered with the values that happen to equal them.
    static func shrink(_ start: [UInt64], flags startFlags: Set<Int> = [], failing signature: FailureSignature,
                       budget: Int, attempt: (Choices) async -> FailureSignature?) async -> Result {
        var best = start
        var flags = startFlags
        var runs = 0

        // Runs `candidate`; keeps it when it fails the same way and is smaller.
        func accept(_ candidate: [UInt64]) async -> Bool {
            guard runs < budget, candidate != best else { return false }
            runs += 1
            let choices = Choices(replaying: candidate)
            let failure = await attempt(choices)
            guard failure == signature, isSmaller(choices.drawn, than: best) else { return false }
            best = choices.drawn
            flags = choices.flags
            return true
        }

        var improved = true
        while improved && runs < budget {
            improved = false

            // Drop runs of choices: whole steps, then parts of one. Every
            // length up to 8, since a step takes as many choices as it has
            // parts (a removal: going on, which step, which key: 3).
            for size in stride(from: 8, through: 1, by: -1) {
                var index = best.count - size
                while index >= 0 && runs < budget {
                    var candidate = best
                    candidate.removeSubrange(index..<(index + size))
                    if await accept(candidate) { improved = true }
                    index = min(index - 1, best.count - size)
                }
            }

            // Set runs of choices to zero: the simplest values. One on its
            // own is the next step's.
            for size in stride(from: 8, through: 2, by: -1) {
                var index = 0
                while index + size <= best.count && runs < budget {
                    if best[index..<(index + size)].contains(where: { $0 != 0 }) {
                        var candidate = best
                        for position in index..<(index + size) { candidate[position] = 0 }
                        if await accept(candidate) { improved = true }
                    }
                    index += 1
                }
            }

            // Lower each choice: to zero, or as low as it still fails.
            var index = 0
            while index < best.count && runs < budget {
                let value = best[index]
                if value > 0 {
                    var candidate = best
                    candidate[index] = 0
                    if await accept(candidate) {
                        improved = true
                    } else {
                        // `low` passes or fails otherwise; `high` fails the same way.
                        var low: UInt64 = 0, high = value
                        while high - low > 1 && runs < budget && index < best.count && best[index] == high {
                            let middle = low + (high - low) / 2
                            var lower = best
                            lower[index] = middle
                            if await accept(lower) {
                                improved = true
                                high = middle
                            } else {
                                low = middle
                            }
                        }
                    }
                }
                index += 1
            }

            // Lower repeated choices together: a failure that needs two
            // equal values (two Macs writing the same thing) keeps them equal.
            for value in Set(best.filter { $0 > 0 }).sorted() where runs < budget {
                let positions = best.indices.filter { best[$0] == value && !flags.contains($0) }
                guard positions.count > 1 else { continue }
                func lowered(to target: UInt64) -> [UInt64] {
                    var candidate = best
                    for position in positions where position < candidate.count { candidate[position] = target }
                    return candidate
                }
                if await accept(lowered(to: 0)) {
                    improved = true
                    continue
                }
                var low: UInt64 = 0, high = value
                // A kept history may have moved the choices.
                while high - low > 1 && runs < budget && positions.allSatisfy({ $0 < best.count && best[$0] == high }) {
                    let middle = low + (high - low) / 2
                    if await accept(lowered(to: middle)) {
                        improved = true
                        high = middle
                    } else {
                        low = middle
                    }
                }
            }
        }
        return Result(choices: best, runs: runs)
    }

    /// Fewer choices, or as many and the first that differs lower.
    static func isSmaller(_ a: [UInt64], than b: [UInt64]) -> Bool {
        a.count != b.count ? a.count < b.count : a.lexicographicallyPrecedes(b)
    }
}
