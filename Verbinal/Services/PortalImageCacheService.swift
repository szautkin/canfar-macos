// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

// MARK: - Model

/// Disk-persistable snapshot of the Skaha API image/context/repo payloads.
/// Keyed by `username` so cached data from one user is never shown to another.
struct PortalImageCache: Codable {
    var username: String
    var images: [RawImage]
    var context: SessionContext?
    var repositories: [String]
    var fetchedAt: Date
}

// MARK: - Image source abstraction

/// The subset of `ImageService` the cache depends on. Declared as a protocol so
/// the refresh path can be exercised with a stub that fails individual endpoints
/// (e.g. context succeeds but repositories throws) without a live network.
/// `Sendable` so conformers can be used across the `async let` fan-out below.
protocol PortalImageProviding: Sendable {
    func getImages() async throws -> [RawImage]
    func getContext() async throws -> SessionContext
    func getRepositories() async throws -> [String]
}

extension ImageService: PortalImageProviding {}

// MARK: - Service

/// Stale-while-revalidate disk cache for Skaha image / context / repository payloads.
/// Returns cached data instantly and lets the caller decide whether to kick off a
/// background refresh. Cache file lives at
/// `~/Library/Application Support/Verbinal/portal_image_cache.json`.
///
/// `@MainActor` isolated — SwiftUI views observe `cache` and `isFetching`.
/// Cleared on logout; settings (`PortalSettingsService`) are per-user and survive.
@Observable
@MainActor
final class PortalImageCacheService {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "PortalImageCache")
    private let persistence: DiskPersistence<PortalImageCache>
    private let cacheMaxAge: TimeInterval

    private(set) var cache: PortalImageCache?
    private(set) var isFetching = false
    /// `true` when the most recent refresh persisted images but could not fetch
    /// the context and/or repositories (those endpoints failed and were swallowed
    /// so images still load). Lets views flag the cache as partially stale and
    /// gives diagnostics a signal instead of silent nil/empty data.
    private(set) var refreshIncomplete = false
    /// Tracks the currently in-flight fetchFresh task so `clear()` can cancel it.
    private var activeFetchTask: Task<PortalImageCache, Error>?
    /// Which fetch is the newest: an older one ending says nothing of it.
    private var fetchGeneration = 0
    /// Writes and the delete, off the main actor and in order.
    private let disk = DispatchQueue(label: "com.codebg.Verbinal.portal-image-cache", qos: .utility)

    init(fileName: String = "portal_image_cache.json",
         cacheMaxAge: TimeInterval = 60 * 60 * 24) {
        self.persistence = DiskPersistence(
            subdirectory: "Verbinal",
            fileName: fileName,
            logger: Self.logger
        )
        self.cacheMaxAge = cacheMaxAge
        self.cache = persistence.read()
    }

    var isStale: Bool {
        guard let cache else { return true }
        // One that lacks what a fetch could not get is not fresh, however new.
        if refreshIncomplete || cache.context == nil { return true }
        return Date().timeIntervalSince(cache.fetchedAt) > cacheMaxAge
    }

    var cacheTimestamp: Date? { cache?.fetchedAt }

    /// Return cached data if it belongs to `username`, else fetch fresh.
    /// Returns `(cache, wasCached)` so the caller can decide on a background refresh.
    func loadOrFetch(
        username: String,
        imageService: any PortalImageProviding
    ) async throws -> (cache: PortalImageCache, wasCached: Bool) {
        if let existing = cache, existing.username == username {
            return (existing, true)
        }
        let fresh = try await fetchFresh(username: username, imageService: imageService)
        return (fresh, false)
    }

    /// Force a fresh network fetch and rewrite the cache.
    /// Cancellable via `clear()` — if the user logs out mid-fetch, the task is
    /// cancelled and the in-flight response is discarded without writing to disk.
    @discardableResult
    func fetchFresh(
        username: String,
        imageService: any PortalImageProviding
    ) async throws -> PortalImageCache {
        activeFetchTask?.cancel()
        fetchGeneration += 1
        let generation = fetchGeneration
        isFetching = true

        let task = Task { [weak self] in
            guard let self else { throw CancellationError() }
            defer {
                if generation == fetchGeneration {
                    isFetching = false
                    activeFetchTask = nil
                }
            }

            async let rawImagesTask = imageService.getImages()
            async let contextTask = imageService.getContext()
            async let reposTask = imageService.getRepositories()

            // Images are required — a failure here propagates and the cache is
            // left untouched. Context and repositories are best-effort: a
            // failure still lets images load, but we record it instead of
            // swallowing it silently so stale/partial data is traceable.
            let rawImages = try await rawImagesTask

            // What fails now keeps what this account had before.
            let previous = self.cache?.username == username ? self.cache : nil
            var incomplete = false
            let context: SessionContext?
            do {
                context = try await contextTask
            } catch {
                try Task.checkCancellation()
                context = previous?.context
                incomplete = true
                Self.logger.error("Context fetch failed during refresh; keeping the last: \(error.localizedDescription, privacy: .public)")
            }

            let repos: [String]
            do {
                repos = try await reposTask
            } catch {
                try Task.checkCancellation()
                repos = previous?.repositories ?? []
                incomplete = true
                Self.logger.error("Repository fetch failed during refresh; keeping the last: \(error.localizedDescription, privacy: .public)")
            }

            try Task.checkCancellation()

            let newCache = PortalImageCache(
                username: username,
                images: rawImages,
                context: context,
                repositories: repos,
                fetchedAt: Date()
            )
            self.cache = newCache
            self.refreshIncomplete = incomplete
            // Username is institutional PII — keep redacted in logs.
            // Image count is safe to surface for diagnostics.
            if incomplete {
                Self.logger.warning("Refresh incomplete: fetched \(rawImages.count) images for \(username, privacy: .private) but context and/or repositories were unavailable")
            } else {
                Self.logger.info("Fetched \(rawImages.count) images for \(username, privacy: .private)")
            }
            await write(newCache)
            try Task.checkCancellation()
            return newCache
        }
        activeFetchTask = task
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func write(_ newCache: PortalImageCache) async {
        let persistence = persistence
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            disk.async {
                persistence.write(newCache)
                done.resume()
            }
        }
    }

    /// Drop cached data and remove the file (called on logout / user change).
    /// Also cancels any in-flight `fetchFresh` so it cannot repopulate stale data.
    func clear() {
        activeFetchTask?.cancel()
        activeFetchTask = nil
        cache = nil
        refreshIncomplete = false
        isFetching = false
        let persistence = persistence
        disk.sync { persistence.delete() }
    }
}
