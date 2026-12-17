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

/// Plan 96 O6, tier 4: the platform's sessions and jobs as the person is notified of them and as
/// assistants are told. The world is the real Portal list and batch-job monitor, reading a platform
/// list served by `MockURLProtocol`, and the real session-log hub feeding a stream; the notifications
/// are heard where they are sent. Every word the platform could have written — a status it invents, a
/// type, a name — is planted as CANARY.
@MainActor
final class AppSourcesOracleTests: XCTestCase {

    // MARK: Histories

    enum Kind: String { case session, job }

    enum Step: CustomStringConvertible {
        /// A session or job appears on the platform, pending, of the type at this index.
        case launch(Kind, type: Int)
        /// The item at this index (among those listed) takes the status at this index.
        case move(item: Int, status: Int)
        /// Several jobs end between two reads, as a sweep does.
        case sweep(count: Int, failed: Int)
        case remove(item: Int)
        /// Verbinal reads the list: the Portal's sessions, then the batch jobs.
        case poll

        var description: String {
            switch self {
            case .launch(let kind, let type): "a \(kind.rawValue) of type \(AppSourcesOracleTests.types[type]) appears"
            case .move(let item, let status): "item \(item) is now \(AppSourcesOracleTests.statuses[status])"
            case .sweep(let count, let failed): "\(count) jobs end together, \(failed) failed"
            case .remove(let item): "item \(item) is gone"
            case .poll: "Verbinal reads the list"
            }
        }
    }

    struct History: CustomStringConvertible {
        let steps: [Step]
        var description: String { steps.map(\.description).joined(separator: "; ") }
    }

    /// What the platform says, as Skaha writes it, and one it might invent.
    nonisolated static let statuses = ["Pending", "Running", "Terminating", "Succeeded", "Completed", "Failed", "Error", "CANARY-status"]
    nonisolated static let types = ["notebook", "desktop", "carta", "contributed", "firefly", "CANARY-type"]

    static func step(_ listed: Int) -> Gen<Step> {
        var choices: [(weight: Int, gen: Gen<Step>)] = [
            (3, Gen.element(of: [Kind.session, .job]).flatMap { kind in
                Gen.int(0...(types.count - 1)).map { Step.launch(kind, type: $0) } }),
            (4, .constant(.poll)),
            (1, Gen.int(4...6).flatMap { count in Gen.int(0...count).map { Step.sweep(count: count, failed: $0) } }),
        ]
        if listed > 0 {
            choices += [(6, Gen.int(0...(listed - 1)).flatMap { item in
                            Gen.int(0...(statuses.count - 1)).map { Step.move(item: item, status: $0) } }),
                        (1, Gen.int(0...(listed - 1)).map(Step.remove))]
        }
        return .weighted(choices)
    }

    static func apply(_ listed: inout Int, _ step: Step) {
        switch step {
        case .launch: listed += 1
        case .sweep(let count, _): listed += count
        case .remove: listed = max(0, listed - 1)
        case .move, .poll: break
        }
    }

    static let histories: Gen<History> = Gen<[Step]>.history(2...24, from: 0, step: step, apply: apply).map(History.init)

    static func launches(_ kind: Kind, _ count: Int) -> [Step] { Array(repeating: .launch(kind, type: 0), count: count) }

