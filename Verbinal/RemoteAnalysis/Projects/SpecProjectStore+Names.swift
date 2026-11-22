// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What names a project and finds it (plan 67): its title, one project's
/// (D6), as its file says it; its folder, as storage takes a name; the
/// projects that hold a file.
extension SpecProjectStore {
    /// The projects that hold any of `identities` (plan 67 3.5), from their
    /// files: this Mac's read here; storage's from this Mac's copy when it
    /// has one, else read there. One that cannot be read is passed over.
    func entries(holding identities: [String]) async -> [Entry] {
        let wanted = Set(identities)
        var found: [Entry] = []
        for entry in entries {
            guard let file = await file(of: entry) else { continue }
            if file.project.sources.contains(where: { wanted.contains($0.identity) }) { found.append(entry) }
        }
        return found
    }

    /// `entry`'s file: this Mac's read here; storage's from this Mac's copy
    /// when it has one, else read there. Nil when it cannot be read.
    func file(of entry: Entry) async -> SpecProjectFile? {
        var data = entry.place == .storage ? device.cached[entry.id]?.data : nil
        if data == nil { data = try? await place(entry.place).read(entry.name) }
        return data.flatMap { try? SpecProjectFile(data: $0) }
    }

    /// Why `title` cannot be a project's in `kind`, new or renamed: another
    /// project has it (plan 67 D6), the same as storage writes it, whatever
    /// its case — with one offered. `except` is the project being renamed.
    /// A project's file says its title; one that cannot be read, its folder.
    func titleTaken(_ title: String, in kind: SpecProjectPlace, except: Entry? = nil) async -> String? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let same = Self.keptName(title).lowercased()
        for there in entries where there != except {
            let theirs = await file(of: there)?.project.title ?? there.name
            guard Self.keptName(theirs).lowercased() == same else { continue }
            // The person's own date: a title is read by them (a folder's time is UTC, the same on every Mac).
            let today = Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
            let offered = "\(title) \(today)"
            return there.place == kind ? String(localized: "There is a project “\(theirs)” there already: one name, one project. Name it “\(offered)”?")
                : there.place == .mac ? String(localized: "There is a project “\(theirs)” on this Mac already: one name, one project. Name it “\(offered)”?")
                : String(localized: "There is a project “\(theirs)” in your CANFAR storage already: one name, one project. Name it “\(offered)”?")
        }
        return nil
    }

    /// `entry`'s title, as its file says it; its folder's name until the
    /// file is read, or when it cannot be.
    func title(of entry: Entry) -> String {
        if let open, open.entry == entry { return open.project.title }
        return titles[entry.id] ?? entry.name
    }

    /// The titles of the projects listed, read once each: this Mac's here,
    /// storage's from this Mac's copy when it has one.
    func readTitles() async {
        for entry in entries where titles[entry.id] == nil {
            if let title = await file(of: entry)?.project.title { titles[entry.id] = title }
        }
    }

    /// The project of `name`, in either place, as kept: one name, one
    /// project — a name like another's would read as its copy.
    func existing(named name: String) -> Entry? {
        let kept = Self.keptName(name)
        return entries.first { Self.keptName($0.name).caseInsensitiveCompare(kept) == .orderedSame }
    }

    /// A folder's time, when its name is taken: the same on every Mac (UTC).
    nonisolated static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    /// Why `name` cannot name a project; nil when it can.
    nonisolated static func problem(with name: String) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return String(localized: "Name the project") }
        if keptName(name).isEmpty { return String(localized: "A project's name needs a letter or a digit") }
        // Its folder takes the name and, when it is taken, a time: within what a folder's name may
        // hold. 300 characters failed as the file system says it (QA 79, 79-P-2).
        if name.count > maxNameLength || keptName(name).utf8.count > maxNameLength {
            return String(localized: "A project's name is at most \(maxNameLength) characters")
        }
        return nil
    }

    nonisolated static let maxNameLength = 200

    /// The name a project named `name` is kept under, here and in storage
    /// alike: its folder's, one CANFAR storage can take (`StorageName`) —
    /// "NGC 6720 North" is kept as "NGC_6720_North".
    nonisolated static func keptName(_ name: String) -> String {
        StorageName.safe(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
