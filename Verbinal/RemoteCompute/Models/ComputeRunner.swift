// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Whether the compute session runs Verbinal's runner — the watcher that
/// takes code from the inbox and writes its result (`RunCodeContract`) —
/// said from the heartbeat the runner writes while it runs
/// (`dev_info/verbinal-compute-image-spec.md` §4). An image without one
/// starts and runs like any other, and what is sent to it waits in the
/// inbox for good: seen live, 2026-11-13, a fit sent to a session on
/// astroai/openscience:latest, the last heartbeat the day before's, from a
/// verbinal-execution session (plan 62). The person needs to see which
/// image runs, and whether it can run Verbinal's code.
enum ComputeRunner: Equatable, Sendable {
    /// No live session, or its heartbeat could not be read: nothing is said.
    case unknown
    /// The session is starting, or started too recently for its runner to
    /// have answered yet.
    case starting
    /// The runner answers on this session: a fresh heartbeat, written since
    /// it started, ready, as this person.
    case answering(version: String?)
    /// The session has been up past the grace and no runner answers on it.
    case silent

    /// Where the runner writes its heartbeat, in the person's home.
    static let statusPath = "\(RunCodeContract.execDir)/status.json"
    /// A heartbeat older than this is a runner gone: it writes every poll,
    /// and /arc can take seconds to show a write.
    static let staleAfter: TimeInterval = 120
    /// How long a session may be up before its runner should have answered.
    static let startupGrace: TimeInterval = 180

    /// The heartbeat file, as far as it is needed; every field optional, so
    /// a newer runner's file reads the same.
    struct Status: Decodable, Equatable, Sendable {
        let ready: Bool?
        let watcher_version: String?
        let resolved_user: String?
        let heartbeat_at: String?

        /// The file's bytes read; nil when they are not whole JSON.
        static func read(_ data: Data) -> Status? {
            try? JSONDecoder().decode(Status.self, from: data)
        }
    }

    /// What `status` says of `session`, for `user`, at `now`.
    init(session: Session?, status: Status?, user: String, now: Date = Date()) {
        guard let session else { self = .unknown; return }
        switch ComputeState(configured: true, sessionStatus: session.status) {
        case .starting: self = .starting; return
        case .running: break
        default: self = .unknown; return
        }
        let started = SharedFormatters.isoDate(session.startedTime)
        if let status, let beat = status.heartbeat_at.flatMap(SharedFormatters.isoDate),
           status.ready != false,
           status.resolved_user.map({ $0.caseInsensitiveCompare(user) == .orderedSame }) ?? true,
           now.timeIntervalSince(beat) <= Self.staleAfter,
           started.map({ beat >= $0 }) ?? true {
            self = .answering(version: status.watcher_version)
            return
        }
        // With no start time, how long it has been up cannot be said, nor waited out.
        guard let started else { self = .unknown; return }
        self = now.timeIntervalSince(started) >= Self.startupGrace ? .silent : .starting
    }

    /// One sentence on the session's image and its runner, for the person
    /// and the assistants alike; empty when nothing is known.
    func said(image: String) -> String {
        let name = ComputeImageHistory.shortName(image)
        switch self {
        case .unknown:
            return ""
        case .starting:
            return String(localized: "The compute session is starting on \(name); Verbinal's runner has not answered on it yet.")
        case .answering(let version?):
            return String(localized: "The compute session runs \(name), and Verbinal's runner \(version) answers on it.")
        case .answering(nil):
            return String(localized: "The compute session runs \(name), and Verbinal's runner answers on it.")
        case .silent:
            return String(localized: "The compute session runs \(name), and Verbinal's runner does not answer on it: code and analyses sent to it are not run. Choose an image with the runner, such as verbinal-execution, in Settings ▸ AI Compute, then stop the session so the next one starts on it.")
        }
    }

    /// Its wire name, for `get_compute_state`; nil when nothing is known.
    var wireName: String? {
        switch self {
        case .unknown: nil
        case .starting: "starting"
        case .answering: "answering"
        case .silent: "silent"
        }
    }
}