    static let cases: [OracleCase<History>] = [
        OracleCase("a session comes up, and another fails to start",
                   History(steps: launches(.session, 2) + [.poll, .move(item: 0, status: 1), .move(item: 1, status: 5), .poll]),
                   reaches: ["a session ready", "a session failed"]),
        OracleCase("a session that started and failed between two reads",
                   History(steps: [.launch(.session, type: 2), .poll, .launch(.session, type: 3), .move(item: 1, status: 6), .poll]),
                   reaches: ["a session failed", "a session appeared"]),
        OracleCase("jobs end one by one, then many together",
                   History(steps: launches(.job, 2) + [.poll, .move(item: 0, status: 4), .move(item: 1, status: 6), .poll,
                                                       .sweep(count: 5, failed: 2), .poll]),
                   reaches: ["a job completed", "a job failed", "jobs ended together"]),
        OracleCase("a status the platform invents, and a type",
                   History(steps: [.launch(.session, type: 5), .poll, .move(item: 0, status: 7), .poll]),
                   reaches: ["an unknown status", "another type"]),
        OracleCase("deleted from the list",
                   History(steps: launches(.session, 1) + launches(.job, 1) + [.poll, .remove(item: 0), .remove(item: 0), .poll]),
                   reaches: ["gone"]),
        OracleCase("the first read is no news",
                   History(steps: [.launch(.session, type: 0), .move(item: 0, status: 1), .poll]),
                   reaches: ["a first read"]),
    ]

    // MARK: The laws

    static let e4 = OracleLaw(
        "E4",
        "What the person is told, an assistant can be told: every notification the app sends has an event.",
        authority: "Plan 96 E4, the person, 2026-12-16 (D1: all the app's events).",
        limits: ["Tier 4: the notifications of the Portal's sessions and the batch jobs; an export's, by its own test.",
                 "Told when Verbinal reads the platform's list, in the step that read it."])

    static let e2 = OracleLaw(
        "E2",
        "A subscriber gets exactly the events that match: here, each status that moved between two reads, once.",
        authority: "Plan 96 E2, the person, 2026-12-16.",
        limits: ["A move is what two reads of the list show: appeared, changed, or gone. What stood at the first read "
                 + "is not news, as for the notifications."])

    static let e5 = OracleLaw(
        "E5",
        "A payload holds ids, states, numbers and the app's own words, never text a service or another person wrote.",
        authority: "Plan 96 E5 and D6 (a), the person, 2026-12-16.",
        limits: ["A status or a type the platform gives that the catalogue does not list is told unknown, or other."])

    func testE4EveryNotificationHasItsEvent() async {
        await Oracle.run(Self.e4, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 80,
                         describe: \.description) { history, context in
            try await World(history).run(context, checking: .e4)
        }
    }

    func testE2EachMoveIsToldOnce() async {
        await Oracle.run(Self.e2, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 80,
                         describe: \.description) { history, context in
            try await World(history).run(context, checking: .e2)
        }
    }

    func testE5TheyHoldNoOutsideWords() async {
        await Oracle.run(Self.e5, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 80,
                         describe: \.description) { history, context in
            try await World(history).run(context, checking: .e5)
        }
    }

    // MARK: The world

    enum Checking { case e2, e4, e5 }

