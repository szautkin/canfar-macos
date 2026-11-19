// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// How a source open on a screen (Spec Viewer, Remote Analysis) is named by a key (plan 59 0.2): the one
/// rule every tool follows, so a key one tool takes, every tool takes. In
/// order, the first that finds any: its exact id; a spectrum's 0-based
/// index; the start of its id, four characters or more; its identity
/// (`vos:`, `caom:`, a path); its title or file name, without regard to
/// case. A key that names more than one is refused, naming them: two epochs
/// of one star share a title, and the first is not the one meant.
public enum SourceKey {
    public struct Candidate: Sendable, Equatable {
        public let id: UUID
        public let identity: String
        public let title: String
        public let fileName: String
        /// Its place among the spectra open; nil for an image or photometry.
        public let index: Int?
        /// What tells it from others of its title, as the list says it.
        public let detail: String

        public init(id: UUID, identity: String, title: String, fileName: String, index: Int?, detail: String = "") {
            self.id = id
            self.identity = identity
            self.title = title
            self.fileName = fileName
            self.index = index
            self.detail = detail
        }

        /// How a refusal names it: its title, what tells it apart, and its id's start.
        public var named: String {
            let told = detail.isEmpty ? title : "\(title) · \(detail)"
            return "\(told) (id \(id.uuidString.prefix(8)))"
        }
    }

    /// Why a key names no one source.
    public enum Problem: Error, Equatable, Sendable {
        case none(String)
        case ambiguous(String, [Candidate])

        /// Why, as a tool says it, of the sources open on `screen` (plan 69: Spec Viewer, Remote Analysis).
        public func english(in screen: String) -> String {
            switch self {
            case .none(let key):
                "No source “\(key)” is open in \(screen)"
            case .ambiguous(let key, let matches):
                "“\(key)” names \(matches.count) sources open in \(screen): \(matches.map(\.named).joined(separator: "; ")). Give its id"
            }
        }
    }

    /// The one source `key` names among `candidates`.
    public static func resolve(_ key: String, among candidates: [Candidate]) -> Result<Candidate, Problem> {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return .failure(.none(key)) }
        let lowered = k.lowercased()
        let rules: [(Candidate) -> Bool] = [
            { $0.id.uuidString.lowercased() == lowered },
            { candidate in Int(k).map { candidate.index == $0 } ?? false },
            { k.count >= 4 && $0.id.uuidString.lowercased().hasPrefix(lowered) },
            { $0.identity == k },
            { $0.title.caseInsensitiveCompare(k) == .orderedSame || $0.fileName.caseInsensitiveCompare(k) == .orderedSame },
        ]
        for rule in rules {
            var seen: Set<UUID> = []
            let matches = candidates.filter { rule($0) && seen.insert($0.id).inserted }
            if matches.count == 1 { return .success(matches[0]) }
            if matches.count > 1 { return .failure(.ambiguous(key, matches)) }
        }
        return .failure(.none(key))
    }
}
