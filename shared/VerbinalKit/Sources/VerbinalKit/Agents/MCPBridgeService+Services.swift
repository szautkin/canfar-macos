// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension MCPBridgeService {
    /// What it takes to offer events: none of the three works alone.
    public struct EventsOffer: Sendable {
        public let stream: AgentEventStream
        /// The kinds of event there are (plan 96 tier 2).
        public let catalogue: EventCatalogue
        /// How often its streams' heartbeats come, and its pollers poll.
        public let timing: EventTiming

        public init(stream: AgentEventStream, catalogue: EventCatalogue, timing: EventTiming = .standard) {
            self.stream = stream
            self.catalogue = catalogue
            self.timing = timing
        }
    }

    // MARK: - Per-connection capability bag

    /// The bridge needs concrete proposal/budget instances per connection.
    /// Subclassing the actor for tests would be awkward; instead, the
    /// caller injects them through `init(router:identity:services:approval:)`,
    /// so the bridge can never be served in an unconfigured state.
    public struct PerConnectionServices: Sendable {
        public let proposals: any ProposalStore
        public let budget: ProposalBudget
        /// The app's events (plan 96): the Events extension is offered; nil
        /// tells none.
        public let events: EventsOffer?
        /// Where this session's log is kept (plan 23); nil keeps none.
        public let recorder: (any AgentSessionRecorder)?
        /// Whether the person has allowed the session (plan 25); nil lets
        /// every call through.
        public let gate: (any AgentSessionGate)?
        /// Which session a relay's reconnection continues (plan 34 S); nil
        /// makes every connection a new session.
        public let continuity: (any AgentSessionContinuity)?

        public init(proposals: any ProposalStore,
                    budget: ProposalBudget,
                    events: EventsOffer? = nil,
                    recorder: (any AgentSessionRecorder)? = nil,
                    gate: (any AgentSessionGate)? = nil,
                    continuity: (any AgentSessionContinuity)? = nil) {
            self.proposals = proposals
            self.budget = budget
            self.events = events
            self.recorder = recorder
            self.gate = gate
            self.continuity = continuity
        }
    }
}
