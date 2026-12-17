// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension MCPBridgeService {
    // MARK: - Per-connection capability bag

    /// The bridge needs concrete proposal/budget instances per connection.
    /// Subclassing the actor for tests would be awkward; instead, the
    /// caller injects them through `init(router:identity:services:approval:)`,
    /// so the bridge can never be served in an unconfigured state.
    public struct PerConnectionServices: Sendable {
        public let proposals: any ProposalStore
        public let budget: ProposalBudget
        /// The app's events (plan 96); nil tells none.
        public let eventStream: AgentEventStream?
        /// The kinds of event there are: with the stream, the Events
        /// extension is offered (plan 96 tier 2).
        public let eventCatalogue: EventCatalogue?
        /// How often its streams' heartbeats come, and its pollers poll.
        public let eventTiming: EventTiming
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
                    eventStream: AgentEventStream? = nil,
                    eventCatalogue: EventCatalogue? = nil,
                    eventTiming: EventTiming = .standard,
                    recorder: (any AgentSessionRecorder)? = nil,
                    gate: (any AgentSessionGate)? = nil,
                    continuity: (any AgentSessionContinuity)? = nil) {
            self.proposals = proposals
            self.budget = budget
            self.eventStream = eventStream
            self.eventCatalogue = eventCatalogue
            self.eventTiming = eventTiming
            self.recorder = recorder
            self.gate = gate
            self.continuity = continuity
        }
    }
}
