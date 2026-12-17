// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (AppEventsOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore
import VerbinalKit

/// The app's events, read with a cursor (plan 96 tier 1): the same stream and catalogue the MCP Events
/// extension serves, for every client. A read can wait for its first event instead of polling.
///
/// Its class is `proposalLifecycle`, not `read`: the router answers a read asked again with the same
/// arguments from the call still running, and what this one answers depends on the session asking.
struct ListEventsTool: AITool {
    static let verbClass: VerbClass = .proposalLifecycle
    static let agentSafe: Bool = true

    /// Verbinal answers every call within 45 s (`RequestTimeout.answer`); a wait ends before that.
    static let maxWait = 40.0
    static let maxEvents = 200

    struct Args: Decodable, Sendable {
        var events: [String]?
        var arguments: [String: JSONValue]?
        var cursor: String?
        var wait_seconds: Double?
        var max_events: Int?
        var describe: Bool?
    }

    struct Page: Encodable, Sendable {
        let events: [Item]
        let cursor: String
        let truncated: Bool
        let hasMore: Bool
        struct Item: Encodable, Sendable {
            let eventId: String
            let name: String
            let timestamp: String
            let data: [String: JSONValue]
        }
    }

    struct Types: Encodable, Sendable {
        let types: [Item]
        struct Item: Encodable, Sendable {
            let name: String
            let description: String
            let arguments: JSONValue
            let data: JSONValue
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_events",
        description: "What happens in Verbinal, as events, read with a cursor. The ends to wait on: a run_code run's (compute.run_finished, by `execution`), a sync's, an export's, a search's (sync.finished, export.finished, search.finished), a platform session's or batch job's status (session.status_changed, job.status_changed), a line of the activity bar (activity.*), your proposals' (proposal.*), a hint set gone (hints.dismissed: a tour can wait on the person's reading), your session's idle end coming (agentSession.ending). Also Remote Compute's state, the screen, the viewers, Settings, the network, the sign-in, services failing, changes and the app's decisions. request.finished, each request to CADC, CANFAR or another service, is for diagnosing: many a minute while a sync runs; filter it (failedOnly, service). `describe: true` lists every event, its arguments and its data. Name the events you want (or a family as `proposal.*`; none: all) and filter them with `arguments` (`mine` is true by default for requests, activity, changes, proposals and searches: what your own calls caused). Pass back the `cursor` each answer gives to read on: each event once, in order; `truncated` says some were missed (Verbinal restarted, or they are too old), `hasMore` to read again at once. No cursor reads from the oldest kept; `now` from this moment. `wait_seconds` (up to 40) waits for the first matching event instead of polling: for a run_code run, `events` [\"compute.run_finished\"] and `arguments` {\"execution\": its id}, then run_code_output once. Data are ids, states and numbers: names and messages through the tools (get_session_log about: an id).",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "events": { "type": "array", "items": { "type": "string" }, "description": "Event names, or families as request.*. Absent: every event." },
            "arguments": { "type": "object", "description": "Filters the named events take, as describe lists them: {\"service\": \"cadc-tap\", \"failedOnly\": true}." },
            "cursor": { "type": "string", "description": "The cursor the last answer gave; `now` to start from this moment. Absent: from the oldest event kept." },
            "wait_seconds": { "type": "number", "minimum": 0, "maximum": 40, "description": "Wait up to this long for the first matching event. 0 (the default) answers at once." },
            "max_events": { "type": "integer", "minimum": 1, "maximum": 200, "description": "At most this many events (default 50); hasMore says there are more." },
            "describe": { "type": "boolean", "description": "true: answer with the events there are, their arguments and data, instead of reading them." }
          },
          "additionalProperties": false
        }
        """#
    )

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try JSONDecoder().decode(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        let catalogue = AppEventCatalogue.catalogue
        if args.describe == true {
            // What it can read: the bridge's own events are told only on a stream (plan 96 tier 3).
            return Self.encode(Types(types: catalogue.types.filter(\.kept).map {
                Types.Item(name: $0.name, description: $0.description, arguments: $0.inputSchema, data: $0.payloadSchema)
            }))
        }
        let wait = args.wait_seconds ?? 0
        guard (0...Self.maxWait).contains(wait) else {
            return .failed(.invalidArgument("wait_seconds is 0 to \(Int(Self.maxWait)): Verbinal answers every call within 45 s."))
        }
        let limit = args.max_events ?? 50
        guard (1...Self.maxEvents).contains(limit) else {
            return .failed(.invalidArgument("max_events is 1 to \(Self.maxEvents)."))
        }
        let filter: @Sendable (EventOccurrence) -> Bool
        do {
            let types = try catalogue.select(args.events)
            filter = try catalogue.filter(types, arguments: args.arguments ?? [:], session: context.session)
        } catch let problem as EventReadError {
            return .failed(.invalidArgument("\(problem.description) describe: true lists each event and its arguments."))
        } catch {
            return .failed(.invalidArgument(errorWords(error)))
        }
        guard let stream = context.eventStream else {
            return .failed(.backendError("Verbinal tells no events on this connection."))
        }
        let cursor = args.cursor == "now" ? stream.cursor(at: await stream.head) : args.cursor
        let page = await stream.read(after: cursor, limit: limit, waiting: wait, matching: filter)
        return Self.encode(Page(
            events: page.events.map {
                Page.Item(eventId: stream.eventID($0), name: $0.name, timestamp: $0.timestampText, data: $0.data)
            },
            cursor: page.cursor, truncated: page.truncated, hasMore: page.hasMore))
    }

    private static func encode(_ value: some Encodable) -> ToolResult {
        do {
            return .data(try JSONEncoder().encode(value))
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}