    /// What one read told: the notifications sent and the events.
    struct Told {
        var notices: [NotificationService.Notice] = []
        var events: [EventOccurrence] = []
    }

    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var notices: [NotificationService.Notice] = []
        func add(_ notice: NotificationService.Notice) { lock.withLock { notices.append(notice) } }
        func take() -> [NotificationService.Notice] { lock.withLock { defer { notices = [] }; return notices } }
    }

    struct Item {
        let id: String
        let kind: Kind
        let type: String
        var status: String
    }

    @MainActor
    final class World {
        let history: History
        let happenings = Observers<AppHappening>()
        let stream = AgentEventStream(capacity: 10_000, launch: "0000a4a4")
        let hub: AppEventHub
        let sessions: SessionListModel
        let jobs: HeadlessMonitorModel
        let heard = Heard()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sources-\(UUID().uuidString)")
        var platform: [Item] = []
        /// Each kind's statuses at the last read; nil before the first.
        var read: [Kind: [String: String]] = [:]
        var cursor: String?
        var made = 0

        init(_ history: History) {
            self.history = history
            let network = NetworkClient(session: MockURLProtocol.mockSession())
            sessions = SessionListModel(sessionService: SessionService(network: network), happenings: happenings)
            jobs = HeadlessMonitorModel(headlessService: HeadlessService(network: network), happenings: happenings)
            hub = AppEventHub(store: SessionLogStore(directory: directory),
                              sources: .init(requests: RequestLedger(), changes: ChangeLog(), decisions: DecisionLog(),
                                             happenings: happenings),
                              stream: stream,
                              header: { session, client in
                                  SessionLogHeader(session: session, client: client, opened: Date(), app: "?", buildCommit: nil,
                                                   macOS: "?", endpoints: [:], overridden: [], autoApply: false, signedIn: false)
                              })
        }

        func run(_ context: OracleContext, checking: Checking) async throws {
            let heard = self.heard
            let listening = NotificationService.sent.observe { heard.add($0) }
            defer {
                NotificationService.sent.stopObserving(listening)
                MockURLProtocol.requestHandler = nil
                sessions.stopPolling()
                try? FileManager.default.removeItem(at: directory)
            }
            for step in history.steps {
                switch step {
                case .launch(let kind, let type):
                    made += 1
                    platform.append(Item(id: "\(kind == .session ? "s" : "j")\(made)", kind: kind,
                                         type: kind == .job ? "headless" : AppSourcesOracleTests.types[type], status: "Pending"))
                case .move(let item, let status):
                    guard !platform.isEmpty else { continue }
                    platform[item % platform.count].status = AppSourcesOracleTests.statuses[status]
                case .sweep(let count, let failed):
                    // Started and ended between two reads: each settled since the last.
                    for index in 0..<count {
                        made += 1
                        platform.append(Item(id: "j\(made)", kind: .job, type: "headless",
                                             status: index < failed ? "Failed" : "Completed"))
                    }
                case .remove(let item):
                    guard !platform.isEmpty else { continue }
                    platform.remove(at: item % platform.count)
                case .poll:
                    let told = try await poll()
                    try check(told, checking, context)
                }
            }
        }

        /// Verbinal reads the list, as the Portal and the jobs monitor do; what it told.
        func poll() async throws -> Told {
            let body = try JSONSerialization.data(withJSONObject: platform.map { item -> [String: Any] in
                ["id": item.id, "userid": "CANARY-user", "image": "images.canfar.net/CANARY/x:1", "type": item.type,
                 "status": item.status, "name": "CANARY-name-\(item.id)", "startTime": "2026-12-16T10:00:00Z",
                 "expiryTime": "2026-12-20T10:00:00Z", "connectURL": "https://example.org/CANARY"]
            })
            MockURLProtocol.requestHandler = { request in
                (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
            }
            await sessions.loadSessions()
            sessions.stopPolling()
            await jobs.loadJobs()
            await hub.settle()
            let page = await stream.read(after: cursor, limit: 100_000) { _ in true }
            cursor = page.cursor
            return Told(notices: heard.take(), events: page.events)
        }

        func check(_ told: Told, _ checking: Checking, _ context: OracleContext) throws {
            defer {
                for kind in [Kind.session, .job] {
                    read[kind] = Dictionary(platform.filter { $0.kind == kind }.map { ($0.id, $0.status) },
                                            uniquingKeysWith: { _, last in last })
                }
            }
            reach(told, context)
            switch checking {
            case .e4: try AppSourcesOracleTests.checkE4(told)
            case .e2: try AppSourcesOracleTests.checkE2(told, expected: expected())
            case .e5: try AppSourcesOracleTests.checkE5(told)
            }
        }

        /// Each move since the last read, as the catalogue words it: "name|id|from|to|type".
        func expected() -> [String] {
            var moves: [String] = []
            for kind in [Kind.session, .job] {
                guard let before = read[kind] else { continue }
                let now = Dictionary(platform.filter { $0.kind == kind }.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
                for id in Set(before.keys).union(now.keys).sorted() where before[id] != now[id]?.status {
                    let type = kind == .session ? (now[id]?.type ?? types[id]).map(Self.typeWord) ?? "other" : "-"
                    moves.append([kind == .session ? "session.status_changed" : "job.status_changed", id,
                                  before[id].map(Self.statusWord) ?? "-", now[id].map { Self.statusWord($0.status) } ?? "gone",
                                  type].joined(separator: "|"))
                }
            }
            return moves.sorted()
        }

        /// Each session's type, once listed.
        var types: [String: String] = [:]

        static func statusWord(_ said: String) -> String {
            let word = said.lowercased()
            return AppEventCatalogue.platformStatuses.contains(word) ? word : "unknown"
        }
        static func typeWord(_ said: String) -> String {
            AppEventCatalogue.sessionTypes.contains(said) ? said : "other"
        }

        func reach(_ told: Told, _ context: OracleContext) {
            for item in platform where item.kind == .session { types[item.id] = item.type }
            if read[.session] == nil { context.reach("a first read") }
            for notice in told.notices {
                switch notice {
                case .sessionReady: context.reach("a session ready")
                case .sessionFailed: context.reach("a session failed")
                case .jobCompleted: context.reach("a job completed")
                case .jobFailed: context.reach("a job failed")
                case .jobsEnded: context.reach("jobs ended together")
                case .exportCompleted: break
                }
            }
            for event in told.events {
                if event.data["to"] == .string("unknown") { context.reach("an unknown status") }
                if event.data["to"] == .string("gone") { context.reach("gone") }
                if event.data["type"] == .string("other") { context.reach("another type") }
                if event.name == "session.status_changed", event.data["from"] == nil { context.reach("a session appeared") }
            }
        }
    }

    // MARK: The checks

    /// E4: each notification sent in a read has its event, told in that read.
    static func checkE4(_ told: Told) throws {
        func has(_ name: String, _ key: String, _ id: String, to words: Set<String>) -> Bool {
            told.events.contains { $0.name == name && $0.data[key] == .string(id) && words.contains($0.data["to"]?.text ?? "") }
        }
        for notice in told.notices {
            let found: Bool = switch notice {
            case .sessionReady(let id): has("session.status_changed", "session", id, to: ["running"])
            case .sessionFailed(let id): has("session.status_changed", "session", id, to: ["failed", "error"])
            case .jobCompleted(let id): has("job.status_changed", "job", id, to: ["completed", "succeeded"])
            case .jobFailed(let id): has("job.status_changed", "job", id, to: ["failed", "error"])
            case .jobsEnded(let completed, let failed):
                told.events.contains { $0.name == "jobs.ended" && $0.data == ["completed": .int(completed), "failed": .int(failed)] }
            case .exportCompleted(let bundle):
                told.events.contains { $0.name == "export.finished" && $0.data["bundle"] == .string(bundle) }
            }
            try Oracle.require(found, "The notification \(notice) has its event",
                               observed: told.events.map { "\($0.name) \($0.data)" }.joined(separator: "; "))
        }
    }

    /// E2: the moves told in a read are exactly those since the last.
    static func checkE2(_ told: Told, expected: [String]) throws {
        let moves = told.events.filter { $0.name == "session.status_changed" || $0.name == "job.status_changed" }.map { event in
            let id = event.data["session"]?.text ?? event.data["job"]?.text ?? "?"
            return [event.name, id, event.data["from"]?.text ?? "-", event.data["to"]?.text ?? "?",
                    event.data["type"]?.text ?? "-"].joined(separator: "|")
        }
        try Oracle.check(moves.sorted(), expected, "The statuses that moved since the last read, each once")
        for event in told.events where event.data["settled"] != nil {
            let to = event.data["to"]?.text ?? ""
            try Oracle.check(event.data["settled"], .bool(AppEventCatalogue.settledStatuses.contains(to)),
                             "\(event.name) to \(to) says whether it settled")
        }
    }

    /// E5: each event of the read holds its type's declared fields, of their kinds and words, and no CANARY.
    static func checkE5(_ told: Told) throws {
        for item in told.events {
            guard let type = AppEventCatalogue.catalogue.types.first(where: { $0.name == item.name }) else {
                return try Oracle.require(false, "Every event told is one of the catalogue's", observed: item.name)
            }
            let text = String(decoding: try JSONEncoder().encode(item.data), as: UTF8.self)
            try Oracle.require(!text.localizedCaseInsensitiveContains("canary"),
                               "\(item.name)'s data holds no word a person or a service wrote", observed: text)
            let declared = Set(type.fields.map(\.name))
            try Oracle.require(Set(item.data.keys).isSubset(of: declared), "\(item.name) holds only its declared fields",
                               observed: "\(Set(item.data.keys).subtracting(declared).sorted())")
            for field in type.fields {
                guard let value = item.data[field.name] else {
                    try Oracle.require(!field.required, "\(item.name) always has \(field.name)", observed: text)
                    continue
                }
                let fits: Bool = switch (field.kind, value) {
                case (.id, .string(let id)): !id.isEmpty && !id.contains(" ")
                case (.word(let words), .string(let word)): words.contains(word)
                case (.integer, .int), (.boolean, .bool): true
                case (.number, .int), (.number, .double): true
                default: false
                }
                try Oracle.require(fits, "\(item.name)'s \(field.name) is \(field.kind)", observed: "\(value)")
            }
        }
    }

    // MARK: Calibration

    func testTheChecksRejectWrongAnswers() throws {
        func event(_ name: String, _ data: [String: JSONValue]) -> EventOccurrence {
            EventOccurrence(token: 1, name: name, timestamp: Date(), data: data, session: nil)
        }
        let ready = event("session.status_changed", ["session": .string("s1"), "type": .string("notebook"),
                                                     "from": .string("pending"), "to": .string("running"), "settled": .bool(true)])
        XCTAssertNoThrow(try Self.checkE4(Told(notices: [.sessionReady(session: "s1")], events: [ready])))
        XCTAssertNotNil(Oracle.rejection { try Self.checkE4(Told(notices: [.sessionReady(session: "s1")], events: [])) },
                        "a notification without its event")
        XCTAssertNotNil(Oracle.rejection { try Self.checkE4(Told(notices: [.sessionFailed(session: "s1")], events: [ready])) },
                        "an event that says otherwise")
        XCTAssertNotNil(Oracle.rejection { try Self.checkE4(Told(notices: [.jobsEnded(completed: 2, failed: 1)], events: [])) },
                        "a sweep untold")

        let expected = ["session.status_changed|s1|pending|running|notebook"]
        XCTAssertNoThrow(try Self.checkE2(Told(events: [ready]), expected: expected))
        XCTAssertNotNil(Oracle.rejection { try Self.checkE2(Told(events: [ready, ready]), expected: expected) }, "twice")
        XCTAssertNotNil(Oracle.rejection { try Self.checkE2(Told(events: []), expected: expected) }, "missing")
        var unsettled = ready.data
        unsettled["settled"] = .bool(false)
        XCTAssertNotNil(Oracle.rejection { try Self.checkE2(Told(events: [event(ready.name, unsettled)]), expected: expected) },
                        "settled wrong")

        XCTAssertNoThrow(try Self.checkE5(Told(events: [ready])))
        var planted = ready.data
        planted["to"] = .string("CANARY-status")
        XCTAssertNotNil(Oracle.rejection { try Self.checkE5(Told(events: [event(ready.name, planted)])) }, "a word passed on")
        planted = ready.data
        planted["name"] = .string("x")
        XCTAssertNotNil(Oracle.rejection { try Self.checkE5(Told(events: [event(ready.name, planted)])) }, "a field undeclared")
    }
}

private extension JSONValue {
    var text: String? { if case .string(let text) = self { text } else { nil } }
}
