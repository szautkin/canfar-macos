// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Fetch DataLink-discovered URLs for an observation plus the full
/// CAOM-2 artefact inventory. `bestDirectFile` is the agent's
/// recommended starting point for a download.
///
/// Output has two complementary views:
///  * `files[]` — DataLink `#this` rows: directly-downloadable URLs
///    for science products. May be empty if the DataLink service
///    doesn't index this observation (proprietary collections,
///    embargoed data, partial mirror sync).
///  * `caom2Artifacts[]` — Every artefact CAOM-2 lists for the
///    observation: science, weight, preview, auxiliary, provenance.
///    Always populated when CAOM-2 fetch succeeds, regardless of
///    `files`. Agents use this to discover sibling products that
///    DataLink suppresses (weight maps, aux files, …).
///
/// `packageDownloadURL` points at `/caom2ops/pkg?ID=publisherID`,
/// which always works for downloadable observations even when
/// DataLink is silent.
struct GetDataLinksTool: JSONReadTool {
    // There are TWO independent 30s watchdogs guarding this tool;
    // they are NOT the same timer and neither is redundant:
    //   1. Tool-level (here): `JSONReadTool.invoke` wraps the whole
    //      `handle(_:context:)` — DataLink + CAOM-2 fetch + result
    //      shaping — in `withToolTimeout(seconds: toolTimeoutSeconds)`.
    //      That bounds the *entire* tool call and throws a typed
    //      `ToolFailureReason.backendError` naming "get_data_links".
    //   2. Applier-level (in `makeGetDataLinksTool`'s fetch closure):
    //      a separate `withApplierTimeout(seconds: 30)` wraps ONLY the
    //      `tap.fetchDataLinks` network call — the specific leg the
    //      2026-05-13 QA pass saw hang for minutes. It fails faster and
    //      more specifically than the outer tool deadline, letting the
    //      wiring fall back to the CAOM-2 inventory before the tool
    //      deadline fires.
    // Both happen to be 30s today; keep this value and the inner
    // `withApplierTimeout` value in sync, and do not assume removing
    // one is safe because "the other already times out" — they bound
    // different scopes. The `ApplierTimeoutTests`/`ToolTimeoutTests`
    // suites pin both watchdog primitives; `GetDataLinksTimeoutTests`
    // pins this value against the description text.
    var toolTimeoutSeconds: TimeInterval { 30 }

    struct Args: Decodable, Sendable {
        let publisher_id: String?
        let row: Int?
    }

    struct Output: Encodable, Sendable {
        let thumbnails: [String]
        let previews: [String]
        let files: [FileOut]
        let bestDirectFileURL: String?
        /// DataLink `error_message` / unauthorized rows. Empty when every
        /// advertised #this row was usable. When `files[]` is empty this
        /// is why — auth, NotFound, embargo — not a silent miss.
        let faults: [String]
        /// Artefact URIs from the CAOM-2 record. Populated *only* when
        /// DataLink returned no direct files — DataLink's URL-bearing
        /// rows take precedence whenever they exist.
        let caom2Artifacts: [ArtifactOut]
        /// Package-download URL (`/caom2ops/pkg?ID=…`) — works even
        /// when DataLink is silent. Returns a tar containing every
        /// downloadable artefact for the observation.
        let packageDownloadURL: String?
        /// Said when some files are not CADC's: where they are, and what
        /// that means for fetching them (plan 55).
        let note: String?

        struct FileOut: Encodable, Sendable {
            let url: String
            let contentType: String
            let filename: String
            let isUncompressedFITS: Bool
            /// The URL is on CADC or CANFAR, not a partner archive's host.
            let atCADC: Bool
        }

        struct ArtifactOut: Encodable, Sendable {
            /// Canonical artefact URI (`cadc:CFHT/729989p.fits.fz`).
            let uri: String
            /// The plane it belongs to, and that plane's publisher ID: what
            /// `download_observation` takes to fetch it (plan 30 D).
            let productID: String
            let publisherID: String?
            /// `science`, `preview`, `auxiliary`, …
            let productType: String?
            let contentType: String?
            let contentLength: Int64?
            let filename: String
            /// Where the file can be fetched: CADC's link
            /// (`https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/data/pub/JCMT/scuba2_…fits.gz`)
            /// when CADC keeps it, else DataLink's for the same name, else
            /// nil — never a CADC link for a file CADC has no copy of
            /// (`ArtifactStore`).
            let downloadURL: String?
            /// The file is kept at CADC (or its address is on CADC).
            let atCADC: Bool
        }
    }

    /// A DataLink `#this` row, as the wiring gives it.
    typealias File = (url: URL, contentType: String, filename: String, isUncompressedFITS: Bool, atCADC: Bool)
    /// A file of the CAOM-2 record, with its address (`ArtifactStore.address`).
    typealias Artifact = (uri: String, productID: String, publisherID: String?, productType: String?, contentType: String?,
                          contentLength: Int64?, filename: String, downloadURL: URL?, atCADC: Bool)

