// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import Foundation
import os.log
import VerbinalKit

/// Per-image JSON file conformance of `ManifestStore`. One file per
/// image id at `<directory>/<sanitized-id>.json`, holding the full
/// `LastOutcome` (success or failure). An in-memory mirror keeps
/// query latency low — at typical scale (~110 images, ~1000 unique
/// packages each) the index fits in a few MB and intersect-style
/// queries run in <5 ms.
///
/// Concurrency: actor-isolated. Filesystem writes use `Data.write(
/// to:options: .atomic)` which is temp-write + rename, so a crash
/// mid-write can't corrupt an existing record. Hydration is lazy
/// on first access (see `ensureHydrated`).
///
/// Why a fresh implementation instead of `DiskPersistence<T>`: that
/// type holds one Codable per store; per-image granularity here is
/// load-bearing because (a) parallel writes from concurrent probes
/// must not contend on a single dictionary file, and (b) cache
/// growth is tens of files of ~50KB rather than one growing JSON
/// blob the disk re-serializes on every update.
actor JSONManifestStore: ManifestStore {

    private static let logger = Logger(
        subsystem: "com.codebg.Verbinal",
        category: "ImageDiscovery.cache"
    )

    /// Directory the store owns. Created at hydration time if
    /// absent. Caller passes a sandboxed App Support subpath in
    /// the production wiring; tests pass a tempdir.
    private let directory: URL

    /// In-memory mirror, keyed by image id. Hydrated lazily.
    private var loaded: [String: LastOutcome] = [:] {
        didSet { packagesCache = nil }
    }
    private var hydrated: Bool = false
    /// The file each record is in.
    private var files: [String: URL] = [:]
    private var packagesCache: AllPackages?

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    init(directory: URL) {
        self.directory = directory
    }

    // MARK: - Bootstrap (explicit for pre-warm; lazy otherwise)

    /// Pre-load the in-memory index. Optional — every public read
    /// will trigger hydration if it hasn't run. Callers wanting a
    /// "fully loaded before first query" guarantee can `await
    /// store.bootstrap()` at app launch.
    func bootstrap() {
        ensureHydrated()
    }

    private func ensureHydrated() {
        guard !hydrated else { return }

        let fm = FileManager.default
        do {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            Self.logger.error("create cache dir failed: \(error.localizedDescription, privacy: .public)")
            return
        }

        let contents: [URL]
        do {
            contents = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        } catch {
            Self.logger.error("list cache dir failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        // Set only now: a folder that could not be read is tried again.
        hydrated = true

        for url in contents where url.pathExtension == "json" {
            do {
                let data = try Data(contentsOf: url)
                let outcome = try decoder.decode(LastOutcome.self, from: data)
                // Both .success and .failure carry the imageID; use it
                // as the cache key directly (don't reverse-engineer
                // from the sanitized filename).
                loaded[outcome.imageID] = outcome
                files[outcome.imageID] = url
            } catch {
                Self.logger.warning("skip unreadable cache file \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }

        Self.logger.info("hydrated \(self.loaded.count, privacy: .public) cache entries from \(self.directory.path, privacy: .public)")
    }

    // MARK: - ManifestStore

    func outcome(for imageID: String) -> LastOutcome? {
        ensureHydrated()
        return loaded[imageID]
    }

    func setManifest(_ manifest: ImageManifest) throws {
        ensureHydrated()
        let outcome = LastOutcome.success(manifest)
        try persist(outcome: outcome, imageID: manifest.imageID)
        loaded[manifest.imageID] = outcome
    }

    func setFailure(
        imageID: String,
        category: LastOutcome.FailureCategory,
        message: String,
        attemptedAt: Date,
        jobID: String?
    ) throws {
        ensureHydrated()
        let outcome = LastOutcome.failure(
            imageID: imageID,
            category: category,
            message: message,
            attemptedAt: attemptedAt,
            jobID: jobID
        )
        try persist(outcome: outcome, imageID: imageID)
        loaded[imageID] = outcome
    }

    func allOutcomes() -> [String: LastOutcome] {
        ensureHydrated()
        return loaded
    }

    func invalidate(imageID: String) throws {
        ensureHydrated()
        // The file first: memory forgets only what is gone from disk.
        let url = fileURL(for: imageID)
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            try fm.removeItem(at: url)
        }
        loaded.removeValue(forKey: imageID)
        files.removeValue(forKey: imageID)
    }

    func clearFailure(imageID: String) throws -> Bool {
        ensureHydrated()
        guard case .failure? = loaded[imageID] else { return false }
        try invalidate(imageID: imageID)
        return true
    }

    func clear() throws {
        ensureHydrated()
        let fm = FileManager.default
        var firstError: Error?
        if fm.fileExists(atPath: directory.path) {
            let contents = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )
            for url in contents where url.pathExtension == "json" {
                do {
                    try fm.removeItem(at: url)
                } catch {
                    firstError = firstError ?? error
                }
            }
        }
        // What could not be deleted is still a record.
        let kept = loaded.filter { fm.fileExists(atPath: fileURL(for: $0.key).path) }
        loaded = kept
        files = files.filter { kept[$0.key] != nil }
        if let firstError { throw firstError }
    }

    func search(_ query: PackageQuery) -> [String] {
        ensureHydrated()
        var ids: [String] = []
        for (id, outcome) in loaded {
            guard case .success(let manifest) = outcome else { continue }
            if query.isEmpty || query.matches(manifest) {
                ids.append(id)
            }
        }
        return ids.sorted()
    }

    func searchPartial(
        _ query: PackageQuery,
        minScore: Double,
        limit: Int
    ) -> [PartialMatch] {
        ensureHydrated()
        // Empty query is degenerate — every manifest scores 1.0
        // with no missing constraints, which would defeat the
        // purpose. Returning [] here matches the convention that
        // partial-match results are only meaningful when the
        // strict match is empty AND the user supplied filters.
        guard !query.isEmpty, limit > 0 else { return [] }
        var results: [PartialMatch] = []
        for (id, outcome) in loaded {
            guard case .success(let manifest) = outcome else { continue }
            let (score, missing) = query.score(manifest)
            if score >= minScore {
                results.append(PartialMatch(imageID: id, score: score, missing: missing))
            }
        }
        // Sort by score desc, then alphabetically by id for stable
        // ordering across calls — agents comparing responses
        // shouldn't see a permuted top-N just because two scores
        // tied.
        results.sort { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.imageID < rhs.imageID
        }
        if results.count > limit {
            results = Array(results.prefix(limit))
        }
        return results
    }

    func knownImages() -> [String] {
        ensureHydrated()
        return loaded.keys.sorted()
    }

    func allPackages() -> AllPackages {
        ensureHydrated()
        if let packagesCache { return packagesCache }
        var result = AllPackages()
        for (_, outcome) in loaded {
            guard case .success(let m) = outcome else { continue }
            result.add(m)
        }
        packagesCache = result
        return result
    }

    func count() -> Int {
        ensureHydrated()
        return loaded.count
    }

    // MARK: - File IO

    /// The file the record is in; for a new one, its plain name, unless
    /// another image's record already has it — `a/b_c:1` and `a/b:c_1`
    /// sanitize alike, and the disk ignores case.
    private func fileURL(for imageID: String) -> URL {
        if let url = files[imageID] { return url }
        let plain = Self.plainFileName(for: imageID)
        let taken = files.values.contains { $0.lastPathComponent.caseInsensitiveCompare(plain) == .orderedSame }
        return directory.appendingPathComponent(taken ? Self.hashedFileName(for: imageID) : plain)
    }

    /// The image's file in `directory`, for a reader outside the store.
    static func existingFile(for imageID: String, in directory: URL) -> URL {
        let hashed = directory.appendingPathComponent(hashedFileName(for: imageID))
        return FileManager.default.fileExists(atPath: hashed.path)
            ? hashed
            : directory.appendingPathComponent(plainFileName(for: imageID))
    }

    /// A name the disk takes: not hidden (hydration skips those), and
    /// within the 255 bytes a file name may have.
    static func plainFileName(for imageID: String) -> String {
        let safe = ImageManifest.sanitize(imageID: imageID)
        if safe.utf8.count > 200 { return hashedFileName(for: imageID) }
        return (safe.isEmpty || safe.hasPrefix(".") ? "_" + safe : safe) + ".json"
    }

    private static func hashedFileName(for imageID: String) -> String {
        var stem = String(ImageManifest.sanitize(imageID: imageID).drop { $0 == "." })
        while stem.utf8.count > 180 { stem.removeLast() }
        let hash = SHA256.hash(data: Data(imageID.utf8)).prefix(6)
            .map { String(format: "%02x", $0) }.joined()
        return "\(stem)~\(hash).json"
    }

    private func persist(outcome: LastOutcome, imageID: String) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let url = fileURL(for: imageID)
        let data = try encoder.encode(outcome)
        // .atomic = write to temp + rename. Robust against crashes
        // mid-write; concurrent writers on the SAME image id are
        // serialized by the actor.
        try data.write(to: url, options: .atomic)
        files[imageID] = url
    }
}

// MARK: - Default location

extension JSONManifestStore {
    /// App Support subpath where production stores the cache. Used
    /// by AppState wiring; tests pass an isolated tempdir.
    static func defaultDirectory() -> URL {
        let base = AppSupport.directory
        return base
            .appendingPathComponent("Verbinal", isDirectory: true)
            .appendingPathComponent("ImageDiscovery", isDirectory: true)
            .appendingPathComponent("manifests", isDirectory: true)
    }
}
