// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - list_downloaded_observations

/// Inventory of locally-downloaded observations, found as the Research
/// screen's filter finds them, by collection, or by a tag.
struct ListDownloadedObservationsTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        var collection: String?
        var text: String?
        var tag: String?
    }

    struct Output: Encodable, Sendable {
        let entries: [Entry]
        struct Entry: Encodable, Sendable {
            let id: String
            let publisherID: String
            let collection: String
            let observationID: String
            let targetName: String
            let instrument: String
            let filter: String
            let calLevel: String
            /// Research keeps a usable file of it on this Mac — its main one,
            /// or one of its other files (plan 57); false for one kept
            /// without, and for one whose only files have a problem.
            let downloaded: Bool
            /// Its main file — the one Download fetches — is kept on this Mac.
            let mainFile: Bool
            /// For a cutout: what part of which file it is.
            let cutout: CutoutSpec?
            let cutoutSummary: String?
            let localPath: String
            let fileExists: Bool
            /// What is wrong with the file when it is there but holds nothing
            /// (empty, an empty archive); absent when it is fine.
            let fileProblem: String?
            let fileSize: Int64?
            let downloadedAtISO: String
            /// The id of the record this one duplicates — kept under a
            /// malformed publisher id, its observation kept already. The
            /// person's to delete.
            let duplicateOf: String?
            /// Its other files on this computer, downloaded one by one
            /// (plan 34 F); absent when there are none.
            let files: [FileOut]?
            /// Its note's tags and rating (1–5); absent when none.
            let tags: [String]?
            let rating: Int?
            /// Where the main file is in the person's storage too, once
            /// sent there as a result (Settings ▸ Storage ▸ Results).
            let storagePath: String?
            /// Where its files are, all of them: `mac`, `storage`, `both`, or `none`.
            let places: String

            init(_ obs: DownloadedObservationOut) {
                id = obs.id
                publisherID = obs.publisherID
                collection = obs.collection
                observationID = obs.observationID
                targetName = obs.targetName
                instrument = obs.instrument
                filter = obs.filter
                calLevel = obs.calLevel
                mainFile = !obs.localPath.isEmpty
                downloaded = (mainFile && obs.fileExists && obs.fileProblem == nil)
                    || obs.files.contains { $0.fileExists && $0.fileProblem == nil && $0.places != "storage" }
                cutout = obs.cutout
                cutoutSummary = obs.cutout?.summary
                localPath = DownloadsFolder.displayPath(obs.localPath)
                fileExists = obs.fileExists
                fileProblem = obs.fileProblem
                fileSize = obs.fileSize
                downloadedAtISO = SharedFormatters.iso8601.string(from: obs.downloadedAt)
                duplicateOf = obs.duplicateOf
                files = obs.files.isEmpty ? nil : obs.files
                tags = obs.tags.isEmpty ? nil : obs.tags
                rating = obs.rating > 0 ? obs.rating : nil
                storagePath = obs.storagePath
                places = FilePlaces(onMac: mainFile || obs.files.contains { ["mac", "both"].contains($0.places) },
                                    inStorage: obs.storagePath != nil || obs.files.contains { ["storage", "both"].contains($0.places) }).word
            }
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_downloaded_observations",
        description: "List the observations kept in Research — downloaded, or kept without their file (`downloaded: false`; save_observation_to_research, remove_downloaded_file). `downloaded` is true when it keeps a usable file on this Mac: its main file (`mainFile`, the one Download fetches — for an HST spectroscopic plane the `_flt`), or one of its other `files` fetched by name, such as the `_x1d`. `places` says where its files are, all of them — `mac`, `storage` (the person's CANFAR storage), `both`, or `none` — and each of its `files` says its own; send_research_file_to_storage and get_research_file_from_storage copy one between them. `fileProblem` says when a kept file is missing, cannot be opened, or holds nothing (empty, an empty archive) — such a record is `downloaded: false` — and download_observation fetches it again into the same record. Each carries its note's `tags` and `rating`. `text` finds records as the Research screen's filter does: in the target, collection, instrument or observation id, or a word of the note or its tags; `tag` keeps those with that tag; `collection` (e.g. 'JWST') that collection's.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "collection": { "type": "string" },
            "text": { "type": "string", "description": "Words, as the Research screen's filter takes them." },
            "tag": { "type": "string", "description": "One of a note's tags, whole (any case)." }
          },
          "additionalProperties": false
        }
        """#
    )

    let snapshot: @Sendable () async -> [DownloadedObservationOut]
    /// The records whose note's text or tags hold some words: the note index.
    var noteMatches: @Sendable (_ text: String) async -> Set<String> = { _ in [] }

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        var found = await snapshot()
        if let collection = args.collection?.trimmingCharacters(in: .whitespacesAndNewlines), !collection.isEmpty {
            found = found.filter { $0.collection.caseInsensitiveCompare(collection) == .orderedSame }
        }
        if let text = args.text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let filter = ResearchFilter(text, noteMatches: await noteMatches(text))
            found = found.filter(filter.keeps)
        }
        if let tag = args.tag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty {
            found = found.filter { $0.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } }
        }
        return Output(entries: found.map(Output.Entry.init))
    }
}

// MARK: - get_downloaded_observation

/// Single downloaded observation by id.
struct GetDownloadedObservationTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let id: String
    }

    typealias Output = ListDownloadedObservationsTool.Output.Entry

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_downloaded_observation",
        description: "Fetch one Research record by its id (UUID, or a unique prefix of it), its publisher id, or its observation id: its main file (`localPath`), and its other `files` downloaded one by one. A miss that is one digit off an id names the id it most likely means.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": { "id": { "type": "string" } },
          "additionalProperties": false
        }
        """#
    )

    /// The record, or why none: `ObservationStore.recordForTool`.
    let lookup: @Sendable (_ id: String) async throws -> DownloadedObservationOut

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        Output(try await lookup(args.id))
    }
}

