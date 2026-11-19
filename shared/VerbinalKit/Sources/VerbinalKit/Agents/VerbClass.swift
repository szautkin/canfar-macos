// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Type-level classification of what a tool *does*.
///
/// `VerbClass` is declared **statically** on each `AITool` conformance so
/// the router can read it without instantiating the tool. The class drives
/// three downstream gates:
///
///   1. Origin × class permission matrix (what an external agent is
///      allowed to call vs. what only the in-app user can invoke).
///   2. Whether the call is wrapped in a proposal (writes) or applied
///      live (view-state).
///   3. Audit-log bucketing.
public enum VerbClass: String, Codable, Sendable, Equatable {
    /// Read-only. Returns data; never mutates state. Always permitted to
    /// external agents (subject to higher-level approval gating).
    case read

    /// Authorial mutation: titles, bodies, links, observations metadata,
    /// notes. Requires a proposal that the user accepts.
    case semanticWrite

    /// Permanent removal — deletion of files, records, sessions, etc.
    /// Requires a proposal **and** a two-step confirmation in the strip
    /// UI to defend against agent or user slip.
    case destructive

    /// A standing instruction to every agent that comes after — a guide
    /// tool, a rewritten tool description. Not destructive, but an agent (or
    /// text injected into a file it read) could use one to steer the next
    /// agent unseen, so it always waits for the person, like `destructive`.
    case standingInstruction

    /// Cosmetic UI state — sort order, current selection, theme, layout.
    /// Live-applied; does not consume proposal budget.
    case viewState

    /// Lifecycle operations on the proposal queue itself: list, get
    /// state, withdraw. Bypass the proposal gate (the queue is the
    /// thing being managed).
    case proposalLifecycle

    /// Undo / redo. Reaches into the application's command history.
    case undo

    /// The assistant's session itself — `start_session` (plan 25): no
    /// proposal, never held, no per-call deadline, since the person's
    /// answer is awaited as long as the assistant waits.
    case sessionControl

    /// It proposes a change — a write, a delete or a standing instruction —
    /// and so takes a `why` (plan 23 K).
    public var proposesChange: Bool {
        switch self {
        case .semanticWrite, .destructive, .standingInstruction: true
        case .read, .viewState, .proposalLifecycle, .undo, .sessionControl: false
        }
    }

    /// It changes something — the person's data, what they see, the
    /// queue — and so may be given a `why`, kept in the log with the call.
    /// Only a change publishes it; a view change given one was refused, and
    /// the change with it (plan 74 S-5). A read changes nothing, and the
    /// session's own call has its `purpose`.
    public var takesWhy: Bool {
        switch self {
        case .read, .sessionControl: false
        case .semanticWrite, .destructive, .standingInstruction, .viewState, .proposalLifecycle, .undo: true
        }
    }
}
