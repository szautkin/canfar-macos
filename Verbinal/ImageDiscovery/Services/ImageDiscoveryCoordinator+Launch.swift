// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log

/// Staging the probe script, submitting its job and waiting for it.
extension ImageDiscoveryCoordinator {
    /// Uploads a probe script once a session. Probes that start together
    /// wait for the one upload; a failed one is tried again next time.
    func ensureScript(_ body: String, filename: String) async throws {
        if let upload = scriptUploads[filename] { return try await upload.value }
        let upload = Task { try await self.uploadScript(body, filename: filename) }
        scriptUploads[filename] = upload
        do {
            try await upload.value
        } catch {
            scriptUploads[filename] = nil
            throw error
        }
    }

    private func uploadScript(_ body: String, filename: String) async throws {
        // VOSpace doesn't auto-create parent folders on PUT.
        // Idempotent mkdir — already-exists errors are swallowed
        // because the only way to *know* the folder exists is to
        // ask, which costs a round-trip we'd otherwise repeat
        // every session. The probe script's internal `mkdir -p`
        // handles `.verbinal/manifests` from inside the container,
        // but the script upload itself happens FROM the Mac and
        // needs `.verbinal/` to be there beforehand.
        try? await vospace.createFolder(
            username: username,
            parentPath: "",
            folderName: ProbeScript.homeSubdirectory
        )

        // Write the embedded script body to a tempfile.
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("verbinal-probe-upload-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let local = tempDir.appendingPathComponent(filename)
        try body.write(to: local, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let remote = "\(ProbeScript.homeSubdirectory)/\(filename)"
        try await vospace.uploadFile(username: username, remotePath: remote, fileURL: local)
        Self.logger.info("uploaded probe script to \(remote, privacy: .public)")
    }

    /// Submit the probe job, retrying once on Skaha's known
    /// eventual-consistency race where the POST succeeds in
    /// creating the K8s `jobs.batch` resource but Skaha's
    /// immediate follow-up GET returns `404 jobs.batch ... not
    /// found` (surfaced to the caller as HTTP 500). The race is
    /// rare on the typical case but reproducible on small/fast-
    /// scheduling images. Single retry after 2.5s lets the K8s
    /// API server's read replica catch up.
    ///
    /// Wrapped in the launch-slot semaphore so a flurry of probe
    /// requests doesn't burst against Skaha's per-namespace rate
    /// limit (which it reports as the same misleading
    /// jobs.batch-not-found error).
    func launchProbeJobWithRetry(for imageID: String) async throws -> String {
        await acquireLaunchSlot()
        defer { releaseLaunchSlot() }
        return try await retryingOnSkahaRace(label: "probe", imageID: imageID) {
            try await self.launchProbeJob(for: imageID)
        }
    }

    /// Same retry envelope around the inspector launch path. The
    /// race is at submission time (Skaha + K8s API server), not
    /// strategy-specific — both probe and inspector launches go
    /// through the same Skaha endpoint and hit the same race.
    /// Same launch-slot semaphore as the in-target path.
    func launchInspectorJobWithRetry(for targetImageID: String) async throws -> String {
        await acquireLaunchSlot()
        defer { releaseLaunchSlot() }
        return try await retryingOnSkahaRace(label: "inspector", imageID: targetImageID) {
            try await self.launchInspectorJob(for: targetImageID)
        }
    }

    /// Backoff schedule for the K8s `jobs.batch not found` race.
    /// Each entry is a delay (seconds) BEFORE the next attempt.
    /// Total wall-clock budget = sum of these. Field-tuned against
    /// observed Skaha informer-cache lag: a single 2.5s retry
    /// failed three times in 22 minutes for the same image, so
    /// the schedule was widened to absorb up to 25s of lag.
    private static let skahaRaceBackoffsSec: [UInt64] = [3, 7, 15]

    /// Single shared retry harness used by both strategies. Keeps
    /// the race detection + backoff in one place so future
    /// adjustments only need editing here and `skahaRaceBackoffsSec`.
    ///
    /// On retry exhaustion: rewrap as `.jobSubmitFailed(message:)`
    /// with a diagnosis that reflects what Skaha actually does in
    /// this state — its REST handler created the K8s Job, then the
    /// immediate follow-up GET 404'd. That's an informer-cache lag
    /// or eager garbage-collection on Skaha's side, not a quota
    /// issue. The raw HTTP body is appended verbatim so the user
    /// can copy + paste into a CADC ticket.
    private func retryingOnSkahaRace<T: Sendable>(
        label: String,
        imageID: String,
        _ work: @Sendable () async throws -> T
    ) async throws -> T {
        for (attempt, delay) in Self.skahaRaceBackoffsSec.enumerated() {
            do {
                return try await work()
            } catch {
                guard Self.isSkahaJobNotFoundRace(error) else { throw error }
                Self.logger.notice("\(label, privacy: .public) submit hit jobs.batch not-found race for \(imageID, privacy: .public) (attempt \(attempt + 1)); retrying after \(delay)s")
                try await Task.sleep(for: .seconds(delay))
            }
        }
        // Final attempt after the last backoff. Either it succeeds
        // (returns), throws a non-race error (rethrows verbatim
        // because we don't catch it here), or throws the race
        // error one last time (caught below and rewrapped with the
        // friendly diagnosis message). All three exits are handled
        // — there is no falling-off-the-end case.
        do {
            return try await work()
        } catch let lastError where Self.isSkahaJobNotFoundRace(lastError) {
            let rawSkaha = lastError.localizedDescription
            let attempts = Self.skahaRaceBackoffsSec.count + 1
            Self.logger.error("\(label, privacy: .public) submit retry exhausted for \(imageID, privacy: .public) after \(attempts) attempts: \(rawSkaha, privacy: .public)")
            throw ImageDiscoveryError.jobSubmitFailed(
                message: "Skaha couldn't see the \(label) job it just created (\(attempts) attempts over ~\(Self.skahaRaceBackoffsSec.reduce(0, +))s). This is a Skaha-side K8s informer-cache lag or eager garbage-collection — not a quota issue. The audit-id in the response headers below ties to a CADC server log; copy this whole message into a ticket. Skaha said: \(rawSkaha)"
            )
        }
    }

    // MARK: - Concurrency throttle

    /// Hard cap on how many launch operations can be in flight at
    /// once across the *entire* coordinator. Prevents bursty user
    /// behaviour (rapid-fire Inspect clicks across many rows) from
    /// tripping Skaha's per-namespace rate limit, which Skaha
    /// reports back as the misleading "jobs.batch not found"
    /// error pattern.
    ///
    /// Modeled as a counting semaphore implemented inside the
    /// actor — each launch acquires before its work, releases
    /// when the launch returns (success OR failure). Bypassed for
    /// the post-launch poll loop because polling doesn't pressure
    /// Skaha's create path.
    private static let maxConcurrentLaunches: Int = 2

    private func acquireLaunchSlot() async {
        if inFlightLaunches < Self.maxConcurrentLaunches {
            inFlightLaunches += 1
            return
        }
        await withCheckedContinuation { continuation in
            launchWaiters.append(continuation)
        }
        // Resumed with the slot of the launch that ended.
    }

    private func releaseLaunchSlot() {
        // A waiter takes the slot over, so the count stays: freeing it
        // first let a newcomer in ahead of the waiter, one over the cap.
        if launchWaiters.isEmpty {
            inFlightLaunches -= 1
        } else {
            launchWaiters.removeFirst().resume()
        }
    }

    /// Pattern-match the very specific error body Skaha returns
    /// during the race. Other HTTP 500s (real backend faults,
    /// quota exceeded, etc.) shouldn't trigger a retry.
    static func isSkahaJobNotFoundRace(_ error: Error) -> Bool {
        let msg = error.localizedDescription.lowercased()
        return msg.contains("jobs.batch") && msg.contains("not found")
    }

    /// Inspector-mode launch. The container image is a *known-good
    /// headless image* (default `terminal:1.1.2`, override via
    /// UserDefaults `InspectorScript.inspectorImageDefaultsKey`),
    /// the cmd is `bash` + the inspector script's absolute path, and
    /// the target image being probed is passed via `TARGET_IMAGE`
    /// env var. The inspector script runs syft against the registry
    /// URL of the target and writes a manifest at the same path the
    /// in-target probe writes — coordinator's recovery + cache
    /// layers don't care which strategy produced the file.
    private func launchInspectorJob(for targetImageID: String) async throws -> String {
        let jobName = Self.makeJobName(prefix: "vi", imageID: targetImageID)

        let scriptPath = "/arc/home/\(username)/\(ProbeScript.homeSubdirectory)/\(InspectorScript.uploadFilename)"
        // Inspector image: prefer the user-configured override from
        // Settings ▸ Image Discovery (lets the user point at a
        // custom image they built per docs/inspector-image.md);
        // fall back to the UserDefaults / builtin chain. Reading
        // the resolver on every launch — not caching — so a
        // Settings change takes effect on the next probe without
        // restarting the app.
        let inspectorImage: String
        if let resolver = inspectorImageResolver {
            inspectorImage = await resolver()
        } else {
            inspectorImage = InspectorScript.resolvedInspectorImageID()
        }
        let auth = await registryAuthProvider?()
        var params = HeadlessLaunchParams(
            name: jobName,
            image: inspectorImage,           // known-good headless host
            cmd: "bash",
            args: scriptPath,
            env: [.init(key: "TARGET_IMAGE", value: targetImageID)],
            cores: Self.inspectorProbeCores,
            ram: Self.inspectorProbeRamGB,
            gpus: 0,
            replicas: 1
        )
        params.registryAuthHeader = auth
        let ids = try await headless.launchHeadlessJob(params)
        guard let first = ids.first else {
            throw ImageDiscoveryError.jobSubmitFailed(message: "Skaha returned no job id")
        }
        return first
    }

    private func launchProbeJob(for imageID: String) async throws -> String {
        let jobName = Self.makeJobName(prefix: "vp", imageID: imageID)

        // Skaha hands `cmd` to the OCI runtime as the binary name
        // verbatim — no shell parsing. Joining "bash" + path with a
        // space ("bash /arc/.../probe.sh") makes the runtime look for
        // a binary literally named "bash /arc/.../probe.sh" (space
        // included) and fail with `stat: no such file or directory`.
        // Split: cmd = the binary, args = the path. Skaha tokenises
        // args by whitespace before passing to OCI; a single
        // space-free path becomes one argv[1] cleanly.
        //
        // Also: cmd must contain no `$` because Skaha runs cmd
        // through a Java regex replacer that treats `$X` as a
        // backreference (the previous `$HOME` bug). "bash" passes;
        // anything else with `$` would re-trigger HTTP 400.
        let scriptPath = "/arc/home/\(username)/\(ProbeScript.homeSubdirectory)/\(ProbeScript.uploadFilename)"
        let auth = await registryAuthProvider?()
        var params = HeadlessLaunchParams(
            name: jobName,
            image: imageID,
            cmd: "bash",
            args: scriptPath,
            env: [.init(key: "IMAGE_ID", value: imageID)],
            cores: Self.inTargetProbeCores,
            ram: Self.inTargetProbeRamGB,
            gpus: 0,
            replicas: 1
        )
        params.registryAuthHeader = auth
        let ids = try await headless.launchHeadlessJob(params)
        guard let first = ids.first else {
            throw ImageDiscoveryError.jobSubmitFailed(message: "Skaha returned no job id")
        }
        return first
    }

    /// Job listings that may fail in a row before the wait gives up.
    private static let maxFailedPolls = 5

    func pollUntilTerminal(jobID: String) async throws {
        let deadline = Date().addingTimeInterval(probeJobTimeout)
        let interval = Duration.seconds(max(0, pollInterval))
        var failedPolls = 0
        while Date() < deadline {
            let jobs: [HeadlessJob]
            do {
                jobs = try await headless.getHeadlessJobs()
                failedPolls = 0
            } catch {
                // One dropped request does not end a ten-minute wait.
                failedPolls += 1
                guard failedPolls < Self.maxFailedPolls else {
                    throw ImageDiscoveryError.unknown(message: "poll: \(error.localizedDescription)")
                }
                try await Task.sleep(for: interval)
                continue
            }
            guard let job = jobs.first(where: { $0.id == jobID }) else {
                // Job dropped from listing — Skaha retains terminated
                // jobs for a window, so this likely means it completed
                // and was reaped. Treat as success and let the manifest
                // fetch validate.
                return
            }
            if job.isTerminal {
                if job.isFailed {
                    let log = try? await headless.getLogs(id: jobID)
                    let events = try? await headless.getEvents(id: jobID)
                    throw ImageDiscoveryError.jobFailed(status: job.status, reason: ProbeFailureReason.from(log: log, events: events))
                }
                return
            }
            try await Task.sleep(for: interval)
        }
        throw ImageDiscoveryError.jobTimedOut
    }
}
