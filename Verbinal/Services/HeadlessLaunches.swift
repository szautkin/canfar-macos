// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What launches batch jobs on the platform, and lists them.
protocol HeadlessLaunching: Sendable {
    func launchHeadlessJob(_ params: HeadlessLaunchParams) async throws -> [String]
    func getHeadlessJobs() async throws -> [HeadlessJob]
}

extension HeadlessService: HeadlessLaunching {}

/// Launching a batch job, on the activity bar, whoever asks: the Batch
/// Jobs form and an assistant's `launch_headless_job`. An assistant's
/// launch went straight to the platform and never reached the bar (plan
/// 19 T1, QA A1), as its session deletes once did (`SessionActions`).
@MainActor
final class HeadlessLaunches {
    private let service: any HeadlessLaunching
    private let tasks: TaskRegistry

    init(service: any HeadlessLaunching, tasks: TaskRegistry = .shared) {
        self.service = service
        self.tasks = tasks
    }

    /// The jobs, and whether they were already there.
    struct Launched: Equatable, Sendable {
        let ids: [String]
        let alreadyMade: Bool
    }

    /// The launched jobs' ids. A partial replica failure throws, as the
    /// service does, and the bar says how many are running.
    func launch(_ params: HeadlessLaunchParams) async throws -> [String] {
        try await launch(params, checkFirst: false).ids
    }

    /// Launches it, or — when `checkFirst`, tried again after it failed —
    /// finds the jobs of its replicas the platform already lists and launches
    /// only the others: a launch that timed out may have been made (plan 30 W4).
    func launch(_ params: HeadlessLaunchParams, checkFirst: Bool) async throws -> Launched {
        let task = tasks.begin(.launch, String(localized: "Launch batch job \(params.name)"))
        do {
            let count = max(1, params.replicas)
            var made: [Int: String] = [:]
            if checkFirst {
                let listed = try await service.getHeadlessJobs().filter { Self.counts($0, since: ApplyAttempt.proposed) }
                for replica in 0..<count {
                    let name = HeadlessService.replicaName(params.name, replica, of: count)
                    made[replica] = listed.first { $0.name == name }?.id
                }
                if made.count == count {
                    let ids = (0..<count).compactMap { made[$0] }
                    task.succeed(String(localized: "Already made: \(ids.joined(separator: ", "))"))
                    return Launched(ids: ids, alreadyMade: true)
                }
            }
            var rest = params
            rest.alreadyLaunched = Set(made.keys)
            let launched = try await task.within { [rest] in try await service.launchHeadlessJob(rest) }
            var next = launched.makeIterator()
            let ids = made.isEmpty ? launched : (0..<count).compactMap { made[$0] ?? next.next() }
            task.succeed(ids.count == 1 ? String(localized: "Job \(ids[0])") : String(localized: "\(ids.count) jobs"))
            return Launched(ids: ids, alreadyMade: false)
        } catch {
            task.fail(error.localizedDescription)
            throw error
        }
    }

    /// Whether a listed job may be one an earlier attempt made: not one being
    /// deleted, and an ended one only when it started after the change was
    /// proposed — the platform lists older runs of the name too.
    private static func counts(_ job: HeadlessJob, since proposed: Date?) -> Bool {
        if job.status.lowercased() == "terminating" { return false }
        guard job.isTerminal || SessionLife.hasEnded(job.status) else { return true }
        guard let proposed, let started = SessionLife.expiry(job.startedTime) else { return false }
        // A minute for the two clocks.
        return started >= proposed.addingTimeInterval(-60)
    }
}
