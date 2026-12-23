// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

final class EventLogTests: XCTestCase {

    /// What `log` tells from here on, in order.
    private func heard(from log: EventLog) -> Locked<[AgentEventEntry]> {
        let told = Locked([AgentEventEntry]())
        log.observers.observe { told.value.append($0) }
        return told
    }

    private func proposal(kind: String = "k", session: UUID? = nil) -> PendingProposal {
        PendingProposal(toolName: "test_tool", kind: kind, summary: "s", payload: Data("{}".utf8), origin: .user,
                        session: session)
    }

    func testAnEventIsToldBeforeAppendReturnsAsItHappened() {
        let log = EventLog()
        let told = heard(from: log)
        let session = UUID(), at = Date(timeIntervalSince1970: 1_790_000_000)
        log.append(.hintsDismissed(set: "tour", how: "closed"), session: session, at: at)
        XCTAssertEqual(told.value, [AgentEventEntry(occurredAt: at, event: .hintsDismissed(set: "tour", how: "closed"), session: session)])
        log.append(.hintsDismissed(set: "tour", how: "escape"), at: at)
        XCTAssertEqual(told.value.map(\.session), [session, nil])
    }

    /// Every outcome a proposal can have is told once, after its arrival, with the session whose it is.
    func testTheStoreTellsEachTurnOfAProposalsLifeInOrder() async {
        let log = EventLog()
        let told = heard(from: log)
        let store = InMemoryProposalStore(eventLog: log)
        let session = UUID()
        var expected: [AgentEvent] = []
        for kind in ["applied", "rejected", "withdrawn", "failed"] {
            let one = proposal(kind: kind, session: session)
            _ = await store.enqueue(one)
            expected.append(.proposalArrived(id: one.id, kind: kind, originKind: AuditOrigin.from(.user).tag))
            switch kind {
            case "applied":
                let done = await store.markApplied(one.id, by: .person)
                XCTAssertTrue(done)
                expected.append(.proposalApplied(id: one.id, kind: kind, by: .person))
            case "rejected":
                let done = await store.markRejected(one.id)
                XCTAssertTrue(done)
                expected.append(.proposalRejected(id: one.id, kind: kind))
            case "withdrawn":
                let done = await store.withdraw(one.id)
                XCTAssertTrue(done)
                expected.append(.proposalWithdrawn(id: one.id, kind: kind))
            default:
                let done = await store.markApplyFailed(one.id, reason: "no")
                XCTAssertTrue(done)
                expected.append(.proposalFailed(id: one.id, kind: kind))
            }
        }
        XCTAssertEqual(told.value.map(\.event), expected)
        XCTAssertEqual(Set(told.value.map(\.session)), [session])
    }

    /// Plan 15 S2 (QA H7): the applied event says who applied it, so a
    /// person's click and auto-apply are told apart without timing.
    func testTheAppliedEventSaysWhoAppliedIt() async {
        let log = EventLog()
        let told = heard(from: log)
        let store = InMemoryProposalStore(eventLog: log)
        for actor in ApplyActor.allCases {
            let one = proposal(kind: actor.rawValue)
            _ = await store.enqueue(one)
            _ = await store.markApplied(one.id, by: actor)
        }
        let applied = told.value.compactMap { entry -> ApplyActor? in
            if case .proposalApplied(_, _, let actor) = entry.event { return actor }
            return nil
        }
        XCTAssertEqual(applied, ApplyActor.allCases)
    }
}
