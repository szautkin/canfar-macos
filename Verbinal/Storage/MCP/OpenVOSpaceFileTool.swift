// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - open_vospace_file

/// Download a VOSpace file and open it — in the viewer named, else the one
/// its content is for: the Storage browser's Open, Open In and Open in Spec
/// Viewer (plan 55 1.5).
struct OpenVOSpaceFileTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let path: String
        let viewer: String?
    }

    struct Payload: Codable, Sendable {
        let path: String
        /// "fits", "cube" or "spec"; nil: the viewer its content is for.
        var viewer: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "open_vospace_file",
        description: "Download a file from VOSpace (path relative to the user's home, from `list_vospace_path`) and open it, as the Storage browser's Open, Open In and Open in Spec Viewer do. `viewer`: \"fits\" (FITS Viewer), \"cube\" (Cube Viewer) or \"spec\" (Spec Viewer — FITS spectra, and CSV, ECSV or column tables). Without it the file must be FITS (a CSV, ECSV or column table needs `viewer: \"spec\"`), and opens in the viewer its content is for: a spectrum to Spec Viewer, an image to the FITS Viewer; a FITS file with NAXIS≥3 shows the Open as… sheet (`get_current_view.pendingViewerChoice`) and this ack's `note` tells you to call `choose_viewer`. Downloads to a temporary location; proposal-gated like other VOSpace transfers.",
        schema: #"""
        {
          "type": "object",
          "required": ["path"],
          "properties": {
            "path": { "type": "string", "minLength": 1, "description": "VOSpace file path relative to the user's home." },
            "viewer": { "type": "string", "enum": ["fits", "cube", "spec"], "description": "The viewer; for a FITS file, the one its content is for when absent." }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let path = args.path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            throw ToolFailureReason.invalidArgument("path is empty")
        }
        // `..` as a folder's name: `obs_2020..2021.fits` is a file's.
        guard !path.split(separator: "/").contains("..") else {
            throw ToolFailureReason.invalidArgument("path must not contain '..'")
        }
        // What it holds: a gzip too, `x.fits.gz` or `x.csv.gz` (QA 76 V2).
        let ext = FileHelper.innerExtension(of: (path as NSString).lastPathComponent)
        switch args.viewer {
        case nil, "fits"?, "cube"?:
            guard FileHelper.isFITS(ext) else {
                throw ToolFailureReason.invalidArgument("\(path) is no FITS file: viewer \"spec\" opens a spectrum table")
            }
        case "spec"?:
            guard SpectrumFile.fileExtensions.contains(ext) else {
                throw ToolFailureReason.invalidArgument("Spec Viewer reads \(SpectrumFile.fileExtensions.joined(separator: ", ")) files")
            }
        default:
            throw ToolFailureReason.invalidArgument("viewer is \"fits\", \"cube\" or \"spec\"")
        }
        let shown = ["fits": "the FITS Viewer", "cube": "Cube Viewer", "spec": "Spec Viewer"][args.viewer ?? ""] ?? "the viewer it is for"
        return try ProposalPlan.encoding(
            kind: "open_vospace_file",
            summary: "Open VOSpace file \(path) in \(shown)",
            payload: Payload(path: path, viewer: args.viewer)
        )
    }
}

struct OpenVOSpaceFileApplier: ProposalApplier, ResultReportingApplier {
    let kind = "open_vospace_file"
    /// Downloads the file and routes it into the appropriate viewer.
    /// Returns an agent note when the Open as… sheet is showing.
    let openFile: @Sendable (_ path: String, _ viewer: String?) async throws -> String?
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        _ = try await applyReturningResult(proposal)
    }

    func applyReturningResult(_ proposal: PendingProposal) async throws -> Data {
        let payload = try JSONDecoder().decode(OpenVOSpaceFileTool.Payload.self, from: proposal.payload)
        let note = try await openFile(payload.path, payload.viewer)
        await MainActor.run { activity.append(.applied(proposal: proposal, kind: kind)) }
        let extra = AutoAppliedAck.Extra(note: note)
        return try JSONEncoder().encode(extra)
    }
}
