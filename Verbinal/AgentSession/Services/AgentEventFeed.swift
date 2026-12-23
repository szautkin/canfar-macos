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

/// What the session log's hub hears, as the events assistants are told (plan 96 tier 1). It keeps
/// each activity's last state, to tell a start, a pause, a resume and an end apart. Only ids, states,
/// numbers and the app's own words go in: never a name, a message, or what a service said (E5).
struct AgentEventFeed {
    struct Occurrence: Equatable {
        let name: String
        let data: [String: JSONValue]
        /// The assistant session whose work it was.
        let session: UUID?
        let at: Date
    }

    /// Each unfinished task's progress as last told.
    private var tasks: [Int: TaskProgress] = [:]
    /// Each unfinished task's kind, and the requests made for it so far, failed among them (plan 97 tier 2).
    private var kinds: [Int: TaskKind] = [:]
    private var requests: [Int: (made: Int, failed: Int)] = [:]
    /// The tool of each recent call, when it is one of Verbinal's own: a guide tool's name is the person's
    /// words (E5). The newest `remembered`, for requests a call's work makes after it answered.
    private var tools: [UUID: String] = [:]
    /// A ring once full: `oldest` is where the next goes.
    private var called: [UUID] = []
    private var oldest = 0
    static let remembered = 500
    static let ownTools = Set(AIGuideCatalog.allMappedToolNames)

    mutating func occurrences(for event: AppEventHub.Event) -> [Occurrence] {
        switch event {
        case .request(.finished(let record)):
            guard let outcome = record.outcome else { return [] }
            var data: [String: JSONValue] = [
                "request": .int(record.id), "service": .string(record.service.id), "outcome": .string(outcome.rawValue),
                "failed": .bool(outcome.isFailure && outcome != .cancelled), "seconds": .double(record.seconds()),
                "startedBy": .string(record.startedBy.rawValue),
            ]
            data["status"] = record.status.map(JSONValue.int)
            data["error"] = record.errorCode.map(JSONValue.int)
            Self.link(record.cause, into: &data)
            data["tool"] = record.cause.call.flatMap { tools[$0] }.map(JSONValue.string)
            if let task = record.cause.task, let kind = kinds[task] {
                data["taskKind"] = .string(kind.rawValue)
                let failed = data["failed"] == .bool(true)
                requests[task, default: (0, 0)].made += 1
                if failed { requests[task, default: (0, 0)].failed += 1 }
            }
            return [Occurrence(name: "request.finished", data: data, session: record.cause.session,
                               at: record.finished ?? Date())]
        case .request(.serviceFailing(let service, let last)):
            var data: [String: JSONValue] = ["service": .string(service.id), "request": .int(last.id)]
            data["status"] = last.status.map(JSONValue.int)
            data["error"] = last.errorCode.map(JSONValue.int)
            return [Occurrence(name: "service.failing", data: data, session: nil, at: last.finished ?? Date())]
        case .request(.serviceRecovered(let service, let record)):
            return [Occurrence(name: "service.recovered", data: ["service": .string(service.id), "request": .int(record.id)],
                               session: nil, at: record.finished ?? Date())]
        case .request(.started):
            return []
        case .task(let task):
            return activity(task).map { [$0] } ?? []
        case .change(let change):
            var data: [String: JSONValue] = [
                "change": .string(change.id.uuidString), "kind": .string(change.kind), "verb": .string(change.verb),
                "outcome": .string(change.outcome.rawValue), "seconds": .double(change.seconds),
                "startedBy": .string(change.startedBy.rawValue),
            ]
            data["task"] = change.task.map(JSONValue.int)
            Self.link(change.cause, into: &data)
            return [Occurrence(name: "change.made", data: data, session: change.cause.session, at: change.finished)]
        case .decision(let decision):
            var data: [String: JSONValue] = ["rule": .string(decision.rule.rawValue),
                                             "startedBy": .string(decision.startedBy.rawValue)]
            Self.link(decision.cause, into: &data)
            var told = [Occurrence(name: "decision.made", data: data, session: decision.cause.session, at: decision.at)]
            if let state = Self.signin(after: decision.rule) {
                told.append(Occurrence(name: "signin.changed", data: ["state": .string(state.rawValue)], session: nil,
                                       at: decision.at))
            }
            return told
        case .proposal(let entry):
            return [Self.proposal(entry)]
        case .auth(.signedIn):
            return [Occurrence(name: "signin.changed", data: ["state": .string(AppEventCatalogue.SigninState.signedIn.rawValue)],
                               session: nil, at: Date())]
        case .auth(.signedOut):
            return [Occurrence(name: "signin.changed", data: ["state": .string(AppEventCatalogue.SigninState.signedOut.rawValue)],
                               session: nil, at: Date())]
        case .happening(let happening, let at, let cause):
            return [Self.occurrence(happening, at: at, cause: cause)]
        case .callBegan(_, let call, let tool):
            self.called(call, tool)
            return []
        case .opened, .callEnded, .closed, .note, .settled:
            return []
        }
    }

