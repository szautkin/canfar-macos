// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log
import VerbinalKit

/// Downloads observation files from CADC.
/// Uses URLSession.download to fetch to a temp file, then moves to user-chosen location.
actor DownloadService {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "Downloads")
    private let session: URLSession
    /// Where the services are, read on each request (plan 53 A2).
    private let endpointsSource: any EndpointsSource
    nonisolated private var endpoints: APIEndpoints { endpointsSource.current }
    private let caom2: CAOM2Service
    private let tasks: TaskRegistry
    /// Where each download is recorded — here, whoever asks (plan 23 C).
    private let changes: ChangeLog

    init(
        session: URLSession = .shared,
        endpoints: any EndpointsSource = TAPConfig.source,
        caom2: CAOM2Service = CAOM2Service(),
        tasks: TaskRegistry = .shared,
        changes: ChangeLog = .shared
    ) {
        self.tasks = tasks
        self.changes = changes
        self.session = session
        self.endpointsSource = endpoints
        self.caom2 = caom2
    }

    // MARK: - A file's headers, read where it is (plan 55 1.5)

    /// A source that reads the archive's file `artifact` where it is, by
    /// HTTP ranges: its headers cost a request or two, never the file. Nil
    /// when it has no address or its size cannot be learnt.
    func remoteSource(of artifact: CAOM2Observation.Artifact) async -> (any CubeDataSource)? {
        guard let url = endpoints.dataPubURL(forArtifactURI: artifact.uri) else { return nil }
        let session = session
        let read: @Sendable (Int, Int) async throws -> RangeRead = { offset, length in
            var request = URLRequest(url: url, timeoutInterval: RequestTimeout.standard)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            return try await session.rangeRead(request, offset: offset, length: length)
        }
        var size = artifact.contentLength.map(Int.init) ?? 0
        if size <= 0 { size = (try? await read(0, 2880).totalBytes) ?? 0 }
        guard size > 0 else { return nil }
        return RemoteCubeDataSource(name: PlaneSpectra.File.name(of: artifact.uri), size: size) { offset, length in
            let got = try await read(offset, length)
            guard got.honoredRange || offset == 0 else { throw RangeNotSupported() }
            return got.data
        }
    }

    /// Which of `observation`'s files — the plane `productID` names, else its
    /// spectra — hold a spectrum, from their headers.
    func spectrumFiles(in observation: CAOM2Observation, productID: String) async -> [PlaneSpectra.File] {
        await PlaneSpectra.find(in: PlaneSpectra.planes(of: observation, productID: productID)) { artifact in
            await self.remoteSource(of: artifact)
        }
    }

    /// Download an observation file to a temporary location.
    /// Prefers DataLink `#this`, then CAOM-2 `productType: science`
    /// artifacts (the ESPaDOnS / package-fallback path that otherwise
    /// yields a 0-byte `pkg-*.txt`), then `/caom2ops/pkg`.
    /// Fetches the observation's file — on the activity bar, whoever asked.
    func downloadToTemp(publisherID: String) async throws -> (tempURL: URL, suggestedFilename: String) {
        try await tasks.track(.download, Self.label(publisherID)) { _ in
            try await self.changes.run("download_observation", "observation \(publisherID)") {
                try await self.fetchWhole(publisherID: publisherID)
            }
        }
    }

    /// Fetches one of the observation's files by name — `oezt010e0_x1d.fits`
    /// rather than the `_flt` the observation's best pick would be — from
    /// DataLink, else the archive's record of its plane. Names come from
    /// `get_data_links` (`files[].filename`, `caom2Artifacts[].filename`).
    func downloadToTemp(publisherID: String, file: String) async throws -> (tempURL: URL, suggestedFilename: String) {
        try await tasks.track(.download, Self.label(publisherID, file: file)) { _ in
            try await self.changes.run("download_observation", "\(file) of observation \(publisherID)") {
                try await self.fetch(file, of: publisherID)
            }
        }
    }

    /// Fetches one of the observation's files by its archive URI —
    /// `cadc:CFHT/1525350p.fits.fz`, as the Files tab lists it, any plane's
    /// (plan 34 F).
    func downloadToTemp(artifactURI uri: String, publisherID: String) async throws -> (tempURL: URL, suggestedFilename: String) {
        let name = (uri as NSString).lastPathComponent
        return try await tasks.track(.download, Self.label(publisherID, file: name)) { _ in
            try await self.changes.run("download_observation", "\(name) of observation \(publisherID)") {
                guard let url = self.endpoints.dataPubURL(forArtifactURI: uri) else {
                    throw SearchError.networkError(ArtifactStore.keptAtCADC(uri) || !uri.contains(":")
                        ? "\(uri) has no download address" : Self.notKept(name))
                }
                return try await self.fetchToTemp(url: url, publisherID: publisherID, suggested: name)
            }
        }
    }

    private func fetch(_ file: String, of publisherID: String) async throws -> (tempURL: URL, suggestedFilename: String) {
        if let link = await resolveDataLink(publisherID: publisherID).directFiles.first(where: { $0.filename == file }) {
            return try await fetchToTemp(url: link.url, publisherID: publisherID, suggested: file)
        }
        // Its failure is said as it is: a dead link is not a missing file.
        let observation = try await caom2.fetch(publisherID: publisherID)
        let artifact = Self.planeArtifacts(of: publisherID, in: observation)
            .first { ($0.uri as NSString).lastPathComponent == file }
        if let artifact, !ArtifactStore.keptAtCADC(artifact.uri) {
            throw SearchError.networkError(Self.notKept(file))
        }
        guard let artifact, let url = endpoints.dataPubURL(forArtifactURI: artifact.uri) else {
            // Another plane of the observation may hold it: get_data_links lists
            // every plane's files. Said, with that plane's ID — never fetched
            // into this one's record (plan 30 D).
            if let sibling = Self.sibling(of: publisherID, holding: file, in: observation) {
                throw SearchError.networkError("\(file) is in \(sibling), not \(publisherID): download it from that publisher ID.")
            }
            throw SearchError.networkError("\(publisherID) has no file named \(file) — get_data_links lists its files.")
        }
        return try await fetchToTemp(url: url, publisherID: publisherID, suggested: file)
    }

    private func fetchWhole(publisherID: String) async throws -> (tempURL: URL, suggestedFilename: String) {
        let datalink = await resolveDataLink(publisherID: publisherID)
        if let directURL = datalink.bestDirectFileURL {
            Self.logger.info("Using DataLink direct URL: \(directURL.lastPathComponent)")
            return try await fetchToTemp(url: directURL, publisherID: publisherID)
        }
        if let artifact = await resolveScienceArtifact(publisherID: publisherID) {
            Self.logger.info("Using CAOM-2 science artifact: \(artifact.filename)")
            return try await fetchToTemp(url: artifact.url, publisherID: publisherID, suggested: artifact.filename)
        }
        guard var components = URLComponents(string: endpoints.caom2PkgURL) else {
            throw SearchError.networkError("Invalid download URL")
        }
        components.setQueryItemsEncodingPlus([URLQueryItem(name: "ID", value: publisherID)])
        guard let pkgURL = components.url else {
            throw SearchError.networkError("Invalid download URL")
        }
        Self.logger.info("DataLink and CAOM-2 artifacts unavailable, falling back to /pkg")
        let result = try await fetchToTemp(url: pkgURL, publisherID: publisherID, requireUsable: false)
        guard let problem = DownloadedFileCheck.problem(at: result.tempURL) else {
            return result
        }
        // An empty package (0 bytes, or an empty tar) — try artifacts once
        // more in case CAOM-2 was briefly unavailable on the first pass.
        deleteFileLoggingFailure(at: result.tempURL)
        Self.discardStaging(of: result.tempURL)
        if let artifact = await resolveScienceArtifact(publisherID: publisherID) {
            Self.logger.info("pkg was empty; retrying CAOM-2 science artifact: \(artifact.filename)")
            return try await fetchToTemp(url: artifact.url, publisherID: publisherID, suggested: artifact.filename)
        }
        let faultNote = datalink.faults.isEmpty
            ? ""
            : " (DataLink: \(datalink.faults.joined(separator: "; ")))"
        throw SearchError.networkError(
            "\(problem.message) Nothing to keep for \(publisherID): no DataLink #this and no CAOM-2 science artifact\(faultNote)."
        )
    }

    /// Download `url` — a cutout, or any file CADC serves — to a temporary
    /// file named `suggestedFilename`.
    func downloadToTemp(url: URL, suggestedFilename: String, publisherID: String) async throws -> (tempURL: URL, suggestedFilename: String) {
        try await tasks.track(.download, Self.label(publisherID, file: suggestedFilename)) { _ in
            try await self.changes.run("download_cutout", "\(suggestedFilename) of observation \(publisherID)") {
                try await self.fetchToTemp(url: url, publisherID: publisherID, suggested: suggestedFilename)
            }
        }
    }

    /// A file CADC catalogues but does not keep, and DataLink gives no address for.
    static func notKept(_ file: String) -> String {
        String(localized: "CADC does not keep \(file): its collection's files are at their own archive, and DataLink gives no address for it.")
    }

    /// "Download M31 (MegaPipe…)" — the observation, or the file when there is one.
    private static func label(_ publisherID: String, file: String? = nil) -> String {
        String(localized: "Download \(file ?? PublisherID(publisherID)?.observationID ?? publisherID)")
    }

    private func fetchToTemp(
        url: URL,
        publisherID: String,
        suggested: String? = nil,
        requireUsable: Bool = true
    ) async throws -> (tempURL: URL, suggestedFilename: String) {
        let request = URLRequest(url: url)
        let (tempURL, response) = try await session.recordedDownload(for: request)

        // Whatever is not moved on — a refused answer, a failed move — goes.
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw SearchError.networkError("Download failed (HTTP \(code))")
        }

        var name = suggested ?? extractFilename(from: httpResponse, publisherID: publisherID)
        name = Self.uniqueSuggestedFilename(publisherID: publisherID, suggested: name)

        // A folder of its own: two downloads of one name never share a file.
        let folder = try Self.makeStagingFolder()
        let stableTemp = folder.appendingPathComponent(name)
        try FileManager.default.moveItem(at: tempURL, to: stableTemp)

        let size = fileSize(at: stableTemp) ?? 0
        // The announced length only counts when the body was not re-encoded on the way.
        let encoded = !(["", "identity"].contains(httpResponse.value(forHTTPHeaderField: "Content-Encoding")?.lowercased() ?? ""))
        let expected = encoded ? nil : httpResponse.expectedContentLength
        // A body cut short is never kept; an empty one may be asked for again.
        let problem = DownloadedFileCheck.problem(at: stableTemp, expectedBytes: expected)
        var refused = requireUsable
        if case .shortOf? = problem { refused = true }
        if refused, let problem {
            deleteFileLoggingFailure(at: stableTemp)
            Self.discardStaging(of: stableTemp)
            throw SearchError.networkError("\(name): \(problem.message)")
        }

        Self.logger.info("Downloaded to temp: \(name) (\(size) bytes)")
        return (stableTemp, name)
    }

    /// The publisher ID of the observation's other plane that holds `file`.
    private static func sibling(of publisherID: String, holding file: String,
                                in observation: CAOM2Observation) -> String? {
        guard let plane = observation.planes.first(where: { plane in
            plane.artifacts.contains { ($0.uri as NSString).lastPathComponent == file }
        }) else { return nil }
        return PublisherID.sibling(of: publisherID, product: plane.productID).flatMap { $0 == publisherID ? nil : $0 }
    }

    /// The artifacts of the plane `publisherID` names — only that plane's:
    /// a MegaPipe tile's u-band ID must not fetch its g-band sibling. Every
    /// plane's when the ID names no product.
    private static func planeArtifacts(of publisherID: String,
                                       in observation: CAOM2Observation) -> [CAOM2Observation.Artifact] {
        guard let id = PublisherID(publisherID), !id.productID.isEmpty else {
            return observation.planes.flatMap(\.artifacts)
        }
        return ResearchRecordDetails.plane(of: id, in: observation)?.artifacts ?? []
    }

    /// Prefer uncompressed FITS science artifacts, then any science product.
    private func resolveScienceArtifact(publisherID: String) async -> (url: URL, filename: String)? {
        var science: [(url: URL, filename: String, length: Int64, uncompressed: Bool)] = []
        // Without the archive's record, the package is the fallback.
        guard let observation = try? await caom2.fetch(publisherID: publisherID) else { return nil }
        for a in Self.planeArtifacts(of: publisherID, in: observation) {
            let type = (a.productType ?? "").lowercased()
            guard type == "science" else { continue }
            guard let url = endpoints.dataPubURL(forArtifactURI: a.uri) else { continue }
            let filename = (a.uri as NSString).lastPathComponent
            let lower = filename.lowercased()
            let uncompressed = lower.hasSuffix(".fits") || lower.hasSuffix(".fit") || lower.hasSuffix(".fts")
            science.append((url, filename, a.contentLength ?? 0, uncompressed))
        }
        let best = science.first(where: \.uncompressed) ?? science.max(by: { $0.length < $1.length })
        return best.map { ($0.url, $0.filename) }
    }

    /// Make pkg-fallback names unique per observation so bulk downloads
    /// don't collide on a shared `pkg.txt`.
    static func uniqueSuggestedFilename(publisherID: String, suggested: String) -> String {
        let safe = sanitizeFilename(suggested)
        let generic = safe.isEmpty
            || safe.lowercased().hasPrefix("pkg")
            || safe.lowercased() == "unknown"
        if generic {
            let derived = filename(fromPublisherID: publisherID, contentType: "application/fits")
            return derived.isEmpty ? "observation.fits" : derived
        }
        return safe
    }

    private static let stagingPrefix = "download-"

    /// A new folder of its own for files on their way to Research.
    static func makeStagingFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(stagingPrefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Removes the folder a download was held in, once nothing is left in it.
    static func discardStaging(of file: URL) {
        let folder = file.deletingLastPathComponent()
        guard folder.lastPathComponent.hasPrefix(stagingPrefix),
              (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Delete a file at a given URL.
    func deleteFile(at url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    /// Delete a file, logging (rather than throwing) any failure so callers
    /// in fire-and-forget cleanup paths — save-panel cancel, observation
    /// delete — don't have to swallow disk errors with a bare `try?`.
    ///
    /// A missing file is treated as success (the `deleteFile` guard makes it
    /// a no-op). Returns `false` only when an actual removal failed (e.g.
    /// permission denied, device offline), after writing a warning to the
    /// unified log under the `Downloads` category for diagnostics.
    @discardableResult
    func deleteFileLoggingFailure(at url: URL) -> Bool {
        do {
            try deleteFile(at: url)
            return true
        } catch {
            Self.logger.warning(
                "Failed to delete file at \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    /// Get file size at a URL.
    func fileSize(at url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return attrs[.size] as? Int64
    }

    // MARK: - DataLink Resolution

    /// Resolve DataLink to find direct FITS file URL (#this semantic).
    /// Returns an empty result if DataLink fails.
    private func resolveDataLink(publisherID: String) async -> DataLinkResult {
        guard var components = URLComponents(string: endpoints.datalinkURL) else {
            return DataLinkResult(thumbnails: [], previews: [], directFiles: [])
        }
        components.setQueryItemsEncodingPlus([
            URLQueryItem(name: "id", value: publisherID),
            URLQueryItem(name: "request", value: "downloads-only"),
        ])
        guard let url = components.url else {
            return DataLinkResult(thumbnails: [], previews: [], directFiles: [])
        }

        do {
            var request = URLRequest(url: url)
            request.setValue("application/x-votable+xml", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.recordedData(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200,
                  let xml = String(data: data, encoding: .utf8) else {
                return DataLinkResult(thumbnails: [], previews: [], directFiles: [])
            }
            return DataLinkResult.fromVOTable(xml)
        } catch {
            Self.logger.warning("DataLink resolution failed: \(error.localizedDescription)")
            return DataLinkResult(thumbnails: [], previews: [], directFiles: [])
        }
    }

    // MARK: - Private

    // `internal` (not `private`) so the filename derivation/sanitization is
    // unit-testable without a live download.
    func extractFilename(from response: HTTPURLResponse, publisherID: String) -> String {
        // Try Content-Disposition header
        if let disposition = response.value(forHTTPHeaderField: "Content-Disposition"),
           let raw = Self.dispositionFilename(disposition) {
            let safe = Self.sanitizeFilename(raw)
            if !safe.isEmpty { return safe }
        }

        // Try suggested filename from response
        if let suggested = response.suggestedFilename, !suggested.isEmpty, suggested != "Unknown" {
            return Self.sanitizeFilename(suggested)
        }

        // Fall back to a name derived from the publisher id + content type.
        return Self.filename(
            fromPublisherID: publisherID,
            contentType: response.value(forHTTPHeaderField: "Content-Type") ?? ""
        )
    }

    /// The `filename` parameter of a `Content-Disposition` header, whatever
    /// its case and whatever follows it; a quoted `;` is part of the name.
    private static func dispositionFilename(_ header: String) -> String? {
        var parameters = [""]
        var quoted = false
        for character in header {
            if character == "\"" { quoted.toggle() }
            if character == ";", !quoted { parameters.append("") } else { parameters[parameters.count - 1].append(character) }
        }
        let key = "filename="
        guard let found = parameters.map({ $0.trimmingCharacters(in: .whitespaces) })
            .first(where: { $0.lowercased().hasPrefix(key) }) else { return nil }
        return String(found.dropFirst(key.count)).trimmingCharacters(in: .init(charactersIn: "\"' "))
    }

    /// Derive a safe filename from a CADC publisher id
    /// (`ivo://cadc.nrc.ca/COLLECTION?OBSID/PRODUCTID`) and the response
    /// content type, for when the server gives us no usable Content-Disposition
    /// or suggested name. Pure + `internal` so it can be unit-tested directly.
    static func filename(fromPublisherID publisherID: String, contentType: String) -> String {
        let productID: String
        if let lastSlash = publisherID.lastIndex(of: "/") {
            productID = String(publisherID[publisherID.index(after: lastSlash)...])
        } else if let questionMark = publisherID.lastIndex(of: "?") {
            productID = String(publisherID[publisherID.index(after: questionMark)...])
        } else {
            productID = "observation"
        }

        let type = contentType.lowercased()
        let ext: String
        if type.contains("tar") {
            ext = ".tar"
        } else if type.contains("fits") {
            ext = ".fits"
        } else if type.contains("gz") {
            ext = ".fits.gz"
        } else {
            ext = ""
        }

        return sanitizeFilename(productID + ext)
    }

    /// Strip any path separators and parent-directory traversal from a server-supplied
    /// filename so it cannot escape the temp directory when appended.
    static func sanitizeFilename(_ name: String) -> String {
        // Keep only the last path component, then strip illegal characters.
        let last = (name as NSString).lastPathComponent
        let disallowed = CharacterSet(charactersIn: "/\\:\u{0}")
        let safe = last.components(separatedBy: disallowed).joined()
        // "." and ".." name a folder, never a file in one.
        return safe == "." || safe == ".." ? "" : safe
    }
}
