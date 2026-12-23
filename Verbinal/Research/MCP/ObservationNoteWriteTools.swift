// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - update_observation_note

/// Update (or create) the user-authored note attached to an observation.
struct UpdateObservationNoteTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let publisher_id: String
        var text: String?
        var rating: Int?
        var tags: [String]?
    }

    struct Payload: Codable, Sendable {
        let publisherID: String
        let text: String?
        let rating: Int?
        let tags: [String]?
    }

    /// One note change: the schema of this tool's arguments, and of each
    /// item of `bulk_update_observation_notes` (plan 30 S1).
    static let noteSchema = #"""
        {
          "type": "object",
          "required": ["publisher_id"],
          "properties": {
            "publisher_id": { "type": "string" },
            "text":         { "type": "string" },
            "rating":       { "type": "integer", "minimum": 0, "maximum": 5 },
            "tags":         { "type": "array", "items": { "type": "string" } }
          },
          "additionalProperties": false
        }
        """#

    let definition = AIToolDefinition.withStaticSchema(
        name: "update_observation_note",
        description: "Set the user's note on a Research record (list_downloaded_observations; save_observation_to_research keeps an observation as one): text body, 0-5 star rating, free-form tags. Any field may be omitted to leave it unchanged, but one must be given. Tags are kept as the Tags field keeps them: split at commas, trimmed, none empty.",
        schema: UpdateObservationNoteTool.noteSchema
    )

    /// The publisher ID of the Research record `given` names; nil when none
    /// does. A note shows only on a record, so a note on anything else was
    /// one no one would see (plan 74 R-B3: a made-up id was "updated").
    let record: @Sendable (_ given: String) async -> String?

    /// Why a note change cannot be made: a rating out of range, or nothing
    /// to change at all — refused rather than reported done (plan 30 S3).
    static func refusal(_ args: Args) -> String? {
        if let r = args.rating, !(0...5).contains(r) { return "rating must be 0-5" }
        if args.text == nil, args.rating == nil, args.tags == nil {
            return "nothing to change for \(args.publisher_id): give text, rating or tags"
        }
        return nil
    }

    /// `args` as a note's change: refused when it cannot be made, keyed by
    /// its record's publisher ID, its tags cleaned (plan 74 R-B2).
    static func payload(_ args: Args, record: @Sendable (String) async -> String?) async throws -> Payload {
        if let why = refusal(args) { throw ToolFailureReason.invalidArgument(why) }
        // What to do first, the id last: a refusal is cut at 200 characters, and the way on was
        // what was cut (75-FIX-9).
        guard let publisherID = await record(args.publisher_id) else {
            throw ToolFailureReason.invalidArgument(
                "No Research record has this publisher_id (list_downloaded_observations lists them; save_observation_to_research keeps one): \(args.publisher_id)")
        }
        return Payload(publisherID: publisherID, text: args.text, rating: args.rating, tags: args.tags.map(ObservationNote.cleaned))
    }

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let payload = try await Self.payload(args, record: record)
        var summary = "Update note for \(payload.publisherID)"
        if let text = args.text {
            let preview = String(text.prefix(40))
            summary += ": \(preview)"
        }
        return try ProposalPlan.encoding(kind: "update_observation_note", summary: summary, payload: payload)
    }
}

struct UpdateObservationNoteApplier: ProposalApplier {
    let kind = "update_observation_note"
    let store: ObservationNoteStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(UpdateObservationNoteTool.Payload.self, from: proposal.payload)
        try await MainActor.run {
            try ObservationNoteApplyHelpers.save([payload], store: store, proposal: proposal)
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

// MARK: - bulk_update_observation_notes

/// Update notes on up to 50 observations as ONE proposal.
///
/// Closes F-15 from the 2026-04-30 astronomer workflow exercise:
/// annotating a 5-epoch time series cost 5 of 8 budget slots, even
/// though it's logically a single batched intent — same shape as the
/// existing `download_observations_bulk` does for downloads.
struct BulkUpdateObservationNotesTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite
    static let maxBatchSize = 50

    struct Args: Decodable, Sendable {
        let items: [UpdateObservationNoteTool.Args]
    }

    struct Payload: Codable, Sendable {
        let items: [UpdateObservationNoteTool.Payload]
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "bulk_update_observation_notes",
        description: "Update notes on up to 50 Research records as ONE proposal envelope. Each item is `update_observation_note`'s own arguments: `publisher_id`, and `text`, `rating` (0-5) or `tags`; each record once. Use whenever annotating a sibling group (e.g. all 5 epochs of a time series) — lands atomically (all-or-nothing) and counts as a single proposal when it waits in Pending. An item that cannot be made — no such record, a record given twice — refuses the whole call, naming it.",
        schema: #"""
        {
          "type": "object",
          "required": ["items"],
          "properties": {
            "items": {
              "type": "array",
              "minItems": 1,
              "maxItems": 50,
              "items": \#(UpdateObservationNoteTool.noteSchema)
            }
          },
          "additionalProperties": false
        }
        """#
    )

    /// As `update_observation_note`'s.
    let record: @Sendable (_ given: String) async -> String?

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard !args.items.isEmpty else {
            throw ToolFailureReason.invalidArgument("items is empty")
        }
        guard args.items.count <= Self.maxBatchSize else {
            throw ToolFailureReason.invalidArgument(
                "max \(Self.maxBatchSize) items per bulk note update"
            )
        }
        // Each item a record's, and each record once: a made-up id and one given twice were
        // "Update notes on 3 observations", the second text kept unsaid (plan 74 R-B3).
        var payloads: [UpdateObservationNoteTool.Payload] = []
        for (index, item) in args.items.enumerated() {
            let payload: UpdateObservationNoteTool.Payload
            do {
                payload = try await UpdateObservationNoteTool.payload(item, record: record)
            } catch ToolFailureReason.invalidArgument(let why) {
                throw ToolFailureReason.invalidArgument("items[\(index)]: \(why)")
            }
            if let earlier = payloads.firstIndex(where: { $0.publisherID == payload.publisherID }) {
                throw ToolFailureReason.invalidArgument(
                    "items[\(earlier)] and items[\(index)] are one record: give each once, with all its changes — \(payload.publisherID)")
            }
            payloads.append(payload)
        }
        return try ProposalPlan.encoding(
            kind: "bulk_update_observation_notes",
            summary: "Update notes on \(payloads.count) observation\(payloads.count == 1 ? "" : "s")",
            payload: Payload(items: payloads)
        )
    }
}

struct BulkUpdateObservationNotesApplier: ProposalApplier {
    let kind = "bulk_update_observation_notes"
    let store: ObservationNoteStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(BulkUpdateObservationNotesTool.Payload.self, from: proposal.payload)
        try await MainActor.run {
            try ObservationNoteApplyHelpers.save(payload.items, store: store, proposal: proposal)
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

/// Internals shared between the single and bulk appliers so a future
/// schema field on the note doesn't require updating two call sites.
@MainActor
enum ObservationNoteApplyHelpers {
    /// Saves every change or none, each merged into its note.
    static func save(_ payloads: [UpdateObservationNoteTool.Payload], store: ObservationNoteStore,
                     proposal: PendingProposal) throws {
        let now = Date()
        let merged = payloads.map { payload in
            let existing = store.note(for: payload.publisherID)
            return ObservationNote(
                publisherID: payload.publisherID,
                text: payload.text ?? existing?.text ?? "",
                rating: payload.rating ?? existing?.rating ?? 0,
                tags: payload.tags ?? existing?.tags ?? [],
                createdAt: existing?.createdAt ?? now,
                modifiedAt: now,
                agentAttribution: AgentAttribution.from(proposal: proposal)
            )
        }
        do {
            try store.saveAll(merged)
        } catch {
            throw ProposalApplyError.backendError("the note could not be saved: \(error.localizedDescription)")
        }
    }
}
