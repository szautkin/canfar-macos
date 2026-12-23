// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import OracleKit
import VerbinalKit
import XCTest
@testable import Verbinal

/// Plan 96 part G: whatever the app can say has an event, and an event's data only grows. A new source,
/// notification, kind of work or rule without its event fails here.
@MainActor
final class AgentEventsGuardrailTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    private func source(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The names of the cases declared at `indent` in `text`, from the line `from` to the line `to`,
    /// several to a line or one.
    private func cases(in text: String, from: String, to: String, indent: String) throws -> [String] {
        let lines = text.components(separatedBy: "\n")
        let start = try XCTUnwrap(lines.firstIndex { $0.contains(from) }, "\(from) is in the source")
        let end = try XCTUnwrap(lines[start...].firstIndex { $0.hasPrefix(to) }, "\(from) ends")
        return lines[start..<end].flatMap { line -> [String] in
            guard line.hasPrefix(indent + "case ") else { return [] }
            // Without the associated values and a comment, the names are what the commas part.
            var names = "", depth = 0
            for character in line.dropFirst(indent.count + 5) {
                if character == "(" { depth += 1 } else if character == ")" { depth -= 1 } else if depth == 0 { names.append(character) }
            }
            return (names.components(separatedBy: "//").first ?? "").split(separator: ",").map {
                String($0.trimmingCharacters(in: .whitespaces).prefix { $0.isLetter || $0.isNumber || $0 == "_" })
            }.filter { !$0.isEmpty }
        }
    }

    /// One of each happening, with the platform's words planted as CANARY.
    static let happenings: [AppHappening] = [
        .sessionStatus(session: "s1", type: "CANARY", from: "CANARY", to: nil),
        .jobStatus(job: "j1", from: "Pending", to: "CANARY"),
        .jobsEnded(completed: 4, failed: 1),
        .computeState(from: .starting, to: .notReady),
        .computeRunFinished(execution: "r1", status: "CANARY", exitCode: 2),
        .searchFinished(search: 1, tab: .form, outcome: .completed, rows: 12),
        .syncFinished(imported: 1, sent: 2, failed: true, found: 1, toChoose: 3, task: 7, seconds: 2.5),
        .syncConflicts(collection: "research", new: 1, waiting: 2),
        .screenChanged(mode: .remoteCompute),
        .windowChanged(.minimized),
        .viewerOpened(.cube, tab: UUID(), index: 0),
        .viewerClosed(.fits, tab: UUID()),
        .settingsChanged(.aiCompute),
        .networkChanged(online: nil, interface: "CANARY"),
        .exportFinished(bundle: "Verbinal-Export-2026-12-16_101500", modules: 2),
        .sessionEnding(session: UUID(), secondsLeft: 240),
    ]

    func testEveryHappeningIsAnEventOfTheCatalogueInItsWordsOnly() throws {
        let declared = try cases(in: try source("Verbinal/Helpers/AppHappening.swift"), from: "enum AppHappening:", to: "}",
                             indent: "    ")
        let sampled = Self.happenings.map { "\($0)".prefix { $0 != "(" } }.map(String.init)
        XCTAssertEqual(sampled, declared, "every case of AppHappening is sampled here, in its order")
        var names: [String] = []
        for happening in Self.happenings {
            let told = AgentEventFeed.occurrence(happening, at: Date(), cause: Cause())
            names.append(told.name)
            let event = EventOccurrence(token: 1, name: told.name, timestamp: told.at, data: told.data, session: told.session)
            XCTAssertNoThrow(try AppSourcesOracleTests.checkE5(AppSourcesOracleTests.Told(events: [event])), "\(happening)")
        }
        XCTAssertEqual(Set(names), Set(AppEventCatalogue.sources.map(\.name)), "every type of the sources is told by a happening")
    }

    func testEverySourceOfTheHubIsToldOrTheBridges() throws {
        let declared = try cases(in: try source("Verbinal/AgentSession/Services/AppEventHub.swift"), from: "enum Event: Sendable {",
                             to: "    }", indent: "        ")
        // Told as events by the feed; the session log's own, which are not events.
        let told = ["request", "change", "decision", "proposal", "task", "auth", "happening"]
        let bridges = ["opened", "callBegan", "callEnded", "closed", "note", "settled"]
        XCTAssertEqual(Set(declared), Set(told + bridges),
                       "a new source of the hub is told as events by AgentEventFeed, or named here as the log's own")
    }

    func testEveryNotificationIsHeardAndHasItsEvent() throws {
        let text = try source("Verbinal/Helpers/NotificationService.swift")
        let sends = text.components(separatedBy: "    static func send").dropFirst()
        XCTAssertEqual(sends.count, 6, "each notification sent")
        for body in sends {
            let name = body.prefix { $0 != "(" }
            let end = body.range(of: "\n    }\n").map { body[..<$0.lowerBound] } ?? body[...]
            XCTAssertTrue(end.contains("sent.notify("), "send\(name) tells `sent`, so its event can be checked (E4)")
        }
        // Each notice's event, by the E4 check's own matching.
        let notices: [NotificationService.Notice] = [.jobCompleted(job: "j"), .jobFailed(job: "j"),
                                                     .jobsEnded(completed: 1, failed: 0), .sessionReady(session: "s"),
                                                     .sessionFailed(session: "s"), .exportCompleted(bundle: "b")]
        for notice in notices {
            XCTAssertNotNil(Oracle.rejection { try AppSourcesOracleTests.checkE4(.init(notices: [notice])) },
                            "\(notice): the check knows what its event is")
        }
    }

    func testEveryKindOfWorkAndEveryRuleHasItsWord() throws {
        let catalogue = AppEventCatalogue.catalogue
        for name in ["activity.started", "activity.paused", "activity.resumed", "activity.finished"] {
            let kind = try XCTUnwrap(catalogue.types.first { $0.name == name }?.fields.first { $0.name == "kind" })
            XCTAssertEqual(kind.kind, .word(TaskKind.allCases.map(\.rawValue)), name)
        }
        let rule = try XCTUnwrap(catalogue.types.first { $0.name == "decision.made" }?.fields.first { $0.name == "rule" })
        XCTAssertEqual(rule.kind, .word(Decision.Rule.allCases.map(\.rawValue)))
        let states = try XCTUnwrap(catalogue.types.first { $0.name == "compute.state_changed" }?.fields.first { $0.name == "to" })
        XCTAssertEqual(states.kind, .word(ComputeState.allCases.map(\.rawValue)), "every state of Remote Compute")
    }

    /// The platform's words the events tell, written here: the sources' oracle reads the catalogue's
    /// own, so a word dropped from it would change both alike.
    func testThePlatformsWordsAreAllThere() {
        XCTAssertEqual(AppEventCatalogue.platformStatuses,
                       ["pending", "running", "terminating", "succeeded", "completed", "failed", "error"])
        XCTAssertEqual(AppEventCatalogue.settledStatuses, ["running", "succeeded", "completed", "failed", "error", "gone"])
        XCTAssertEqual(AppEventCatalogue.sessionTypes,
                       ["notebook", "desktop", "carta", "headless", "contributed", "firefly", "desktop-app", "other"])
    }

    /// The spec's rule for a subscription that outlives the list it came from: a type's fields are
    /// never removed or retyped, nor made optional or required. Types and fields may be added.
    func testTheCatalogueOnlyGrows() {
        var now: [String: [String: String]] = [:]
        for type in AppEventCatalogue.catalogue.types {
            now[type.name] = Dictionary(uniqueKeysWithValues: type.fields.map { field in
                (field.name, "\(Self.signature(field.kind))\(field.required ? "" : "?")")
            })
        }
        for (name, fields) in Self.kept {
            guard let today = now[name] else { XCTFail("\(name) is gone"); continue }
            for (field, kept) in fields {
                guard let found = today[field] else { XCTFail("\(name).\(field) is gone"); continue }
                XCTAssertEqual(found, kept, "\(name).\(field): kept as it was")
            }
        }
        let unkept = Set(now.keys).subtracting(Self.kept.keys).sorted()
        let lines = unkept.map { name in
            let fields = (now[name] ?? [:]).sorted { $0.key < $1.key }.map { "\"\($0.key)\": \"\($0.value)\"" }
            return "        \"\(name)\": [\(fields.isEmpty ? ":" : fields.joined(separator: ", "))],"
        }
        XCTAssertTrue(unkept.isEmpty, "add the new types to `kept`:\n" + lines.joined(separator: "\n"))
    }

    /// A kind in words: a word field's words may grow, so only its kind is kept.
    static func signature(_ kind: EventField.Kind) -> String {
        switch kind {
        case .id: "id"
        case .word: "word"
        case .integer: "integer"
        case .number: "number"
        case .boolean: "boolean"
        }
    }

    /// Every type's fields as they were, by name: kind, and `?` when a field may be absent.
    static let kept: [String: [String: String]] = [
        "activity.finished": ["by": "word?", "call": "id?", "done": "integer?", "failedRequests": "integer", "kind": "word", "progress": "word", "proposal": "id?", "requests": "integer", "seconds": "number", "startedBy": "word", "task": "integer", "total": "integer?"],
        "activity.paused": ["by": "word?", "call": "id?", "done": "integer?", "kind": "word", "progress": "word", "proposal": "id?", "startedBy": "word", "task": "integer", "total": "integer?"],
        "activity.resumed": ["by": "word?", "call": "id?", "done": "integer?", "kind": "word", "progress": "word", "proposal": "id?", "startedBy": "word", "task": "integer", "total": "integer?"],
        "activity.started": ["by": "word?", "call": "id?", "done": "integer?", "kind": "word", "progress": "word", "proposal": "id?", "startedBy": "word", "task": "integer", "total": "integer?"],
        "agentSession.ending": ["secondsLeft": "integer"],
        "change.made": ["call": "id?", "change": "id", "kind": "id", "outcome": "word", "proposal": "id?", "seconds": "number", "startedBy": "word", "task": "integer?", "verb": "id"],
        "compute.run_finished": ["execution": "id", "exitCode": "integer?", "ok": "boolean", "status": "word"],
        "compute.state_changed": ["from": "word", "to": "word"],
        "decision.made": ["call": "id?", "proposal": "id?", "rule": "word", "startedBy": "word", "task": "integer?"],
        "export.finished": ["bundle": "id", "modules": "integer"],
        "hints.dismissed": ["how": "word", "set": "id"],
        "job.status_changed": ["from": "word?", "job": "id", "settled": "boolean", "to": "word"],
        "jobs.ended": ["completed": "integer", "failed": "integer"],
        "network.changed": ["connectivity": "word", "interface": "word"],
        "proposal.applied": ["appliedBy": "word", "kind": "id", "proposal": "id"],
        "proposal.arrived": ["kind": "id", "origin": "id", "proposal": "id"],
        "proposal.expired": ["kind": "id", "proposal": "id"],
        "proposal.failed": ["kind": "id", "proposal": "id"],
        "proposal.rejected": ["kind": "id", "proposal": "id"],
        "proposal.withdrawn": ["kind": "id", "proposal": "id"],
        "request.finished": ["call": "id?", "error": "integer?", "failed": "boolean", "outcome": "word", "proposal": "id?", "request": "integer", "seconds": "number", "service": "id", "startedBy": "word", "status": "integer?", "task": "integer?", "taskKind": "word?", "tool": "id?"],
        "screen.changed": ["mode": "word"],
        "search.finished": ["outcome": "word", "rows": "integer?", "search": "integer", "tab": "word"],
        "service.failing": ["error": "integer?", "request": "integer", "service": "id", "status": "integer?"],
        "service.recovered": ["request": "integer", "service": "id"],
        "session.status_changed": ["from": "word?", "session": "id", "settled": "boolean", "to": "word", "type": "word"],
        "settings.changed": ["section": "word"],
        "signin.changed": ["state": "word"],
        "sync.conflict": ["collection": "id", "new": "integer", "waiting": "integer"],
        "sync.finished": ["failed": "boolean", "found": "integer", "imported": "integer", "seconds": "number", "sent": "integer", "task": "integer?", "toChoose": "integer"],
        "verbinal.back": [:],
        "verbinal.closed": [:],
        "viewer.closed": ["tab": "id", "viewer": "word"],
        "viewer.opened": ["index": "integer", "tab": "id", "viewer": "word"],
        "window.changed": ["state": "word"],
    ]
}
