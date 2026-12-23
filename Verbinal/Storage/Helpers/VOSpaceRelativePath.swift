// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Normalizes agent-supplied VOSpace paths to the contract the REST
/// client expects: **relative to the user's home**, no leading slash,
/// no `/home/<user>` (or `/arc/home/<user>`) prefix.
///
/// Agents paste paths from `list_vospace_path`, container mounts
/// (`/arc/home/me/…`), and absolute home URIs interchangeably.
/// Prepending `username/` on an already-absolute home path double-nests
/// (`/home/me/home/me/…`) and 404s — the 2026-08-28 QA finding on
/// `get_vospace_node`.
enum VOSpaceRelativePath {
    enum Error: Swift.Error, Equatable {
        case traversal
    }

    /// Strip home prefixes and `..` segments. Empty string is the
    /// user's VOSpace root.
    static func normalize(_ path: String, username: String) throws -> String {
        var trimmed = String(path.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "/" })
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if !user.isEmpty, let inHome = dropping(["home/\(user)", "arc/home/\(user)"], from: trimmed) {
            trimmed = inHome
        }
        let parts = trimmed.split(separator: "/").map(String.init).filter { $0 != "." }
        guard !parts.contains("..") else {
            throw Error.traversal
        }
        return parts.joined(separator: "/")
    }

    /// `path` without the one of `roots` it starts with, case-insensitively and
    /// by whole names (`home/user` is no prefix of `home/user2`); nil when it
    /// starts with none.
    static func dropping(_ roots: [String], from path: String) -> String? {
        for root in roots {
            guard let found = path.range(of: root, options: [.anchored, .caseInsensitive]) else { continue }
            let rest = path[found.upperBound...]
            if rest.isEmpty || rest.hasPrefix("/") { return String(rest.drop { $0 == "/" }) }
        }
        return nil
    }
}
