// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What the coordinator keeps and hands out: the cache and its listeners,
/// the manifests read from VOSpace, and what is recorded of each probe.
extension ImageDiscoveryCoordinator {
    // MARK: - Cache pass-through

    func outcome(for imageID: String) async -> LastOutcome? {
        await store.outcome(for: imageID)
    }

    func knownImages() async -> [String] {
        await store.knownImages()
    }

    func allPackages() async -> AllPackages {
        await store.allPackages()
    }

    func allOutcomes() async -> [String: LastOutcome] {
        await store.allOutcomes()
    }

    func search(_ query: PackageQuery) async -> [String] {
        await store.search(query)
    }

    func searchPartial(
        _ query: PackageQuery,
        minScore: Double,
        limit: Int
    ) async -> [PartialMatch] {
        await store.searchPartial(query, minScore: minScore, limit: limit)
    }

    /// Wipe every cached manifest and failure record. Surfaced via
    /// Settings ▸ "Clear discovery cache". Doesn't cancel any
    /// in-flight probe jobs — they'll repopulate the cache when
    /// they complete.
    func clearCache() async throws {
        let count = await store.count()
        try await changes.run("clear_probe_cache", "the image package cache (\(count) images)") {
            try await store.clear()
        }
        cacheChanged()
    }

    /// Drop a single image's cached outcome (success OR failure).
    /// The discovery sheet calls this from the per-row "Dismiss
    /// error" button to take a failed row back to never-discovered
    /// state without launching a fresh probe.
    func invalidate(imageID: String) async throws {
        try await changes.run("clear_probe_result", "the cached probe of image \(imageID)") {
            try await store.invalidate(imageID: imageID)
        }
        cacheChanged()
    }

    /// Drop an image's failure record, and nothing else: a list that
    /// arrived meanwhile stays. False when there is no failure to drop.
    func clearFailure(imageID: String) async throws -> Bool {
        guard case .failure? = await store.outcome(for: imageID) else { return false }
        let cleared = try await changes.run("clear_probe_result", "the cached probe of image \(imageID)") {
            try await store.clearFailure(imageID: imageID)
        }
        cacheChanged()
        return cleared
    }

    /// Drop every cached *failure* — leave successful manifests
    /// intact. Surfaced as the "Clear all errors" button in the
    /// sheet header when failed rows exist.
    func clearFailures() async throws {
        let failed = await store.allOutcomes().filter { !$0.value.isSuccess }.keys.sorted()
        try await changes.run("clear_probe_failures", "the failed probes of \(failed.count) images") {
            for id in failed { _ = try await store.clearFailure(imageID: id) }
        }
        cacheChanged()
    }

    /// Number of cached records — used by Settings to render the
    /// "Clear cache (N entries)" label.
    func cacheCount() async -> Int {
        await store.count()
    }

    func fetchManifestData(for imageID: String) async throws -> Data {
        let safe = ImageManifest.sanitize(imageID: imageID)
        let path = "\(ProbeScript.homeSubdirectory)/manifests/\(safe).json"
        let (tempURL, _) = try await vospace.downloadFile(username: username, path: path)
        defer { VOSpaceBrowserService.discard(tempURL) }
        return try Data(contentsOf: tempURL)
    }

    func persistFailure(
        imageID: String,
        error: ImageDiscoveryError,
        jobID: String?
    ) async throws {
        if let jobID { await recordProbe(jobID: jobID, imageID: imageID, failure: error.displayMessage) }
        defer { cacheChanged() }
        try await store.setFailure(
            imageID: imageID,
            category: error.cacheCategory,
            message: error.displayMessage,
            attemptedAt: Date(),
            jobID: jobID
        )
    }

    /// A probe job's end, for the job history: it succeeded, or why not.
    func recordProbe(jobID: String, imageID: String, failure: String?) async {
        await recordJob?(Self.probeRecord(jobID: jobID, imageID: imageID, failure: failure, at: Date()))
    }

    nonisolated static func probeRecord(jobID: String, imageID: String, failure: String?, at finished: Date) -> JobRecord {
        JobRecord(id: jobID, name: String(localized: "Image inspection"), image: imageID, origin: .imageProbe,
                  outcome: failure == nil ? .succeeded : .failed, status: failure == nil ? "Succeeded" : "Failed",
                  startedAt: "", finishedAt: finished, failureReason: failure, targetImage: imageID)
    }

    /// The history's record of every stored failure that had a job — for
    /// failures from before the history kept them.
    func failedProbeRecords() async -> [JobRecord] {
        var records: [JobRecord] = []
        for (_, outcome) in await allOutcomes().sorted(by: { $0.key < $1.key }) {
            if case .failure(let imageID, _, let message, let attemptedAt, let jobID?) = outcome {
                records.append(Self.probeRecord(jobID: jobID, imageID: imageID, failure: message, at: attemptedAt))
            }
        }
        return records
    }

    // MARK: - Grace polling for late-landing manifests

