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
        let listed = entries
        let files = await files(of: listed)
        return listed.filter { files[$0.id]?.project.sources.contains { wanted.contains($0.identity) } == true }
    }

    /// `entry`'s file: the open one as it is now; this Mac's read here;
    /// storage's from this Mac's copy when it has one, else read there. Nil
    /// when it cannot be read.
    func file(of entry: Entry) async -> SpecProjectFile? {
        if let open, open.entry == entry { return SpecProjectFile(project: open.project, rev: open.rev, device: device.device) }
        var data = entry.place == .storage ? device.cached[entry.id]?.data : nil
        if data == nil { data = try? await place(entry.place).read(entry.name) }
        return data.flatMap { try? SpecProjectFile(data: $0) }
    }

    /// The files of `entries`, by id, a few read at a time: each one in
    /// storage with no copy here is a round trip.
    private func files(of entries: [Entry]) async -> [String: SpecProjectFile] {
        await withTaskGroup(of: (String, SpecProjectFile?).self) { group in
            var found: [String: SpecProjectFile] = [:]
            var rest = entries[...]
            func next() {
                guard let entry = rest.popFirst() else { return }
                group.addTask { @MainActor in (entry.id, await self.file(of: entry)) }
            }
            for _ in 0..<4 { next() }
            while let (id, file) = await group.next() {
                found[id] = file
                next()
            }
            return found
        }
    }

    /// Why `title` cannot be a project's in `kind`, new or renamed: another
    /// project has it (plan 67 D6), the same as storage writes it, whatever
    /// its case — with one offered. `except` is the project being renamed.
    /// A project's file says its title; one that cannot be read, its folder.
    func titleTaken(_ title: String, in kind: SpecProjectPlace, except: Entry? = nil) async -> String? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let same = Self.keptName(title).lowercased()
        let others = entries.filter { $0 != except }
        let files = await files(of: others)
        for there in others {
            let theirs = files[there.id]?.project.title ?? there.name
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
        for (id, file) in await files(of: entries.filter { titles[$0.id] == nil }) { titles[id] = file.project.title }
    }

    /// The project of `name`, in either place, as kept: one name, one
    /// project — a name like another's would read as its copy.
    func existing(named name: String) -> Entry? {
        let kept = Self.keptName(name)
        return entries.first { Self.keptName($0.name).caseInsensitiveCompare(kept) == .orderedSame }
    }

    /// A folder's time, when its name is taken: the same on every Mac (UTC).
    nonisolated static func stamp(_ date: Date) -> String {
        date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .padded(4))\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .gmt, calendar: Calendar(identifier: .gregorian)))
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
