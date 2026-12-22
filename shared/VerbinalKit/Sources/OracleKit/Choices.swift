// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// SplitMix64 (Steele, Lea and Flood, 2014): small, fast, and the same
/// numbers on every machine and every Swift, so a seed printed on CI gives
/// the same history here.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    public private(set) var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// A value in 0..<bound, without the bias of a plain remainder.
    mutating func next(below bound: UInt64) -> UInt64 {
        precondition(bound > 0, "an empty range has no value")
        // The values below `threshold` would make the low results likelier.
        let threshold = (0 &- bound) % bound
        while true {
            let value = next()
            if value >= threshold { return value % bound }
        }
    }
}

/// Where a generator's choices come from (plan 95): drawn from a seed and
/// recorded, or a recorded list replayed. Every value is a number below a
/// bound, and a smaller number is a simpler case, so the shrinker works on
/// the numbers alone and any generator shrinks without a shrinker of its
/// own. A replayed list that runs out gives zeros: the simplest choices.
public final class Choices {
    private var random: SplitMix64?
    private let prefix: [UInt64]
    /// Every choice made so far, in order.
    public private(set) var drawn: [UInt64] = []
    /// Where in `drawn` a list chose to go on or stop.
    private(set) var flags: Set<Int> = []

    /// Choices drawn from `seed`.
    public init(seed: UInt64) {
        random = SplitMix64(seed: seed)
        prefix = []
    }

    /// Choices replayed from `prefix`, then zeros.
    public init(replaying prefix: [UInt64]) {
        random = nil
        self.prefix = prefix
    }

    /// A value in 0..<bound; 0 is the simplest.
    public func draw(below bound: UInt64) -> UInt64 {
        precondition(bound > 0, "an empty range has no value")
        let value: UInt64
        if random != nil {
            value = random!.next(below: bound)
        } else if drawn.count < prefix.count {
            value = prefix[drawn.count] % bound
        } else {
            value = 0
        }
        drawn.append(value)
        return value
    }

    /// Whether a list goes on: it stops `stop` times in `bound`. Recorded as
    /// 0 to stop and 1 to go on, so the shrinker has one smaller value to
    /// try and does not search the whole bound for the same list.
    func goesOn(stopping stop: UInt64, in bound: UInt64) -> Bool {
        let goes: Bool
        if random != nil {
            goes = random!.next(below: bound) >= stop
        } else {
            goes = drawn.count < prefix.count && prefix[drawn.count] > 0
        }
        flags.insert(drawn.count)
        drawn.append(goes ? 1 : 0)
        return goes
    }
}

/// FNV-1a, 64 bits: a law's fixed seed from its id, the same in every
/// process (Swift's `hashValue` changes with each launch).
func fnv1a64(_ text: String) -> UInt64 {
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in text.utf8 {
        hash ^= UInt64(byte)
        hash = hash &* 0x0000_0100_0000_01B3
    }
    return hash
}
