// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit
import MCPCore

/// Returns a single prose blob orienting an agent to Verbinal's surface:
/// what the app does, what tools are available, what the proposal model
/// is, what's *not* on the menu.
///
/// The brief is static, embedded in source. Single source of truth — when
/// new tools land, edit the brief and the schema together.
struct DescribeAppTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        /// An area id from `list_apps`; nil for the whole-app brief.
        var app: String?
    }

    struct Output: Encodable, Sendable {
        /// The person's guide tools, before anything else about the app.
        var standingRules: [AIGuideSnapshot.StandingRule]? = nil
        let brief: String?
        let serverVersion: String
        /// The commit the build was made from ("+" when it had uncommitted
        /// changes), so a pass can say which build it tested.
        var buildCommit: String? = nil
        let app: ToolMap.Area?
        let tools: [ToolMap.Entry]?
        /// How long an allowed session lasts without a call, as the person
        /// set it (plan 34 S): "1 hour".
        var sessionEndsAfterIdle: String? = nil
        /// The caller's own connection (plan 52 C7); never another assistant's.
        var connection: Connection? = nil
        /// Other copies of Verbinal running here: a bridge reaches one (plan 84 D8).
        var otherVerbinals: [OtherVerbinal]? = nil

        struct Connection: Encodable, Sendable, Equatable {
            /// When it connected, ISO 8601.
            let since: String
            /// The Verbinal its bridge runs from; nil from a bridge older than 1.4.2.
            let bridgeVersion: String?
            /// The events its streams listen to now, the oldest first (plan 96).
            let listening: [String]

            init(_ connection: AssistantConnection) {
                since = connection.connected.ISO8601Format()
                bridgeVersion = connection.relay?.version
                listening = connection.listening.map(\.name)
            }
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "describe_app",
        description: "Get a prose overview of Verbinal's capabilities, tool surface, and proposal model — call this once at the start of a session; `serverVersion` and `buildCommit` say which build answers. It opens with the person's standing rules (`standingRules`: their own guide tools; call each for its whole text and follow it); `connection` says since when you are connected, which Verbinal your bridge runs from and the events you listen to; `otherVerbinals`, other copies of Verbinal running — yours may be an old one: ask the person to quit all but one. With `app` (an area id from list_apps), get that area's tools with a one-line summary each instead; `man` gives one tool's arguments.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "app": { "type": "string", "description": "An area id from list_apps, e.g. \"fits\"." }
          },
          "additionalProperties": false
        }
        """#
    )

    var published: @Sendable () async -> [ToolDefinitionWire] = { [] }
    /// The person's guide tools, read when asked.
    var standingRules: @Sendable () async -> [AIGuideSnapshot.StandingRule] = { [] }
    /// The person's idle time for a session, in minutes; nil when none applies.
    var sessionIdleMinutes: @Sendable () async -> Int? = { nil }
    /// A session's connection, as Connected Assistants has it.
    var connection: @Sendable (UUID) async -> AssistantConnection? = { _ in nil }
    /// The other copies of Verbinal running now.
    var otherVerbinals: @Sendable () async -> [OtherVerbinal]? = { await MainActor.run { OtherVerbinals.now() } }

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let commit = Bundle.main.infoDictionary?["VerbinalBuildCommit"] as? String
        guard let wanted = args.app?.trimmingCharacters(in: .whitespacesAndNewlines), !wanted.isEmpty else {
            let rules = await standingRules()
            let brief = [AIGuideSnapshot.briefSection(rules), Self.brief].compactMap { $0 }.joined(separator: "\n\n")
            var own: Output.Connection?
            if let session = context.session { own = await connection(session).map(Output.Connection.init) }
            return Output(standingRules: rules, brief: brief, serverVersion: version, buildCommit: commit,
                          app: nil, tools: nil,
                          sessionEndsAfterIdle: await sessionIdleMinutes().map(SessionApprovals.idleText),
                          connection: own, otherVerbinals: await otherVerbinals())
        }
        let tools = await published()
        let areas = ToolMap.areas(tools)
        guard let area = areas.first(where: { $0.id.caseInsensitiveCompare(wanted) == .orderedSame }) else {
            throw ToolFailureReason.invalidArgument(
                "no area \"\(wanted)\"; list_apps gives them: \(areas.map(\.id).joined(separator: ", "))")
        }
        return Output(brief: nil, serverVersion: version, buildCommit: commit, app: area,
                      tools: ToolMap.entries(inArea: area.id, tools), otherVerbinals: await otherVerbinals())
    }
}
