// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (AppSourcesOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore
import VerbinalKit

/// The app's other sources as events (plan 96 tier 4). What a service said is told only as a word the
/// catalogue lists (E5); the session an event belongs to is the cause's, the work under way when it
/// happened.
extension AgentEventFeed {
    static func occurrence(_ happening: AppHappening, at: Date, cause: Cause) -> Occurrence {
        let (name, data) = told(happening)
        let session: UUID? = switch happening {
        case .sessionEnding(let session, _): session
        default: cause.session
        }
        return Occurrence(name: name, data: data, session: session, at: at)
    }

    /// An event's name and data.
    static func told(_ happening: AppHappening) -> (String, [String: JSONValue]) {
        typealias Words = AppEventCatalogue
        switch happening {
        case .sessionStatus(let session, let type, let from, let to):
            var data = moved(from: from, to: to)
            data["session"] = .string(session)
            data["type"] = .string(Words.word(type, of: Words.sessionTypes, else: "other"))
            return ("session.status_changed", data)
        case .jobStatus(let job, let from, let to):
            var data = moved(from: from, to: to)
            data["job"] = .string(job)
            return ("job.status_changed", data)
        case .jobsEnded(let completed, let failed):
            return ("jobs.ended", ["completed": .int(completed), "failed": .int(failed)])
        case .computeState(let from, let to):
            return ("compute.state_changed", ["from": .string(from.rawValue), "to": .string(to.rawValue)])
        case .computeRunFinished(let execution, let status, let exitCode):
            let word = Words.word(status, of: Words.runStatuses, else: "error")
            var data: [String: JSONValue] = ["execution": .string(execution), "status": .string(word),
                                             "ok": .bool(word == "ok" && (exitCode ?? 0) == 0)]
            data["exitCode"] = exitCode.map(JSONValue.int)
            return ("compute.run_finished", data)
        case .searchFinished(let search, let tab, let outcome, let rows):
            var data: [String: JSONValue] = ["search": .int(search), "tab": .string(tab.rawValue),
                                             "outcome": .string(outcome.rawValue)]
            data["rows"] = rows.map(JSONValue.int)
            return ("search.finished", data)
        case .syncFinished(let imported, let sent, let failed, let found, let toChoose, let task, let seconds):
            var data: [String: JSONValue] = ["imported": .int(imported), "sent": .int(sent), "failed": .bool(failed),
                                             "found": .int(found), "toChoose": .int(toChoose), "seconds": .double(seconds)]
            data["task"] = task.map(JSONValue.int)
            return ("sync.finished", data)
        case .syncConflicts(let collection, let new, let waiting):
            return ("sync.conflict", ["collection": .string(collection), "new": .int(new), "waiting": .int(waiting)])
        case .screenChanged(let mode):
            return ("screen.changed", ["mode": .string(mode.rawValue)])
        case .windowChanged(let state):
            return ("window.changed", ["state": .string(state.rawValue)])
        case .viewerOpened(let viewer, let tab, let index):
            return ("viewer.opened", ["viewer": .string(viewer.rawValue), "tab": .string(tab.uuidString), "index": .int(index)])
        case .viewerClosed(let viewer, let tab):
            return ("viewer.closed", ["viewer": .string(viewer.rawValue), "tab": .string(tab.uuidString)])
        case .settingsChanged(let section):
            return ("settings.changed", ["section": .string(section.rawValue)])
        case .networkChanged(let online, let interface):
            let connectivity = online.map { $0 ? "online" : "offline" } ?? "unknown"
            return ("network.changed", ["connectivity": .string(connectivity),
                                        "interface": .string(Words.word(interface, of: Words.interfaces, else: "other"))])
        case .exportFinished(let bundle, let modules):
            return ("export.finished", ["bundle": .string(bundle), "modules": .int(modules)])
        case .sessionEnding(_, let secondsLeft):
            return ("agentSession.ending", ["secondsLeft": .int(secondsLeft)])
        }
    }

    /// A status's move, in the catalogue's words.
    private static func moved(from: String?, to: String?) -> [String: JSONValue] {
        typealias Words = AppEventCatalogue
        let now = to.map { Words.word($0, of: Words.platformStatuses, else: "unknown") } ?? "gone"
        var data: [String: JSONValue] = ["to": .string(now), "settled": .bool(Words.settledStatuses.contains(now))]
        data["from"] = from.map { .string(Words.word($0, of: Words.platformStatuses, else: "unknown")) }
        return data
    }
}
