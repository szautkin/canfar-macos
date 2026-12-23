// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - open_fits_file / open_cube

/// Open a downloaded observation's file in a viewer and bring that viewer
/// up. `open_fits_file` (2D) and `open_cube` (3D) are this one tool for the
/// two viewers. Resolves the security-scoped bookmark first so the
/// sandboxed app can read the file when the viewer loads it.
struct OpenDownloadedObservationTool: AITool {
    static let verbClass: VerbClass = .viewState
    static let agentSafe: Bool = true

    struct Args: Decodable, Sendable {
        let downloaded_observation_id: String
        /// One of the record's files by name; nil for its main file.
        var file: String?
    }

    /// What the open came to.
    struct Opened: Sendable {
        let observationID: String
        let localPath: String
        /// Still loading when the wait ran out — large, not failed.
        let stillLoading: Bool
        let note: String?
    }

    struct Output: Encodable, Sendable {
        let opened: Bool
        let stillLoading: Bool
        let observationID: String
        let localPath: String
        let note: String?
    }

    let definition: AIToolDefinition
    let open: @Sendable (_ id: String, _ file: String?) async throws -> Opened

    static func fits(open: @escaping @Sendable (_ id: String, _ file: String?) async throws -> Opened) -> Self {
        Self(definition: definition(
            name: "open_fits_file",
            description: "Open a downloaded observation's FITS file in the in-app viewer AND navigate the user's window to the FITS Viewer mode (so they actually see what you opened). Answers once the image is on screen; a very large file still loading after ~40 s answers `stillLoading: true` instead — it lands on its own, so do not open it again (that only switches to its tab). Opening a file that is already open switches to its tab. Live-applied; no proposal. The argument names a Research record from `list_downloaded_observations`: its id, publisher id or observation id; `file` opens one of its files by name (get_downloaded_observation lists them) — a record that keeps no main file needs it."),
             open: open)
    }


    static func definition(name: String, description: String) -> AIToolDefinition {
        AIToolDefinition.withStaticSchema(
            name: name,
            description: description,
            schema: #"""
            {
              "type": "object",
              "required": ["downloaded_observation_id"],
              "properties": {
                "downloaded_observation_id": { "type": "string", "description": "The Research record's id (or a unique prefix), publisher id, or observation id." },
                "file": { "type": "string", "minLength": 1, "description": "One of the record's files by name; omit for its main file." }
              },
              "additionalProperties": false
            }
            """#
        )
    }

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try JSONDecoder().decode(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        if let file = args.file, file.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failed(.invalidArgument("file is blank: name one of the record's files, or leave it out"))
        }
        do {
            let result = try await open(args.downloaded_observation_id, args.file)
            let body = Output(
                opened: !result.stillLoading, stillLoading: result.stillLoading,
                observationID: result.observationID, localPath: result.localPath, note: result.note)
            return .data(try JSONEncoder().encode(body))
        } catch let f as ToolFailureReason {
            return .failed(f)
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}
