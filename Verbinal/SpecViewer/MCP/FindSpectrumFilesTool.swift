// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// `find_spectrum_files` (plan 55 tier 1.5): which of an observation's files
/// hold a spectrum, from their headers read where they are — what Search's
/// Open in Spec Viewer finds before it keeps one and opens it.
struct FindSpectrumFilesTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let publisher_id: String?
        let row: Int?
    }

    struct Output: Encodable, Sendable {
        struct File: Encodable, Sendable {
            let filename: String
            /// "spectrum", "image", "table", "cube"; "elsewhere" when CADC does not keep the file (its
            /// collection's own archive does, as SDSS's), so its headers are not read here; "unread"
            /// when they could not be read.
            let holds: String
            /// Its plane's publisher ID: `download_observation`'s, with `file`.
            let publisherID: String
            let plane: String
            let size: Int64?
            /// Research keeps it on this Mac: `open_spectrum` opens it now.
            let kept: Bool
        }
        let publisherID: String
        let files: [File]
        /// The names of those that are spectra.
        let spectra: [String]
        let note: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "find_spectrum_files",
        description: "Which of an observation's files hold a spectrum, read from their FITS headers where they are at CADC — a few KB each (a gzip-compressed one's first megabyte), never the files — as Search's Open in Spec Viewer finds them. A file CADC catalogues but does not keep (SDSS's are at sdss.org, TESS's at MAST) is `elsewhere`, its headers not read: get_data_links gives its address. A plane's science files share one productType: an HST plane holds an `_flt` (image), an `_x1d` (spectrum) and an `_x2d` (image), and only the headers tell. Reads the science FITS files of the plane `publisher_id` names, else of its spectrum planes, at most 8. Then: `download_observation` with `file` and the file's `publisherID` keeps it in Research, and `open_spectrum` with `downloaded_observation_id` and `file` opens it — the person's one press. `kept` files open now. Read-only.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            \#(ProductReference.schemaProperties)
          },
          "additionalProperties": false
        }
        """#)

    let fetch: @Sendable (_ publisherID: String) async throws -> CAOM2Observation
    let find: @Sendable (_ observation: CAOM2Observation, _ publisherID: String) async -> [PlaneSpectra.File]
    /// Research keeps the file of that name for the publisher ID.
    let kept: @Sendable (_ name: String, _ publisherIDs: [String]) async -> Bool
    var resolveRow: ProductReference.Resolve = ProductReference.noResults

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let publisherID = try await ProductReference.identifier(publisherID: args.publisher_id, row: args.row,
                                                                resolve: resolveRow)
        let observation: CAOM2Observation
        do {
            observation = try await fetch(publisherID)
        } catch CAOM2ServiceError.authenticationRequired {
            throw ToolFailureReason.authRequired
        } catch CAOM2ServiceError.observationNotFound {
            throw ToolFailureReason.unknownTarget(publisherID)
        }
        let found = await find(observation, publisherID)
        var files: [Output.File] = []
        for file in found {
            let planeID = PublisherID.sibling(of: publisherID, product: file.plane) ?? publisherID
            let holds = file.content != .nothing ? file.content.rawValue
                : ArtifactStore.keptAtCADC(file.artifact.uri) ? "unread" : "elsewhere"
            files.append(.init(filename: file.name, holds: holds,
                               publisherID: planeID, plane: file.plane, size: file.artifact.contentLength,
                               kept: await kept(file.name, planeID == publisherID ? [publisherID] : [publisherID, planeID])))
        }
        let spectra = files.filter { $0.holds == "spectrum" }.map(\.filename)
        let elsewhere = files.filter { $0.holds == "elsewhere" }.count
        let note = files.isEmpty ? "The observation has no science FITS file to read."
            : elsewhere == files.count ? "CADC catalogues these files but does not keep them: they are at their collection's own archive, so their headers are not read here. get_data_links gives each one's address there (atCADC false), and download_observation with `file` fetches it from there."
            : spectra.isEmpty ? "None of these files is a spectrum Spec Viewer reads."
            : "Keep one with download_observation (file, its publisherID), then open_spectrum (downloaded_observation_id, file)."
        return Output(publisherID: publisherID, files: files, spectra: spectra, note: note)
    }
}

extension AppState {
    func makeFindSpectrumFilesTool(caom2: CAOM2Service) -> FindSpectrumFilesTool {
        let research = researchModel
        var tool = FindSpectrumFilesTool(
            fetch: { try await caom2.fetch(publisherID: $0) },
            find: { observation, publisherID in await research.spectrumFiles(of: observation, publisherID: publisherID) },
            kept: { name, ids in
                await MainActor.run {
                    ids.contains { id in
                        if case .kept = research.files.state(of: name, publisherID: id) { return true }
                        return false
                    }
                }
            })
        tool.resolveRow = resolveShownRow
        return tool
    }
}
