// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os
import VerbinalKit

/// The compute images sessions have run on, newest first, at most five: to
/// go back to one in Settings ▸ AI Compute or Get Ready (the person,
/// 2026-11-10: "a small history of the images used in the app"). The image
/// in Settings is the default and is listed first; a new person's is empty,
/// never one of these. Its own small record, kept on this Mac: the runs
/// keep only their last fifty, and a busy day on one image would push the
/// others out of them. Filled from the runs the first time, so the images
/// used before it show at once.
@Observable
@MainActor
final class ComputeImageHistory {
    struct Entry: Codable, Equatable, Sendable {
        let image: String
        var lastUsed: Date
    }

    /// One image as listed: when it was last used — none for a default not
    /// yet run on — and whether it is the default.
    struct Listed: Equatable, Sendable {
        let image: String
        let lastUsed: Date?
        let isDefault: Bool
    }

    nonisolated static let most = 5

    private(set) var entries: [Entry] = []

    private let persistence: DiskPersistence<[Entry]>?

    /// `seed`: the images runs went to, read only when nothing is kept yet.
    init(persistence: DiskPersistence<[Entry]>? = ComputeImageHistory.productionPersistence,
         seed: () -> [(image: String, at: Date)] = { [] }) {
        self.persistence = persistence
        if case .value(let stored) = persistence?.readResult() {
            // Through `record`: one entry an image, the newest first, no more than `most`.
            for entry in stored { record(entry.image, at: entry.lastUsed) }
        } else {
            for (image, at) in seed() { record(image, at: at) }
            if !entries.isEmpty { save() }
        }
    }

    nonisolated static let productionPersistence = DiskPersistence<[Entry]>(
        subdirectory: "Verbinal", fileName: "compute_images.json",
        logger: Logger(subsystem: "com.codebg.Verbinal", category: "ComputeImages"))

    /// A session ran code on `image`, at `date`.
    func used(_ image: String, at date: Date = Date()) {
        record(image, at: date)
        save()
    }

    /// What a person reads of an image: its name and tag, without the
    /// registry and project ("verbinal-execution:0.0.2").
    nonisolated static func shortName(_ image: String) -> String {
        image.split(separator: "/").last.map(String.init) ?? image
    }

    /// Said where the image is chosen when the session runs another: a
    /// session keeps the image it started with (seen live, 2026-11-10: it ran
    /// verbinal-execution while Settings named openscience). Nil when they
    /// are one, or no session runs.
    nonisolated static func drift(running: String?, chosen: String) -> String? {
        let chosen = chosen.trimmingCharacters(in: .whitespacesAndNewlines)
        let running = running?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !running.isEmpty, !chosen.isEmpty, !same(running, chosen) else { return nil }
        let name = shortName(running)
        return String(localized: "Your compute session runs \(name) now and keeps it until it is stopped; the next one starts on this image.")
    }

    /// As shown: the default first, then the others, the newest first.
    func listed(default chosen: String) -> [Listed] {
        let chosen = chosen.trimmingCharacters(in: .whitespacesAndNewlines)
        var listed: [Listed] = []
        if !chosen.isEmpty {
            listed.append(Listed(image: chosen, lastUsed: entries.first { Self.same($0.image, chosen) }?.lastUsed, isDefault: true))
        }
        listed += entries.filter { !Self.same($0.image, chosen) }.map { Listed(image: $0.image, lastUsed: $0.lastUsed, isDefault: false) }
        return listed
    }

    nonisolated private static func same(_ a: String, _ b: String) -> Bool {
        SessionService.imageReference(a) == SessionService.imageReference(b)
    }

    private func record(_ image: String, at date: Date) {
        let image = image.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !image.isEmpty else { return }
        // A use from before the one kept — a run read late — does not move it back.
        let latest = max(date, entries.first { Self.same($0.image, image) }?.lastUsed ?? date)
        entries.removeAll { Self.same($0.image, image) }
        entries.append(Entry(image: image, lastUsed: latest))
        entries.sort { $0.lastUsed > $1.lastUsed }
        entries = Array(entries.prefix(Self.most))
    }

    private func save() {
        _ = persistence?.write(entries)
    }
}
