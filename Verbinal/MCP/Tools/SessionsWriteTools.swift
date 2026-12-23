// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - launch_session

/// Launch a Skaha session. Always proposal-gated — sessions consume
/// real cores/RAM/GPU resources and the proposal strip's confirmation
/// is the user's only safety against an agent typo.
struct LaunchSessionTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let type: String
        let name: String
        let image: String
        var cores: Int?
        var ram: Int?
        var gpus: Int?
        var cmd: String?
    }

    struct Payload: Codable, Sendable {
        let type: String
        let name: String
        let image: String
        let cores: Int
        let ram: Int
        let gpus: Int
        let cmd: String?
    }

    /// What the platform offers in GPUs, from the context the app has; nil
    /// when it has none yet, and Skaha judges (plan 41).
    var offer: @Sendable () async -> GPUOffer? = { nil }

    let definition = AIToolDefinition.withStaticSchema(
        name: "launch_session",
        description: "Launch a new Skaha science-platform session. Type ∈ {notebook, desktop, firefly, carta, contributed}. The `image` MUST be a value returned by `list_session_images` for this user — hand-typed strings (e.g. 'images.canfar.net/skaha/notebook:latest') WILL fail with HTTP 400 'unknown or private image'. BEFORE picking an image when the user has tooling needs, call `find_images_with_packages(...)` — most catalogue images have a cached package manifest, and choosing the right pre-baked image up-front beats `pip install --user`-ing inside the running session. SCHEDULING: cores/ram/gpus default to 2/8/0 if omitted, which can sit in Pending for many minutes under cluster load; pass `cores: 1, ram: 1` for fastest start (typically <60s on a warm node) when you're iterating or smoke-testing. GPUS: `gpus` is 0, or one of the counts the platform offers (its context's options; get_platform_load's `gpu` says how many are free and the most per session), as on the launch form's Advanced tab.",
        schema: #"""
        {
          "type": "object",
          "required": ["type", "name", "image"],
          "properties": {
            "type":  { "type": "string", "enum": [\#(SessionTypeNames.schemaList(SessionTypeNames.interactive))] },
            "name":  { "type": "string", "minLength": 1, "maxLength": 63, "description": "Letters, digits and '-', at most 63 characters." },
            "image": { "type": "string", "minLength": 1 },
            "cores": { "type": "integer", "minimum": 1 },
            "ram":   { "type": "integer", "minimum": 1 },
            "gpus":  { "type": "integer", "minimum": 0, "description": "0, or one of the counts the platform offers." },
            "cmd":   { "type": "string" }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard SessionTypeNames.interactive.contains(args.type) else {
            throw ToolFailureReason.invalidArgument("type must be one of \(SessionTypeNames.interactive.joined(separator: ", "))")
        }
        if let problem = SessionNameRule.problem(args.name) { throw ToolFailureReason.invalidArgument(problem) }
        if args.image.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ToolFailureReason.invalidArgument("image is empty: list_session_images lists them")
        }
        let cores = args.cores ?? 2
        let ram = args.ram ?? 8
        let gpus = args.gpus ?? 0
        // 0, or one of the counts the context offers, as on the Advanced tab (plan 42).
        if gpus > 0, let offer = await offer() {
            guard offer.offersAny else { throw ToolFailureReason.invalidArgument("This platform offers no GPUs.") }
            guard offer.allows(gpus) else {
                throw ToolFailureReason.invalidArgument("gpus \(gpus) is not offered: 0, or one of \(offer.described).")
            }
        }
        let summary = "Launch \(args.type) '\(args.name)' (\(cores) cores, \(ram) GB" +
                      (gpus == 1 ? ", 1 GPU" : gpus > 1 ? ", \(gpus) GPUs" : "") +
                      ") — image: \(args.image)"
        return try ProposalPlan.encoding(
            kind: "launch_session",
            summary: summary,
            payload: Payload(
                type: args.type, name: args.name, image: args.image,
                cores: cores, ram: ram, gpus: gpus, cmd: args.cmd
            )
        )
    }
}

struct LaunchSessionApplier: ResultReportingApplier {
    let kind = "launch_session"
    /// Launches it on the activity bar; given `checkFirst`, finds the session
    /// of its name the platform already lists instead (`SessionLaunches`).
    let launch: @Sendable (_ params: SessionLaunchParams, _ checkFirst: Bool) async throws -> SessionLaunches.Launched
    let recentLaunchStore: RecentLaunchStore
    let activity: AgentActivityStore

    /// What a failed launch leaves to check: it may have been made all the same.
    static let checkAdvice = "it may have been made all the same: list_sessions shows whether it was, and applying it again looks first and launches nothing if it was"

    /// Launches it, and answers the session's id: what the assistant made
    /// (plan 30 A6). Tried again after it failed, it looks first (W4).
    func applyReturningResult(_ proposal: PendingProposal) async throws -> Data {
        let payload = try JSONDecoder().decode(LaunchSessionTool.Payload.self, from: proposal.payload)
        let params = SessionLaunchParams(
            type: payload.type, name: payload.name, image: payload.image,
            cores: payload.cores, ram: payload.ram, gpus: payload.gpus,
            cmd: payload.cmd, registryUsername: nil, registrySecret: nil
        )
        let checkFirst = ApplyAttempt.isRetry
        let launched: SessionLaunches.Launched
        do {
            // 3-minute deadline. Skaha session-create is normally
            // < 30s but can stall under cluster pressure; bounded
            // wait ensures the applier emits a terminal event
            // either way.
            let launch = launch
            launched = try await withApplierTimeout(seconds: 180, label: "launch_session") {
                try await launch(params, checkFirst)
            }
        } catch let error as ProposalApplyError {
            throw ProposalApplyError.backendError("\(error.message) — \(Self.checkAdvice)")
        } catch {
            throw ProposalApplyError.backendError("launch failed: \(error.localizedDescription) — \(Self.checkAdvice)")
        }
        // Stash a RecentLaunch entry so the user sees this agent
        // launch alongside their own recents (with the wand badge in
        // commit 2). Without this the launch only appears in the live
        // session list and disappears after the session ends.
        let attribution = AgentAttribution.from(proposal: proposal)
        let launch = RecentLaunch(
            name: payload.name,
            type: payload.type,
            image: payload.image,
            imageLabel: payload.image,
            project: ImageParser.parse(RawImage(id: payload.image, types: [])).project,
            resourceType: "fixed",
            cores: payload.cores,
            ram: payload.ram,
            gpus: payload.gpus,
            launchedAt: Date(),
            agentAttribution: attribution
        )
        await MainActor.run {
            recentLaunchStore.save(launch)
            activity.append(.applied(proposal: proposal, kind: kind))
        }
        let extra = launched.alreadyMade
            ? AutoAppliedAck.Extra.unchanged(id: launched.id, "the last attempt failed, but CANFAR had made it all the same: \(launched.id); nothing new was launched")
            : AutoAppliedAck.Extra(id: launched.id)
        return (try? JSONEncoder().encode(extra)) ?? Data()
    }
}

// MARK: - delete_session (destructive)

struct DeleteSessionTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    struct Args: Decodable, Sendable {
        let id: String
        var app: String?
    }

    struct Payload: Codable, Sendable {
        let id: String
        /// One desktop app to stop, instead of the whole session.
        var app: String?
        /// The session had already ended — failed, expired, completed — when
        /// asked: removing it stops no work, so it needs no permission.
        var ended: Bool?
    }

    /// What CANFAR lists under an id, asked before anything is proposed.
    enum Lookup: Sendable, Equatable {
        /// Pending or running: deleting it stops work.
        case live
        /// Ended, with its status and what is said of it.
        case ended(status: String, expired: Bool)
        /// Not on the account: a typo, or a session already gone.
        case notListed
        /// Not asked: signed out, or no answer. As live, to be safe.
        case unknown
    }

    /// The session `id` as CANFAR lists it now.
    var lookup: @Sendable (_ id: String) async -> Lookup = { _ in .unknown }

    let definition = AIToolDefinition.withStaticSchema(
        name: "delete_session",
        description: "End a Skaha session by id, whatever its type — notebook, desktop, carta, firefly, contributed or a headless job, running or finished. Ending a desktop stops its apps too. To stop one app in a desktop, pass the desktop's `id` and the app's `app` id (list_sessions lists them in `desktopApps`). The platform is asked afterwards whether it is gone: CANFAR answers a delete it could not make as it does one it made, so a session still running fails the apply with that said. A session that has ended — failed, expired (CANFAR lists it as Failed until it is deleted) or completed — holds no work: deleting it applies at once, with no permission needed. An id CANFAR does not list is refused.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": {
            "id": { "type": "string", "description": "The session's id — for a desktop app, its desktop's." },
            "app": { "type": "string", "description": "A desktop app's own id, to stop only that app." }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let id = try sessionID(args.id)
        let app = (args.app?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
        let found = await lookup(id)
        if found == .notListed {
            // It waited in Pending to be refused there (QA 79, 79-K-4).
            throw ToolFailureReason.unknownTarget("No session \(id) on the account: list_sessions lists them")
        }
        if let app {
            return try ProposalPlan.encoding(kind: "delete_session", summary: "Stop desktop app \(app) of session \(id)",
                                             payload: Payload(id: id, app: app))
        }
        switch found {
        case .notListed, .live, .unknown:
            return try ProposalPlan.encoding(kind: "delete_session", summary: "Terminate session \(id)",
                                             payload: Payload(id: id))
        case .ended(let status, let expired):
            return try ProposalPlan.encoding(
                kind: "delete_session",
                summary: "Delete session \(id), \(expired ? "expired" : status.lowercased()): it holds no work",
                payload: Payload(id: id, ended: true))
        }
    }
}

/// Deletes through `SessionActions`, as the Portal does, so the delete is
/// on the activity bar as the assistant's.
struct DeleteSessionApplier: ProposalApplier {
    let kind = "delete_session"
    let delete: @Sendable (_ id: String, _ app: String?) async throws -> Void
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(DeleteSessionTool.Payload.self, from: proposal.payload)
        do {
            try await delete(payload.id, payload.app)
        } catch is NoSuchSession where ApplyAttempt.isRetry {
            // Tried again after it failed, and gone: the first one took (plan
            // 30 W4). A first delete of an id the platform does not list is
            // still refused — a typo or a stale id (QA N20).
        } catch is NoSuchDesktopApp where ApplyAttempt.isRetry && payload.app != nil {
            // The same, of one app.
        } catch let failure as ProposalApplyError {
            throw failure
        } catch {
            throw ProposalApplyError.backendError("delete failed: \(error.localizedDescription)")
        }
        await MainActor.run {
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

// MARK: - delete_sessions_bulk (destructive)

/// Terminate multiple Skaha sessions in one call. Same endpoint per
/// id as `delete_session`, but fires the deletes in parallel and
/// reports per-id outcomes — closes the "I have N zombie pending
/// jobs, want one call to nuke them all" friction that the
/// 2026-05-13 QA report documented (5 stuck Pending jobs from a
/// scheduling-stress test).
///
/// Partial-success semantics, not all-or-nothing: every id is
/// attempted, the output reports which succeeded and which failed
/// with the reason. Bulk tools that abort on first failure end up
/// worse than a loop of single calls because they leave the user
/// with an opaque partial-cleanup state.
struct DeleteSessionsBulkTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    struct Args: Decodable, Sendable {
        let ids: [String]
    }

    struct Payload: Codable, Sendable {
        let ids: [String]
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "delete_sessions_bulk",
        description: "Terminate up to 50 Skaha sessions (interactive OR headless) in parallel as one proposal envelope. Partial-success: every id is attempted; output reports `succeeded[]` + `failed[{id, error}]` so a single zombie that's already gone doesn't block the rest. Use this for zombie-cleanup after a launch-storm or to free quota slots after a stress test.",
        schema: #"""
        {
          "type": "object",
          "required": ["ids"],
          "properties": {
            "ids": {
              "type": "array",
              "items": { "type": "string", "minLength": 1 },
              "minItems": 1,
              "maxItems": 50
            }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        // Trim each id and drop empties — whitespace-only strings
        // are never valid Skaha session ids and would 404 on
        // delete, so catching them at the boundary is cleaner than
        // burning a network call per blank.
        let cleaned = args.ids
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var seen = Set<String>()
        let unique = cleaned.filter { seen.insert($0).inserted }
        guard !unique.isEmpty else {
            throw ToolFailureReason.invalidArgument("ids is empty after deduplication / dropping blanks")
        }
        guard unique.count <= 50 else {
            throw ToolFailureReason.invalidArgument("ids count \(unique.count) exceeds 50-per-call cap")
        }
        return try ProposalPlan.encoding(
            kind: "delete_sessions_bulk",
            summary: "Terminate \(unique.count) session\(unique.count == 1 ? "" : "s")",
            payload: Payload(ids: unique)
        )
    }
}

/// Deletes through `SessionActions` — in parallel, every id attempted
/// whatever the others do, as one task on the activity bar that names the
/// ones that failed.
struct DeleteSessionsBulkApplier: ResultReportingApplier {
    let kind = "delete_sessions_bulk"
    /// The reason for each id that failed.
    let deleteAll: @Sendable (_ ids: [String]) async -> [String: String]
    let activity: AgentActivityStore

    /// Answers which ids went and why each other did not; all failing fails the apply.
    func applyReturningResult(_ proposal: PendingProposal) async throws -> Data {
        let payload = try JSONDecoder().decode(DeleteSessionsBulkTool.Payload.self, from: proposal.payload)
        // Wrapped in `withApplierTimeout` so the bulk never silently hangs
        // (F-2026-05-13-A protection).
        let deleteAll = deleteAll
        let ids = payload.ids
        let reasons = try await withApplierTimeout(seconds: 180, label: "delete_sessions_bulk") {
            await deleteAll(ids)
        }
        let succeeded = ids.filter { reasons[$0] == nil }
        let failed = ids.compactMap { id in reasons[id].map { AutoAppliedAck.FailedItem(id: id, error: $0) } }
        if succeeded.isEmpty, let first = failed.first {
            throw ProposalApplyError.backendError("none of \(ids.count) sessions was deleted: \(first.error)")
        }
        await MainActor.run {
            activity.append(.applied(proposal: proposal, kind: kind))
        }
        let extra = AutoAppliedAck.Extra(succeeded: succeeded, failed: failed.isEmpty ? nil : failed)
        return (try? JSONEncoder().encode(extra)) ?? Data()
    }
}
