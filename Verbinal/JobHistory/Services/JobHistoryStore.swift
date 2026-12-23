// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os
import VerbinalKit

/// The last few dozen finished batch jobs, newest first, on disk — the
/// Batch Jobs sheet's History, and `list_job_history`.
@Observable
@MainActor
final class JobHistoryStore {
    /// Enough that a morning of failed probes does not push the
    /// interesting one off the end; small enough for a few tens of KB.
    nonisolated static let maxJobs = 50

    private(set) var jobs: [JobRecord] = []

    private let persistence: DiskPersistence<[JobRecord]>?

    /// Who launched a job not yet finished, when it was not the person: the
    /// record is made when the job ends, maybe after a restart (plan 17 A2).
    struct Launch: Codable, Equatable, Sendable {
        let id: String
        let origin: JobRecord.Origin
    }

    /// Oldest first, the most a busy week of launches needs.
    private var launches: [Launch] = []
    nonisolated static let maxLaunches = 200
    private let launchPersistence: DiskPersistence<[Launch]>?

    init(persistence: DiskPersistence<[JobRecord]>? = JobHistoryStore.productionPersistence,
         launchPersistence: DiskPersistence<[Launch]>? = nil) {
        self.persistence = persistence
        self.launchPersistence = launchPersistence
        if case .value(let stored) = persistence?.readResult() { jobs = stored }
        if case .value(let stored) = launchPersistence?.readResult() { launches = stored }
    }

    nonisolated static let productionPersistence = DiskPersistence<[JobRecord]>(
        subdirectory: "Verbinal", fileName: "job_history.json",
        logger: Logger(subsystem: "com.codebg.Verbinal", category: "JobHistory"))

    nonisolated static let productionLaunchPersistence = DiskPersistence<[Launch]>(
        subdirectory: "Verbinal", fileName: "job_launches.json",
        logger: Logger(subsystem: "com.codebg.Verbinal", category: "JobHistory"))

    /// Notes who launched these jobs, so their records say so when they end.
    func noteLaunch(ids: [String], by origin: JobRecord.Origin) {
        let ids = Set(ids.filter { !$0.isEmpty })
        guard !ids.isEmpty else { return }
        launches.removeAll { ids.contains($0.id) }
        launches += ids.sorted().map { Launch(id: $0, origin: origin) }
        launches = Array(launches.suffix(Self.maxLaunches))
        _ = launchPersistence?.write(launches)
    }

    /// A job's record with who launched it, when a launch was noted.
    private func attributed(_ job: JobRecord) -> JobRecord {
        guard job.origin == .user, let noted = launches.last(where: { $0.id == job.id }) else { return job }
        var job = job
        job.origin = noted.origin
        return job
    }

    /// Remembers a finished job at the top, merged with any earlier record
    /// of it — the one that carries the reason must not be lost.
    func record(_ job: JobRecord) {
        record([job])
    }

    /// Remembers jobs that finished together, the last on top, written down
    /// once — a sweep of a thousand jobs is one write, of the last it holds.
    func record(_ found: [JobRecord]) {
        let found = found.filter { !$0.id.isEmpty }.suffix(Self.maxJobs)
        guard !found.isEmpty else { return }
        for job in found.map(attributed) {
            let earlier = jobs.first { $0.id == job.id }
            jobs.removeAll { $0.id == job.id }
            jobs.insert(earlier.map(job.keeping) ?? job, at: 0)
        }
        jobs = Array(jobs.prefix(Self.maxJobs))
        save()
    }

    /// Remembers the jobs it has no record of, each in its place by when it
    /// finished — a job seen already finished, or a failure from before the
    /// history was kept. A job it knows is left as it is.
    func recordMissing(_ found: [JobRecord]) {
        let known = Set(jobs.map(\.id))
        var seen = Set<String>()
        let missing = found.filter { !$0.id.isEmpty && !known.contains($0.id) && seen.insert($0.id).inserted }
            .map(attributed)
        guard !missing.isEmpty else { return }
        jobs = Array((jobs + missing).sorted { $0.finishedAt > $1.finishedAt }.prefix(Self.maxJobs))
        save()
    }

    /// `recordMissing`, once per `key` on this Mac: a clean-up that must not
    /// come back after the person clears the history.
    func recordMissingOnce(_ found: [JobRecord], key: String, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: key) else { return }
        recordMissing(found)
        defaults.set(true, forKey: key)
    }

    // MARK: - From another device (plan 36 3.6)

    /// Keeps `job` as another device has it, merged with this Mac's record
    /// of it, in its place by when it finished.
    func keep(_ job: JobRecord) {
        guard !job.id.isEmpty else { return }
        // Launched here by an assistant, it stays the assistant's.
        let job = attributed(job)
        let earlier = jobs.first { $0.id == job.id }
        jobs.removeAll { $0.id == job.id }
        jobs = Array((jobs + [earlier.map(job.keeping) ?? job]).sorted { $0.finishedAt > $1.finishedAt }.prefix(Self.maxJobs))
        save()
    }

    func remove(id: String) {
        jobs.removeAll { $0.id == id }
        save()
    }

    func clear() {
        jobs = []
        save()
    }

    private func save() {
        _ = persistence?.write(jobs)
    }
}