    /// Spawn a detached task that polls VOSpace every
    /// `graceCheckInterval` seconds for the manifest at the
    /// expected path, for up to `graceJobTimeout` seconds. If
    /// the probe completes after the foreground deadline but
    /// before this grace deadline, the manifest gets recovered
    /// into the cache silently and the next user interaction
    /// (sheet reopen or explicit retry) sees it as a success.
    ///
    /// Self-terminates on:
    ///   * manifest found → updates cache, exits
    ///   * grace deadline elapsed → exits
    ///   * coordinator deallocated → exits via weak-self guard
    ///
    /// Runs on a detached executor (not the actor's) so the
    /// `Task.sleep` doesn't block other actor work. Calls back
    /// into the actor via `await self.fetchManifestIfPresent`
    /// for each check, which hops to the actor's executor for
    /// the brief VOSpace read.
    func spawnGracePoll(for imageID: String, newerThan stored: Date?) {
        let deadline = Date().addingTimeInterval(graceJobTimeout)
        let interval = Duration.seconds(max(0.01, graceCheckInterval))
        gracePolls[imageID]?.cancel()
        gracePolls[imageID] = Task.detached { [weak self] in
            while Date() < deadline {
                do { try await Task.sleep(for: interval) } catch { return }
                guard let self else { return }
                if await self.recoverLateManifest(for: imageID, newerThan: stored) { return }
            }
        }
    }

    private func recoverLateManifest(for imageID: String, newerThan stored: Date?) async -> Bool {
        guard let manifest = try? await fetchManifestIfPresent(for: imageID),
              Self.isNew(manifest, after: stored), !Task.isCancelled else { return false }
        try? await keep(manifest)
        Self.logger.notice("grace-poll recovered manifest for \(imageID, privacy: .public) after foreground timeout")
        return true
    }

    /// A package list found in VOSpace by the storage sync (plan 34 V) —
    /// probed from this Mac or any other device — kept when the cache has
    /// none for its image, or an older one. True when it was kept.
    func importManifest(_ data: Data) async -> Bool {
        guard let manifest = try? ManifestParser.parse(data), !Self.isStubManifest(manifest) else { return false }
        if case .success(let cached)? = await store.outcome(for: manifest.imageID), cached.capturedAt >= manifest.capturedAt {
            return false
        }
        do {
            try await keep(manifest)
            return true
        } catch {
            return false
        }
    }

    /// Public re-check of VOSpace for a previously-attempted
    /// image. Used by the discovery sheet on reopen to catch
    /// manifests that landed during the grace-poll window OR
    /// the gap between app launches. **Does not launch a new
    /// probe** — if VOSpace has nothing for this id, the
    /// existing failure outcome stays in place. Returns the
    /// manifest when found (and updates the local cache as a
    /// side effect); returns nil otherwise.
    func recoverFromVOSpaceIfPresent(imageID: String) async -> ImageManifest? {
        guard let manifest = try? await fetchManifestIfPresent(for: imageID) else {
            return nil
        }
        // A list from long before the failed attempt is what that attempt
        // was to replace, not what it wrote late.
        if case .failure(_, _, _, let attemptedAt, _)? = await store.outcome(for: imageID),
           manifest.capturedAt < attemptedAt.addingTimeInterval(-probeJobTimeout - 300) {
            return nil
        }
        try? await keep(manifest)
        return manifest
    }

    // MARK: - Listening

    /// Keeps a list, and says so to who listens: imported, recovered or
    /// probed alike (plan 40).
    func keep(_ manifest: ImageManifest) async throws {
        try await store.setManifest(manifest)
        manifestBroadcast.send(manifest.imageID)
        cacheChanged()
    }

    /// Yields once when listening, then after every change to the cache.
    /// Changes that pile up unread are one.
    nonisolated func cacheChanges() -> AsyncStream<Void> {
        cacheBroadcast.stream(bufferingPolicy: .bufferingNewest(1))
    }

    func cacheChanged() {
        cacheBroadcast.send(())
    }

    /// Each image whose list is kept from now on — the discovery sheet,
    /// while it is open, hears a new device's import as it comes (plan 40).
    nonisolated func manifestChanges() -> AsyncStream<String> {
        manifestBroadcast.stream()
    }

    // MARK: - In-flight count surface (for background-jobs UX)

    /// Current count of probes the coordinator has in flight. Use
    /// `inFlightCountChanges()` for live updates instead of polling
    /// this — the stream wakes UI on every actual change without a
    /// timer.
    func inFlightCount() -> Int { inFlight.count }

    /// Sorted snapshot of image ids currently being probed.
    /// Powers tooltip / hover-detail UI ("3 probes running:
    /// foo:1, bar:2, baz:3"). Sorted for stable rendering across
    /// successive snapshots.
    func inFlightImageIDs() -> [String] { inFlight.keys.sorted() }

    /// Live `inFlight.count` stream. Yields the initial value
    /// immediately on subscribe so the UI can render a current
    /// badge without a first-poll race; subsequent yields only on
    /// actual count changes. The stream closes when the consumer
    /// stops iterating.
    ///
    /// 2026-05-19 addition: the Discovery sheet "Close" button
    /// keeps probes running in the background. The badge bound to
    /// this stream gives the user continuous awareness from outside
    /// the sheet — they don't need to reopen to know whether a
    /// probe is still in progress.
    nonisolated func inFlightCountChanges() -> AsyncStream<Int> {
        inFlightBroadcast.stream()
    }

    /// Yield the new count to every subscriber, but only when it
    /// actually changed since the last broadcast. Two consecutive
    /// `inFlight[x] = task` / `clearInFlight(x)` round-trips that
    /// land on the same count value (e.g. one launches, one
    /// finishes simultaneously) collapse into a single yield —
    /// agents subscribing don't see spurious churn.
    func broadcastInFlightChange() {
        let count = inFlight.count
        guard count != lastBroadcastCount else { return }
        lastBroadcastCount = count
        inFlightBroadcast.send(count)
    }

    /// How many are listening — for tests.
    func inFlightSubscriberCount() -> Int { inFlightBroadcast.listenerCount }
}
