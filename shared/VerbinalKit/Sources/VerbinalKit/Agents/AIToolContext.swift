// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What a tool gets when it's invoked. Keeps tools testable: instead of
/// reaching into singletons, every dependency arrives here, so unit
/// tests inject in-memory or stub implementations.
public struct AIToolContext: Sendable {
    /// Origin classification — drives the budget bucket and audit tag.
    public let origin: OperationOrigin
    /// Stable per-call id. Surfaces in audit logs and proposal records.
    public let requestID: UUID
    /// Proposal queue; tools that mutate state enqueue here.
    public let proposals: any ProposalStore
    /// Budget gate; the router consults this — tools usually don't.
    public let budget: ProposalBudget
    /// Everything that happens in the app, as `list_events` reads it (plan 96).
    /// nil where no stream is wired: tests, and the in-app agent.
    public let eventStream: AgentEventStream?
    /// The assistant session the call belongs to (plan 23): one per
    /// connection. `nil` for the in-app agent and tests.
    public let session: UUID?
    /// The client as its connection names it (`claude-code/2.1`), and the MCP
    /// version it speaks — for the person's approval window (plan 25 S).
    public let client: String?
    public let mcpVersion: String?

    public init(
        origin: OperationOrigin,
        requestID: UUID = UUID(),
        proposals: any ProposalStore,
        budget: ProposalBudget,
        eventStream: AgentEventStream? = nil,
        session: UUID? = nil,
        client: String? = nil,
        mcpVersion: String? = nil
    ) {
        self.origin = origin
        self.requestID = requestID
        self.proposals = proposals
        self.budget = budget
        self.eventStream = eventStream
        self.session = session
        self.client = client
        self.mcpVersion = mcpVersion
    }
}
