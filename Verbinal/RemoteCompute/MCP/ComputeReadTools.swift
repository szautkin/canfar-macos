// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Where remote compute stands, and the code sent to it — what the Remote
/// Compute screen shows a person.

// MARK: - get_compute_state

struct GetComputeStateTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable, Equatable {
        /// notSetUp, stopped, starting, notReady, running, stopping or failed.
        let state: String
        /// Why it is not ready — its image cannot be pulled — when it is not.
        let problem: String?
        let configured: Bool
        /// What a session launches from and at, as configured.
        let image: String?
        let cores: Int
        let ram: Int
        let sessionId: String?
        let sessionStatus: String?
        let startedAt: String?
        let uptimeMinutes: Int?
        let note: String?
        /// What the session on the account runs and has, as list_sessions
        /// reports it — the platform can grant less than asked.
        let sessionImage: String?
        let sessionCores: String?
        let sessionRam: String?
        /// How the live session differs from the settings above, and what
        /// takes the settings; nil when it matches.
        let drift: String?
        /// Whether Verbinal's runner answers on the live session (plan 62):
        /// starting, answering or silent; nil with none live, or unread.
        let runner: String?
        /// The live session's image and its runner, in a sentence.
        let runnerSaid: String?
        /// Whether Spec Viewer's CANFAR analyses can run on the image (plan
        /// 55): ready, blocked with what each needs, unverified with why, or
        /// checking; nil where there are none (not set up, or iOS).
        var analyses: String?

        init(_ snapshot: ComputeSnapshot, now: Date = Date()) {
            let config = snapshot.configuration
            let session = snapshot.session
            func given(_ text: String?) -> String? {
                let trimmed = text?.trimmingCharacters(in: .whitespaces)
                return trimmed?.isEmpty == false ? trimmed : nil
            }
            state = snapshot.state.rawValue
            problem = snapshot.problem
            configured = config.isConfigured
            image = config.isConfigured ? config.image : nil
            cores = config.cores
            ram = config.ram
            sessionId = session?.id
            sessionStatus = session?.status
            startedAt = given(session?.startedTime)
            uptimeMinutes = ComputeState.uptime(startedAt: session?.startedTime, now: now).map { Int($0 / 60) }
            note = Self.note(configured: config.isConfigured, hasSession: session != nil)
            sessionImage = given(session?.containerImage)
            sessionCores = given(session?.cpuAllocated)
            sessionRam = given(session?.memoryAllocated)
            drift = snapshot.drift.map { "\($0.sentence) run_code goes to it as it is; stop_compute (the person approves), then run_code or start_compute, starts one with the settings." }
            runner = snapshot.runnerSaid == nil ? nil : snapshot.runner.wireName
            runnerSaid = snapshot.runnerSaid
        }