// MARK: - get_observation_notes

/// User-authored note for one observation (text, rating, tags). Returns
/// an empty note if none exists yet — the agent gets a stable shape.
struct GetObservationNotesTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let publisher_id: String
    }

    struct Output: Encodable, Sendable {
        let publisherID: String
        let text: String
        let rating: Int
        let tags: [String]
        let createdAtISO: String?
        let modifiedAtISO: String?
        let isEmpty: Bool
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_observation_notes",
        description: "User-authored note for an observation (text, rating 0-5, tags). Empty if not yet written.",
        schema: #"""
        {
          "type": "object",
          "required": ["publisher_id"],
          "properties": { "publisher_id": { "type": "string" } },
          "additionalProperties": false
        }
        """#
    )

    let lookup: @Sendable (_ publisherID: String) async -> ObservationNoteOut?

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let publisherID = args.publisher_id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !publisherID.isEmpty else { throw ToolFailureReason.invalidArgument("publisher_id is empty") }
        if let n = await lookup(publisherID) {
            let iso = SharedFormatters.iso8601
            return Output(
                publisherID: n.publisherID,
                text: n.text,
                rating: n.rating,
                tags: n.tags,
                createdAtISO: iso.string(from: n.createdAt),
                modifiedAtISO: iso.string(from: n.modifiedAt),
                isEmpty: n.isEmpty
            )
        } else {
            return Output(
                publisherID: publisherID,
                text: "",
                rating: 0,
                tags: [],
                createdAtISO: nil,
                modifiedAtISO: nil,
                isEmpty: true
            )
        }
    }
}

// MARK: - Snapshot DTOs

/// Decoupling DTOs: the tools take these flat records via injected
/// closures, so they don't depend on the app-side model types directly.
/// One of a record's files, as a tool says it (plan 34 F).
struct FileOut: Encodable, Sendable {
    let name: String
    let localPath: String
    let fileExists: Bool
    let size: Int64?
    let downloadedAtISO: String
    /// Where it is in the person's storage too, once sent there as a result.
    var storagePath: String? = nil
    /// Where it is: `mac`, `storage`, or `both`.
    var places = "mac"
    /// What is wrong with its copy on this Mac; absent when it is fine.
    var fileProblem: String? = nil
}

struct DownloadedObservationOut: Sendable {
    let id: String
    let publisherID: String
    let collection: String
    let observationID: String
    let targetName: String
    let instrument: String
    let filter: String
    let calLevel: String
    let localPath: String
    let fileExists: Bool
    var fileProblem: String? = nil
    let fileSize: Int64?
    let downloadedAt: Date
    var cutout: CutoutSpec? = nil
    /// The record this one duplicates, when it was kept under a malformed id.
    var duplicateOf: String? = nil
    var files: [FileOut] = []
    /// Its note's.
    var tags: [String] = []
    var rating = 0
    /// Where the main file is in the person's storage too.
    var storagePath: String? = nil
}

extension DownloadedObservationOut: ResearchFilterable {}

struct ObservationNoteOut: Sendable {
    let publisherID: String
    let text: String
    let rating: Int
    let tags: [String]
    let createdAt: Date
    let modifiedAt: Date
    let isEmpty: Bool
}
