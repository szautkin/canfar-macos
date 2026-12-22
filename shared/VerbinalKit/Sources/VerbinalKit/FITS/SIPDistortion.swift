// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O5 (NumbersOracleTests, SearchPairOracleTests): read docs/oracles.md before changing it.

import Foundation

/// Simple Imaging Polynomial distortion (Shupe et al. 2005), as HST's
/// calibrated frames and many ground-based pipelines write it: `-SIP` on
/// CTYPE plus `A_p_q` / `B_p_q` (and optionally `AP_p_q` / `BP_p_q`).
///
/// Offsets are pixels from the reference pixel (`u = x − CRPIX1`). The
/// forward polynomials are the definition; the inverse is solved against
/// them (Newton), starting from `AP`/`BP` when the header gives them — the
/// same answer astropy's `all_world2pix` gives, not only the approximation
/// `AP`/`BP` encode. Without SIP a WFC3 corner lands several pixels off.
public struct SIPDistortion: Sendable, Equatable {

    /// One term `c · u^p · v^q`.
    public struct Term: Sendable, Equatable {
        public let p: Int
        public let q: Int
        public let coefficient: Double
    }

    public let a: [Term]
    public let b: [Term]
    /// Inverse approximation, when the header has one.
    public let ap: [Term]
    public let bp: [Term]

    public init(a: [Term], b: [Term], ap: [Term] = [], bp: [Term] = []) {
        self.a = a
        self.b = b
        self.ap = ap
        self.bp = bp
    }

    /// Reads SIP from a header whose CTYPE1 ends in `-SIP` and that has
    /// `A_ORDER`/`B_ORDER`; nil otherwise (or when every term is zero).
    public static func from(header: FITSHeader) -> SIPDistortion? {
        let ctype = (header.string("CTYPE1") ?? "").uppercased()
        guard ctype.hasSuffix("-SIP"), header.contains("A_ORDER"), header.contains("B_ORDER") else {
            return nil
        }
        let a = terms("A", order: header.int("A_ORDER"), header)
        let b = terms("B", order: header.int("B_ORDER"), header)
        guard !a.isEmpty || !b.isEmpty else { return nil }
        return SIPDistortion(
            a: a, b: b,
            ap: terms("AP", order: header.int("AP_ORDER"), header),
            bp: terms("BP", order: header.int("BP_ORDER"), header))
    }

    // MARK: - Transform

    /// Distorted offsets → the offsets the linear WCS takes:
    /// `(u + f(u, v), v + g(u, v))`.
    public func correct(u: Double, v: Double) -> (u: Double, v: Double) {
        (u + Self.evaluate(a, u, v).value, v + Self.evaluate(b, u, v).value)
    }

    /// Inverse of ``correct(u:v:)``: the pixel offsets that correct to
    /// `(U, V)`, to 1e-9 px; nil where the iteration finds none, far off
    /// the detector the polynomials were fitted on.
    public func distortedOffsets(U: Double, V: Double) -> (u: Double, v: Double)? {
        var u = U + Self.evaluate(ap, U, V).value
        var v = V + Self.evaluate(bp, U, V).value
        for _ in 0..<50 {
            let f = Self.evaluate(a, u, v), g = Self.evaluate(b, u, v)
            let (ru, rv) = (u + f.value - U, v + g.value - V)
            // Jacobian of (u + f, v + g).
            let j11 = 1 + f.alongU
            let j12 = f.alongV
            let j21 = g.alongU
            let j22 = 1 + g.alongV
            let det = j11 * j22 - j12 * j21
            guard det.isFinite, abs(det) > 1e-12 else { break }
            let du = (j22 * ru - j12 * rv) / det
            let dv = (j11 * rv - j21 * ru) / det
            u -= du
            v -= dv
            if abs(du) < 1e-10, abs(dv) < 1e-10 { break }
        }
        let (cu, cv) = correct(u: u, v: v)
        guard abs(cu - U) <= 1e-6, abs(cv - V) <= 1e-6 else { return nil }
        return (u, v)
    }

    // MARK: - Internals

    /// The highest order a card's keyword has room to name; the standard stops at 9.
    private static let maxOrder = 99

    private static func terms(_ prefix: String, order: Int, _ header: FITSHeader) -> [Term] {
        guard order > 0 else { return [] }
        let order = min(order, maxOrder)
        var out: [Term] = []
        for p in 0...order {
            for q in 0...(order - p) {
                let key = "\(prefix)_\(p)_\(q)"
                guard header.contains(key) else { continue }
                let c = header.double(key)
                if c.isFinite, c != 0 { out.append(Term(p: p, q: q, coefficient: c)) }
            }
        }
        return out
    }

    /// The polynomial and its two derivatives at (u, v), in one pass.
    private static func evaluate(_ terms: [Term], _ u: Double, _ v: Double) -> (value: Double, alongU: Double, alongV: Double) {
        var value = 0.0, alongU = 0.0, alongV = 0.0
        for t in terms {
            // One power short of each, for the derivative; multiplied out, not `pow`.
            var u1 = 1.0, v1 = 1.0
            for _ in 1..<max(1, t.p) { u1 *= u }
            for _ in 1..<max(1, t.q) { v1 *= v }
            let up = t.p > 0 ? u1 * u : 1
            let vq = t.q > 0 ? v1 * v : 1
            value += t.coefficient * up * vq
            if t.p > 0 { alongU += t.coefficient * Double(t.p) * u1 * vq }
            if t.q > 0 { alongV += t.coefficient * Double(t.q) * up * v1 }
        }
        return (value, alongU, alongV)
    }
}
