// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// One promise about how the code behaves, over every input or sequence of
/// actions (plan 95): what it says, who or what decided it, and where it
/// stops. An oracle checks one law against the real code with generated
/// histories and an independent model.
public struct OracleLaw: Sendable, Equatable {
    /// Names the law in its file: two laws in one file cannot share it, two
    /// files can. A replay line names it.
    public let id: String
    /// "For every …, …": the promise, as a person reads it.
    public let statement: String
    /// Where the promise comes from: a plan's line, the manual, a doc
    /// comment, or the person's decision with its date.
    public let authority: String
    /// What it does not claim, or what is not decided yet.
    public let limits: [String]

    public init(_ id: String, _ statement: String, authority: String, limits: [String] = []) {
        self.id = id
        self.statement = statement
        self.authority = authority
        self.limits = limits
    }
}

/// The laws run so far, by file: an id two laws of one file share is
/// refused, since a replay line could not tell them apart.
final class OracleLawRegistry: @unchecked Sendable {
    static let shared = OracleLawRegistry()

    private let lock = NSLock()
    private var statements: [String: String] = [:]

    /// Nil when `law` may run from `file`; otherwise why not.
    func register(_ law: OracleLaw, file: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let key = file + "#" + law.id
        if let known = statements[key], known != law.statement {
            return "Two laws in \((file as NSString).lastPathComponent) share the id \"\(law.id)\": "
                + "\"\(known)\" and \"\(law.statement)\". A replay line could not tell them apart."
        }
        statements[key] = law.statement
        return nil
    }
}