    // MARK: Each source

    /// A call began: its requests name its tool (plan 97 tier 2).
    mutating func called(_ call: UUID, _ tool: String) {
        guard Self.ownTools.contains(tool) else { return }
        guard tools.updateValue(tool, forKey: call) == nil else { return }
        guard called.count == Self.remembered else { return called.append(call) }
        tools[called[oldest]] = nil
        called[oldest] = call
        oldest = (oldest + 1) % Self.remembered
    }

    /// A start, a pause, a resume or an end: by the task's progress, and what it was before.
    private mutating func activity(_ task: TrackedTask) -> Occurrence? {
        let before = tasks[task.id]
        let name: String
        if task.isFinished {
            tasks[task.id] = nil
            name = "activity.finished"
        } else {
            tasks[task.id] = task.progress
            kinds[task.id] = task.kind
            switch (before, task.progress) {
            case (nil, _): name = "activity.started"
            case (.running?, .paused): name = "activity.paused"
            case (.paused?, .running): name = "activity.resumed"
            default: return nil
            }
        }
        var data: [String: JSONValue] = [
            "task": .int(task.id), "kind": .string(task.kind.rawValue), "progress": .string(task.progress.rawValue),
            "startedBy": .string(task.startedBy.rawValue),
        ]
        data["done"] = task.done.map(JSONValue.int)
        data["total"] = task.total.map(JSONValue.int)
        if name == "activity.paused" || name == "activity.resumed" { data["by"] = task.pause.map { .string($0.by.rawValue) } }
        if name == "activity.finished" {
            let made = requests.removeValue(forKey: task.id) ?? (0, 0)
            kinds[task.id] = nil
            data["seconds"] = .double(task.elapsed())
            data["requests"] = .int(made.made)
            data["failedRequests"] = .int(made.failed)
        }
        Self.link(task.cause, into: &data)
        let at = switch name {
        case "activity.started": task.started
        case "activity.finished": task.finished ?? Date()
        default: task.pause?.at ?? Date()
        }
        return Occurrence(name: name, data: data, session: task.cause.session, at: at)
    }

    private static func proposal(_ entry: AgentEventEntry) -> Occurrence {
        let name: String
        var data: [String: JSONValue]
        switch entry.event {
        case .proposalArrived(let id, let kind, let origin):
            name = "proposal.arrived"
            data = ["proposal": .string(id.uuidString), "kind": .string(kind), "origin": .string(origin)]
        case .proposalApplied(let id, let kind, let by):
            name = "proposal.applied"
            data = ["proposal": .string(id.uuidString), "kind": .string(kind), "appliedBy": .string(by.rawValue)]
        case .proposalRejected(let id, let kind):
            name = "proposal.rejected"
            data = ["proposal": .string(id.uuidString), "kind": .string(kind)]
        case .proposalWithdrawn(let id, let kind):
            name = "proposal.withdrawn"
            data = ["proposal": .string(id.uuidString), "kind": .string(kind)]
        case .proposalFailed(let id, let kind):
            name = "proposal.failed"
            data = ["proposal": .string(id.uuidString), "kind": .string(kind)]
        case .proposalExpired(let id, let kind):
            name = "proposal.expired"
            data = ["proposal": .string(id.uuidString), "kind": .string(kind)]
        case .hintsDismissed(let set, let how):
            name = "hints.dismissed"
            data = ["set": .string(set), "how": .string(how)]
        }
        return Occurrence(name: name, data: data, session: entry.session, at: entry.occurredAt)
    }

    /// What a decision about the sign-in says of it.
    static func signin(after rule: Decision.Rule) -> AppEventCatalogue.SigninState? {
        switch rule {
        case .signedInAgain: .renewed
        case .signInLost: .expired
        case .signInKept: .offline
        case .appliedAtOnce, .heldForPerson, .retried, .notRetried, .stoppedWaiting, .serviceMoved, .syncWoken: nil
        }
    }

    /// The ids `cause` links to, as the session log links them: the call, the proposal being applied,
    /// and the task it ran in, unless the data already names its task.
    private static func link(_ cause: Cause, into data: inout [String: JSONValue]) {
        data["call"] = cause.call.map { .string($0.uuidString) }
        data["proposal"] = cause.proposal.map { .string($0.uuidString) }
        if data["task"] == nil { data["task"] = cause.task.map(JSONValue.int) }
    }
}
