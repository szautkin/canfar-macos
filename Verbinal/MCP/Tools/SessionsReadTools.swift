// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - list_sessions

struct ListSessionsTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let sessions: [Item]
        /// The apps running in desktops, each under its desktop's session id.
        var desktopApps: [App] = []
        struct App: Encodable, Sendable, Equatable {
            /// The desktop's session id.
            let session: String
            /// Its own id: `delete_session`'s `app`.
            let app: String
            let name: String?
            let image: String?
            let status: String?
        }
        struct Item: Encodable, Sendable {
            let id: String
            let name: String
            let type: String
            let status: String
            let image: String
            let connectURL: String
            let startedTime: String
            let expiresTime: String
            let memoryAllocated: String
            let memoryUsage: String
            let cpuAllocated: String
            let cpuUsage: String
            let gpuAllocated: String
            /// What the status leaves out — `get_session` on a session still
            /// Pending once its container has started (plan 17 A5, QA N10);
            /// of an ended one, that it holds no work and how it goes.
            var note: String?
            /// Past its expiry time: CANFAR ended it, and lists it as Failed until it is deleted.
            var expired: Bool?
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_sessions",
        description: "List the user's interactive Skaha sessions (notebook/desktop/firefly/carta/contributed) as CANFAR lists them — pending, running, or ended — and in `desktopApps` the apps running in their desktops, each under its desktop's session id, with its own `app` id (`delete_session` with both stops one app). CANFAR ends a session at its expiry time and lists it as Failed until it is deleted: such a session has `expired: true`, and an ended one a `note` — it holds no work, and delete_session removes it with no permission needed. Headless jobs are listed by list_headless_jobs.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    /// The sessions and the desktops' apps, as at one moment.
    let fetch: @Sendable () async throws -> ([SessionOut], [ListedSession])

    init(fetch: @escaping @Sendable () async throws -> ([SessionOut], [ListedSession])) {
        self.fetch = fetch
    }

    init(fetchAll: @escaping @Sendable () async throws -> [SessionOut],
         fetchApps: @escaping @Sendable () async throws -> [ListedSession] = { [] }) {
        fetch = { (try await fetchAll(), try await fetchApps()) }
    }

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        do {
            let (raw, listed) = try await fetch()
            let apps = listed.compactMap { listed -> Output.App? in
                guard let app = listed.appid else { return nil }
                return .init(session: listed.id, app: app, name: listed.name, image: listed.image, status: listed.status)
            }
            return Output(sessions: raw.map { Self.item($0) }, desktopApps: apps)
        } catch {
            throw SessionFailure.reason(error)
        }
    }

    /// One session as the session tools give it.
    static func item(_ s: SessionOut, now: Date = Date()) -> Output.Item {
        var item = Output.Item(
            id: s.id, name: s.name, type: s.type,
            status: s.status, image: s.image,
            connectURL: s.connectURL,
            startedTime: s.startedTime,
            expiresTime: s.expiresTime,
            memoryAllocated: s.memoryAllocated,
            memoryUsage: s.memoryUsage,
            cpuAllocated: s.cpuAllocated,
            cpuUsage: s.cpuUsage,
            gpuAllocated: s.gpuAllocated
        )
        // An expired session read as Failed, and nothing said how it goes (the person, 2026-11-21).
        item.note = SessionLife.note(status: s.status, expiresTime: s.expiresTime, now: now)
        item.expired = SessionLife.hasEnded(s.status) && SessionLife.isExpired(s.expiresTime, now: now) ? true : nil
        return item
    }
}

// MARK: - get_session

struct GetSessionTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let id: String
    }

    typealias Output = ListSessionsTool.Output.Item

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_session",
        description: "Look up one session by id. Returns the same shape as list_sessions[i]; a session still `Pending` whose container has already started carries a `note` saying so — CANFAR says Pending until the session is ready. An ended one says so in its `note`, and an expired one has `expired: true`: delete_session removes it with no permission needed.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": { "id": { "type": "string" } },
          "additionalProperties": false
        }
        """#
    )

    let fetchAll: @Sendable () async throws -> [SessionOut]
    /// The session's Kubernetes events, read only for a Pending session.
    var events: (@Sendable (_ id: String) async throws -> String)?

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let all: [SessionOut]
        do {
            all = try await fetchAll()
        } catch {
            throw SessionFailure.reason(error)
        }
        guard let match = all.first(where: { $0.id == args.id }) else {
            throw ToolFailureReason.unknownTarget("session \(args.id)")
        }
        var item = ListSessionsTool.item(match)
        if match.status.caseInsensitiveCompare("Pending") == .orderedSame, let events,
           let text = try? await events(match.id), KubernetesEvents.containerStarted(text) {
            item.note = "Its container has started; CANFAR says Pending until the session is ready, and Running soon after."
        }
        return item
    }
}

// MARK: - list_session_types

struct ListSessionTypesTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let types: [String]
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_session_types",
        description: "Static list of supported interactive session types: notebook, desktop, firefly, carta, contributed.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        Output(types: SessionTypeNames.interactive)
    }
}

// MARK: - list_recent_launches

struct ListRecentLaunchesTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let entries: [Entry]
        struct Entry: Encodable, Sendable {
            let id: String
            let name: String
            let type: String
            let image: String
            let project: String
            let resourceType: String
            /// Omitted when `resourceType` is "flexible" — those launches
            /// don't pin specific values, and the persisted `0/0/0`
            /// sentinels were misleading agents into reading them as
            /// "user wanted zero cores".
            let cores: Int?
            let ram: Int?
            let gpus: Int?
            let launchedAtISO: String
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_recent_launches",
        description: "Recent session launches (most-recent first). Useful for re-launching a session with the same params.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let snapshot: @Sendable () async -> [RecentLaunchOut]

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        let entries = await snapshot().map { launch -> Output.Entry in
            let isFixed = launch.resourceType == .fixed
            return Output.Entry(
                id: launch.id, name: launch.name, type: launch.type,
                image: launch.image, project: launch.project,
                resourceType: launch.resourceType.rawValue,
                cores: isFixed ? launch.cores : nil,
                ram:   isFixed ? launch.ram   : nil,
                gpus:  isFixed ? launch.gpus  : nil,
                launchedAtISO: launch.launchedAt.formatted(.iso8601)
            )
        }
        return Output(entries: entries)
    }
}

// MARK: - DTOs

struct SessionOut: Sendable {
    let id: String
    let name: String
    let type: String
    let status: String
    let image: String
    let connectURL: String
    let startedTime: String
    let expiresTime: String
    let memoryAllocated: String
    let memoryUsage: String
    let cpuAllocated: String
    let cpuUsage: String
    let gpuAllocated: String
}

struct RecentLaunchOut: Sendable {
    let id: String
    let name: String
    let type: String
    let image: String
    let project: String
    let resourceType: ResourceType
    let cores: Int
    let ram: Int
    let gpus: Int
    let launchedAt: Date
}

/// Why a session listing failed, as a tool says it: a refused sign-in is
/// told from any other failure by its status, not by its words.
enum SessionFailure {
    static func reason(_ error: any Error, doing what: String? = nil) -> ToolFailureReason {
        switch error {
        case let failure as ToolFailureReason: return failure
        case NetworkError.unauthorized, NetworkError.httpError(401, _), NetworkError.httpError(403, _): return .authRequired
        case NetworkError.httpError(let code, let body) where NetworkError.isAnonymousRefusal(code, body): return .authRequired
        default: return .backendError([what, errorWords(error)].compactMap { $0 }.joined(separator: ": "))
        }
    }
}
