// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Side-effect events the agent surface needs to observe — most often
/// the resolution of proposals it submitted.
///
/// The session log's hub hears it and tells it to assistants as events
/// (`AgentEventStream`, plan 96), which `list_events` reads.
public enum AgentEvent: Sendable, Equatable {
    /// A proposal arrived in the user's strip. Carries the proposal id
    /// + kind so the agent can correlate against its own submission.
    case proposalArrived(id: UUID, kind: String, originKind: String)
    /// A proposal was applied, and by whom.
    case proposalApplied(id: UUID, kind: String, by: ApplyActor)
    case proposalRejected(id: UUID, kind: String)
    case proposalWithdrawn(id: UUID, kind: String)
    case proposalFailed(id: UUID, kind: String)
    /// A proposal waited out `PendingProposal.lifetime` unapplied.
    case proposalExpired(id: UUID, kind: String)
    /// The last hint of a set an assistant showed on the interface went —
    /// `how`: closed, timedOut, escape, screenChanged, … (plan 27), so a tour
    /// can wait on the person's reading.
    case hintsDismissed(set: String, how: String)
}

/// One event, as it is told.
public struct AgentEventEntry: Sendable, Equatable {
    public let occurredAt: Date
    public let event: AgentEvent
    /// The assistant session whose proposal it is; nil for the person's and the app's (plan 96).
    public let session: UUID?

    public init(occurredAt: Date, event: AgentEvent, session: UUID? = nil) {
        self.occurredAt = occurredAt
        self.event = event
        self.session = session
    }
}

/// Where what became of proposals and hints is told, as it happens.
///
/// It keeps no history of its own, as `ChangeLog` keeps none: the session
/// log and the event stream, which hear it, keep what they need. An event is
/// told before `append` returns, so one owner's are heard in its order.
public final class EventLog: Sendable {
    public let observers = Observers<AgentEventEntry>()

    public init() {}

    public func append(_ event: AgentEvent, session: UUID? = nil, at date: Date = Date()) {
        observers.notify(AgentEventEntry(occurredAt: date, event: event, session: session))
    }
}