        private static func note(configured: Bool, hasSession: Bool) -> String? {
            switch (configured, hasSession) {
            case (true, _): return nil
            case (false, false):
                return "Not set up: a compute image is chosen in Settings ▸ AI Compute (open_settings section aiCompute); the Remote Compute screen (navigate_to remoteCompute) explains what it takes."
            case (false, true):
                return "Not set up in this app, but a compute session is on the person's account — left from another install or from before a reinstall, and still holding their cores. They can stop it on the Remote Compute screen, or you can propose stop_compute. Running code needs a compute image in Settings ▸ AI Compute first."
            }
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_compute_state",
        description: "Whether remote compute (run_code) is set up, and the state of its session on the user's CANFAR account: notSetUp, stopped, starting, notReady (the session cannot start — `problem` says why, such as an image CANFAR cannot pull; stop_compute it), running, stopping or failed — with the image and size it launches at (image, cores, ram) and, while there is a session, what it actually runs and has (sessionImage, sessionCores, sessionRam, as list_sessions reports them; the platform can grant less than asked) and how long it has been up. `drift` says how a live session differs from the settings — an older image, fewer cores or less RAM — since a session keeps what it started with and run_code reuses it. `runner` says whether Verbinal's runner — what takes code and analyses from the inbox — answers on the live session: starting, answering, or silent (its image has none, or it stopped: nothing sent there runs, and run_code and the analyses are refused until the person chooses another image in Settings ▸ AI Compute and the session is stopped); `runnerSaid` says it with the image, as the person reads it. `analyses` says whether Spec Viewer's CANFAR analyses can run on the image: ready; blocked: what each needs; unverified, and why (the first analysis checks it in its own request; get_compute_env has the report, verify_compute_env checks now); or checking. The same status the Remote Compute screen shows.",
        schema: #"""
        { "type": "object", "properties": {}, "additionalProperties": false }
        """#
    )

    let snapshot: @Sendable () async throws -> ComputeSnapshot
    /// Where the analyses stand; nil where there are none.
    var analyses: @Sendable () async -> String? = { nil }

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        do {
            var output = Output(try await snapshot())
            output.analyses = await analyses()
            return output
        } catch let reason as ToolFailureReason {
            throw reason
        } catch {
            throw ToolFailureReason.backendError(error.localizedDescription)
        }
    }
}

// MARK: - list_compute_runs

/// The analysis of Verbinal's a run is for, as the run's tools say it.
struct ComputeRunAnalysis: Encodable, Sendable, Equatable {
    let id: String
    let runID: String
    let workdir: String

    init?(_ run: ComputeRun) {
        guard let purpose = run.purpose else { return nil }
        id = purpose.analysis
        runID = purpose.runID
        workdir = purpose.workdir
    }
}

struct ListComputeRunsTool: JSONReadTool {
    /// How much of each run's code is quoted; the rest is counted.
    static let previewLength = 400

    struct Args: Decodable, Sendable {
        var limit: Int?
    }

    struct Output: Encodable, Sendable {
        let total: Int
        let runs: [Entry]
    }

    struct Entry: Encodable, Sendable, Equatable {
        let executionId: String
        /// agent or user.
        let author: String
        let language: String
        let submittedAt: String
        /// running while it is out; then ok, error, timeout, noResult or notSent.
        let status: String
        let exitCode: Int?
        let durationMs: Int?
        let finishedAt: String?
        /// The image the code ran on; absent for runs from before it was kept.
        let image: String?
        /// The analysis it ran, when it is one of Verbinal's (plan 55): its id,
        /// and its run's id and folder from the person's home.
        let analysis: ComputeRunAnalysis?
        let codePreview: String
        let codeLength: Int

        init(_ run: ComputeRun) {
            executionId = run.id
            author = run.author.rawValue
            language = run.language
            submittedAt = run.submittedAt.formatted(.iso8601)
            status = run.state
            exitCode = run.exitCode
            durationMs = run.durationMs
            finishedAt = run.finishedAt.map { $0.formatted(.iso8601) }
            image = run.image
            analysis = ComputeRunAnalysis(run)
            codePreview = String(run.code.prefix(ListComputeRunsTool.previewLength))
            codeLength = run.code.count
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_compute_runs",
        description: "The code sent to remote compute from this app, newest first — by an assistant through run_code or by the person from the Remote Compute screen: who sent it (agent or user), the language, when, and its status (running while it is out; then ok, error, timeout, noResult or notSent), the image it ran on, with the start of the code. A run of one of Verbinal's analyses says which (`analysis`: its id, and its run's id and folder); its code is the stub that calls Verbinal's package. Fetch a run's output with run_code_output(execution_id).",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "limit": { "type": "integer", "minimum": 1, "maximum": 50, "description": "How many (default 10)." }
          },
          "additionalProperties": false
        }
        """#
    )

    let runs: @Sendable () async throws -> [ComputeRun]

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let all = try await runs()
        let limit = min(max(args.limit ?? 10, 1), ComputeRunStore.maxRuns)
        return Output(total: all.count, runs: all.prefix(limit).map(Entry.init))
    }
}
