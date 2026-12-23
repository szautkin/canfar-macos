// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - Where an upload lands

/// The folder an upload would write into, as storage lists it now. An upload
/// into a folder that was not there waited in Pending as "Remove or replace",
/// then failed when applied with HTTP 404 (QA 80, 80-F-1).
enum UploadFolder: Sendable, Equatable {
    /// The folder is there, or the upload goes into the home folder.
    case there
    /// Nothing at the folder's path, named from home.
    case missing(String)
    /// A file, not a folder, at the folder's path.
    case file(String)
    /// The path is the home folder itself: no file is named.
    case home
    /// Not asked: signed out, or no answer. The apply finds out.
    case unknown
}

/// What an upload tool checks before it proposes anything: what storage
/// would refuse when the change is applied, refused now, in words.
enum UploadCheck {
    typealias Lookup = @Sendable (_ vospacePath: String) async -> UploadFolder

    static func check(_ path: String, argument: String, folder: Lookup) async throws {
        let names = path.split(separator: "/").map(String.init)
        guard !names.isEmpty else { throw ToolFailureReason.invalidArgument("\(argument) is empty") }
        guard !names.contains("..") else {
            throw ToolFailureReason.invalidArgument("\(argument) must not contain '..' segments")
        }
        for name in names {
            if let why = StorageName.problem(name) { throw ToolFailureReason.invalidArgument(why) }
        }
        switch await folder(path) {
        case .missing(let parent):
            throw ToolFailureReason.unknownTarget(
                "No folder \(parent) in your storage: make it first with vospace_mkdir, then upload")
        case .file(let parent):
            throw ToolFailureReason.invalidArgument("\(parent) is a file in your storage, not a folder: upload into a folder")
        case .home:
            throw ToolFailureReason.invalidArgument("\(argument) is your home folder: name the file in it")
        case .there, .unknown:
            return
        }
    }
}

// MARK: - upload_to_vospace

/// Upload a downloaded observation to a VOSpace path. Source is a
/// downloaded_observation_id rather than a free-form path so the
/// applier can use the security-scoped bookmark captured at download
/// time — that's the only way a sandboxed app can read the file.
struct UploadToVOSpaceTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let downloaded_observation_id: String
        let vospace_path: String
    }

    struct Payload: Codable, Sendable {
        let downloadedObservationID: String
        let vospacePath: String
    }

    /// The folder the upload writes into, as storage lists it now.
    var folder: UploadCheck.Lookup = { _ in .unknown }

    let definition = AIToolDefinition.withStaticSchema(
        name: "upload_to_vospace",
        description: "Upload a downloaded observation's local file to a VOSpace path. Use `upload_text_to_vospace` instead if your source is in-conversation text (script, config, JSON) rather than a downloaded file. The folder must be there (`vospace_mkdir` makes one), and every name one storage can take: either is refused before anything is proposed. Synchronous with a 10-min applier deadline; a stuck transfer surfaces as `backendError` with the deadline named, not a silent hang. For files > ~100 MB on slow links: the underlying transfer can outlast the MCP transport timeout — on `Request timed out`, re-poll `list_vospace_path` after 30–60s, the bytes are often there.",
        schema: #"""
        {
          "type": "object",
          "required": ["downloaded_observation_id", "vospace_path"],
          "properties": {
            "downloaded_observation_id": { "type": "string" },
            "vospace_path":              { "type": "string", "description": "Target VOSpace path (no leading slash). Includes the destination filename." }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard UUID(uuidString: args.downloaded_observation_id) != nil else {
            throw ToolFailureReason.invalidArgument("downloaded_observation_id is not a UUID")
        }
        try await UploadCheck.check(args.vospace_path, argument: "vospace_path", folder: folder)
        return try ProposalPlan.encoding(
            kind: "upload_to_vospace",
            summary: "Upload to VOSpace: \(args.vospace_path)",
            payload: Payload(
                downloadedObservationID: args.downloaded_observation_id,
                vospacePath: args.vospace_path
            )
        )
    }
}

// MARK: - upload_text_to_vospace

/// Upload an arbitrary text blob (script, JSON config, notebook
/// payload) to a VOSpace path. The companion of `upload_to_vospace`
/// for cases where the source is in-conversation content rather
/// than a previously-downloaded observation — closes the gap that
/// forced inline-script-in-env, which itself ran into the Skaha
/// quirks the headless validator now catches.
///
/// Size cap is 1 MB — large enough for any reasonable script,
/// small enough that the synchronous upload completes well
/// inside the MCP transport window and the watchdog deadline.
/// For anything larger, download locally and re-upload via the
/// observation path.
struct UploadTextToVOSpaceTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let vospace_path: String
        let content: String
    }

    struct Payload: Codable, Sendable {
        let vospacePath: String
        let content: String
    }

    /// The folder the upload writes into, as storage lists it now.
    var folder: UploadCheck.Lookup = { _ in .unknown }

    let definition = AIToolDefinition.withStaticSchema(
        name: "upload_text_to_vospace",
        description: "Upload an arbitrary text blob (Python script, JSON config, notebook fragment) to a VOSpace path. Body is the literal text — no encoding tricks needed. Size cap 1 MB. The folder must be there (`vospace_mkdir` makes one), and every name one storage can take: either is refused before anything is proposed. Use this to stage code or config that a headless job will later pull from VOSpace, e.g. `python3 /arc/projects/foo/script.py` inside the container. Synchronous; completes in well under a second for typical script sizes.",
        schema: #"""
        {
          "type": "object",
          "required": ["vospace_path", "content"],
          "properties": {
            "vospace_path": { "type": "string", "description": "Target VOSpace path including the destination filename, no leading slash." },
            "content":      { "type": "string", "description": "The text to write. UTF-8." }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let byteSize = args.content.utf8.count
        let cap = 1024 * 1024
        guard byteSize <= cap else {
            throw ToolFailureReason.payloadTooLarge(
                bytes: byteSize,
                message: "upload_text_to_vospace caps at \(cap) bytes (1 MB). For larger payloads, write a local file and use upload_file_to_vospace (streaming PUT)."
            )
        }
        try await UploadCheck.check(args.vospace_path, argument: "vospace_path", folder: folder)
        return try ProposalPlan.encoding(
            kind: "upload_text_to_vospace",
            summary: "Upload \(byteSize)-byte text to VOSpace: \(args.vospace_path)",
            payload: Payload(vospacePath: args.vospace_path, content: args.content)
        )
    }
}