    /// What to say when some files are not CADC's.
    static func note(files: [File], artifacts: [Artifact]) -> String? {
        let elsewhere = Set(files.filter { !$0.atCADC }.compactMap { $0.url.host })
        let unreachable = artifacts.filter { !$0.atCADC && $0.downloadURL == nil }.count
        var said: [String] = []
        if !elsewhere.isEmpty {
            said.append("CADC catalogues this observation but does not keep its files: they are at \(elsewhere.sorted().joined(separator: ", ")), outside CADC and CANFAR. Each file's atCADC says which; fetching one goes to that host.")
        }
        if unreachable > 0 {
            said.append("\(unreachable) of the record's files are not kept at CADC and DataLink gives no address for them: downloadURL is null.")
        }
        return said.isEmpty ? nil : said.joined(separator: " ")
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_data_links",
        description: "Fetch thumbnail / preview / direct-download URLs for a CADC product by publisher_id (or `row` of the results on screen), plus the full CAOM-2 artefact inventory. **For a single file you can fetch directly from inside a Skaha container**, use `caom2Artifacts[i].downloadURL` — a ready-to-curl HTTPS URL, on `ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/data/pub/<collection>/<file>` when CADC keeps the file. CADC catalogues some collections whose files it does not keep (SDSS at sdss.org, TESS at MAST, NOAO at NOIRLab): there `downloadURL` is DataLink's address on that archive, or null when DataLink gives none, `atCADC` is false, and `note` says where they are; `files[]` and `bestDirectFileURL` are DataLink's, on that archive too. Never build a `/data/pub` URL by hand for such a file: it answers 404. `files[]` is DataLink #this when available (sometimes empty for public-archive-only observations); `caom2Artifacts[]` is the full inventory (science + weight + preview + aux + provenance), always populated when CAOM-2 is reachable. Use `files[]` for whatever DataLink advertises, `caom2Artifacts[]` for direct-by-name fetches and to discover sibling products DataLink suppresses. `packageDownloadURL` always works as a tarball fallback. `caom2Artifacts[]` covers every plane of the observation: each file says its plane (`productID`) and that plane's `publisherID`. To keep one in Research, pass its `filename` as `download_observation`'s `file`, with the `publisherID` it gives. Bounded by two independent 30-second watchdogs: a tool-level deadline around the whole call and a tighter deadline around the DataLink fetch specifically, so the rare DataLink-service hang the 2026-05 QA review documented surfaces as a typed timeout error rather than a multi-minute stall.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            \#(ProductReference.schemaProperties)
          },
          "additionalProperties": false
        }
        """#
    )

    /// Closure shape so the tool doesn't depend on TAPClient / CAOM2Service
    /// directly, keeping unit tests simple. The wiring layer composes
    /// DataLink + CAOM-2 artefact fallback + package-URL builder; the tool
    /// itself just shapes the result for JSON encoding.
    let fetch: @Sendable (_ publisherID: String) async throws -> (
        thumbnails: [URL],
        previews: [URL],
        files: [File],
        artifacts: [Artifact],
        packageDownloadURL: URL?,
        faults: [String]
    )

    /// A row of the results on screen → its publisher ID (plan 54 D3).
    var resolveRow: ProductReference.Resolve = ProductReference.noResults

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let id = try await ProductReference.identifier(publisherID: args.publisher_id, row: args.row, resolve: resolveRow)
        let r = try await fetch(id)
        let files = r.files.map {
            Output.FileOut(
                url: $0.url.absoluteString,
                contentType: $0.contentType,
                filename: $0.filename,
                isUncompressedFITS: $0.isUncompressedFITS,
                atCADC: $0.atCADC
            )
        }
        let ranked = DataLinkFile.preferred(in: r.files.map {
            DataLinkFile(url: $0.url, contentType: $0.contentType, filename: $0.filename)
        })
        let best = ranked?.url.absoluteString
        // Always surface the CAOM-2 inventory regardless of whether
        // DataLink also returned downloadable rows. `files` and
        // `caom2Artifacts` are complementary views: DataLink #this
        // gives URLs you can fetch; CAOM-2 gives every artefact the
        // observation owns (science + weight + preview + aux +
        // provenance). Earlier behaviour silently dropped the
        // inventory when DataLink had any rows, which masked
        // sibling products the agent might want to inspect or
        // package-download separately.
        let artifacts = r.artifacts.map {
            Output.ArtifactOut(
                uri: $0.uri,
                productID: $0.productID,
                publisherID: $0.publisherID,
                productType: $0.productType,
                contentType: $0.contentType,
                contentLength: $0.contentLength,
                filename: $0.filename,
                downloadURL: $0.downloadURL?.absoluteString,
                atCADC: $0.atCADC
            )
        }
        return Output(
            thumbnails: r.thumbnails.map(\.absoluteString),
            previews: r.previews.map(\.absoluteString),
            files: files,
            bestDirectFileURL: best,
            faults: r.faults,
            caom2Artifacts: artifacts,
            packageDownloadURL: r.packageDownloadURL?.absoluteString,
            note: Self.note(files: r.files, artifacts: r.artifacts)
        )
    }
}
