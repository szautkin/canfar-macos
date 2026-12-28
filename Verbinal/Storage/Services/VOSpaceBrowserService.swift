// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Actor for browsing and managing VOSpace files via the ARC REST API.
actor VOSpaceBrowserService {
    let network: NetworkClient

    /// VOSpace base URLs. Defaults match `APIEndpoints.storageBaseURL` (the
    /// `nodes/home` form) plus the parallel `files/home` form for binary
    /// transfer. Both share the same canfar.net host the rest of the app
    /// uses; if `APIEndpoints` ever moves to a different host the storage
    /// URLs follow because they're derived from `nodesBase` not hand-typed.
    /// Where the services are, read on each request (plan 53 A2).
    private let endpointsSource: any EndpointsSource
    nonisolated var nodesBase: String { endpointsSource.current.storageBaseURL }
    // The files base mirrors the nodes base — they're symmetric paths.
    nonisolated private var filesBase: String { nodesBase.replacingOccurrences(of: "/nodes/home", with: "/files/home") }
    private static let vosPrefix = "vos://cadc.nrc.ca~arc/home"

    /// Where each change to storage is recorded — here, where the Storage
    /// screen's and an assistant's are both made (plan 23 C).
    let changes: ChangeLog

    init(network: NetworkClient, endpoints: any EndpointsSource = APIEndpoints(), changes: ChangeLog = .shared) {
        self.network = network
        self.changes = changes
        self.endpointsSource = endpoints
    }

    /// Percent-encode a single path segment (slashes are preserved in input by the caller
    /// splitting on `/` first). Verbinal writes no name with `#`, `?`, `%` or a space
    /// (`StorageName`), but a file made elsewhere may have one, and is read and shared.
    static func encodeSegment(_ segment: String) -> String {
        segment.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? segment
    }

    /// Encode a `/`-separated path, preserving separators but encoding each segment.
    static func encodePath(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false)
            .map { encodeSegment(String($0)) }
            .joined(separator: "/")
    }

    /// A node's `vos://` URI from `<user>/<path>`, each name encoded as in a URL.
    static func nodeURI(for fullPath: String) -> String {
        "\(vosPrefix)/\(encodePath(fullPath))"
    }

    /// A local file's size, its security scope held while asked; 0 when unknown.
    static func fileByteCount(at url: URL) -> Int64 {
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }
        return (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
            ?? (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
            ?? 0
    }

    /// Refuses a write to a path with a name storage cannot take, before
    /// asking: storage would answer 500 — asked again, three times — or
    /// 400, or write it elsewhere.
    private static func checkNames(_ path: String) throws {
        for name in path.split(separator: "/").map(String.init) {
            if let why = StorageName.problem(name) { throw VOSpaceError.unsafeName(why) }
        }
    }

    // MARK: - List

    /// Strip `/home/<user>` (and `..`) so MCP and the Storage UI share one
    /// path contract: relative-from-home, absolute home prefixes accepted.
    func relativePath(_ path: String, username: String) throws -> String {
        do {
            return try VOSpaceRelativePath.normalize(path, username: username)
        } catch VOSpaceRelativePath.Error.traversal {
            throw VOSpaceError.invalidPath
        }
    }

    func listNodes(username: String, path: String = "", limit: Int = 500) async throws -> [VOSpaceNode] {
        let relative = try relativePath(path, username: username)
        let basePath = relative.isEmpty ? Self.encodeSegment(username) : "\(Self.encodeSegment(username))/\(Self.encodePath(relative))"
        // `detail=max` matches the Windows client (`StorageNodeListUrl`) —
        // without it ARC returns bare nodes and the Modified/Size columns
        // stay empty because `#date` / `#length` properties are omitted.
        let urlString = "\(nodesBase)/\(basePath)?detail=max&limit=\(limit)"
        // Storage as it is now, never a copy kept from before (plan 44 F):
        // a listing or a file read again after a write was answered from
        // the URL cache, and the sync took its own write for lost.
        let (data, _) = try await network.get(urlString, accept: "text/xml", fresh: true)
        guard let nodes = String(data: data, encoding: .utf8).flatMap(VOSpaceXMLParser.parseNodeList) else {
            throw VOSpaceError.unreadable(path: relative)
        }
        return nodes
    }

    /// The node at `path` itself — its size, date, and whether anyone may
    /// read it — without its children; nil when it is not there.
    func node(username: String, path: String) async throws -> VOSpaceNode? {
        let relative = try relativePath(path, username: username)
        let basePath = relative.isEmpty ? Self.encodeSegment(username) : "\(Self.encodeSegment(username))/\(Self.encodePath(relative))"
        do {
            let (data, _) = try await network.get("\(nodesBase)/\(basePath)?detail=max&limit=0", accept: "text/xml", fresh: true)
            guard let node = String(data: data, encoding: .utf8).flatMap(VOSpaceXMLParser.parseNode) else {
                throw VOSpaceError.unreadable(path: relative)
            }
            return node
        } catch NetworkError.httpError(404, _) {
            return nil
        }
    }

    // MARK: - Download

    /// Protocol / agent-facing entry — no progress. The Storage UI uses the
    /// overload below so large FITS downloads can drive the shared transfer bar.
    func downloadFile(username: String, path: String) async throws -> (tempURL: URL, filename: String) {
        try await downloadFile(username: username, path: path, expectedTotal: 0, onProgress: nil)
    }

    /// The start of the name of each download's own folder.
    static let downloadFolderPrefix = "verbinal-download-"

    /// Removes a file `downloadFile` gave, once read: it and its own folder.
    static func discard(_ tempURL: URL) {
        let folder = tempURL.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: folder.lastPathComponent.hasPrefix(downloadFolderPrefix) ? folder : tempURL)
    }

    /// Streams to a temp file (not an in-memory `Data` buffer). `expectedTotal`
    /// seeds progress when the server omits `Content-Length` — typically the
    /// listing's `#length` property.
    func downloadFile(
        username: String,
        path: String,
        expectedTotal: Int64,
        onProgress: NetworkClient.TransferProgressHandler?
    ) async throws -> (tempURL: URL, filename: String) {
        try await changes.run("download_from_vospace", "\(path) from storage") {
            try await download(username: username, path: path, expectedTotal: expectedTotal, onProgress: onProgress)
        }
    }

    private func download(
        username: String,
        path: String,
        expectedTotal: Int64,
        onProgress: NetworkClient.TransferProgressHandler?
    ) async throws -> (tempURL: URL, filename: String) {
        let relative = try relativePath(path, username: username)
        guard !relative.isEmpty else { throw VOSpaceError.invalidPath }
        let urlString = "\(filesBase)/\(Self.encodeSegment(username))/\(Self.encodePath(relative))"
        let filename = URL(fileURLWithPath: (relative as NSString).lastPathComponent).lastPathComponent
        do {
            let (location, _) = try await network.downloadFile(
                urlString,
                timeout: RequestTimeout.transfer,
                expectedTotal: expectedTotal,
                onProgress: onProgress,
                fresh: true
            )
            // URLSession's download location is ephemeral — move it, under its
            // own name, into a folder of its own before the system reaps it.
            // One folder for every download: a file a viewer has open from
            // storage is never replaced, nor deleted, by the next download of
            // a file with its name, and two at once never read each other's.
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(Self.downloadFolderPrefix)\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let tempURL = folder.appendingPathComponent(filename)
            do {
                try FileManager.default.moveItem(at: location, to: tempURL)
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
            return (tempURL, filename)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw VOSpaceRequestFailure("Download failed", error)
        }
    }

    // MARK: - Bounded read into memory

    /// Result of an agent-visible bounded read: the slice asked for.
    struct FetchResult: Sendable {
        let data: Data
        /// The whole file's size, when the server said it.
        let totalBytes: Int?
        /// The media type the server gave the file, if any.
        var statedContentType: String? = nil
    }

    /// Read a bounded slice of a VOSpace file directly into memory,
    /// for `read_vospace_file` — the agent-visible counterpart to
    /// `downloadFile`, which writes to the user's local Downloads
    /// and is therefore invisible to the agent. Uses HTTP
    /// `Range: bytes=offset-(offset+maxBytes-1)` to ask the ARC
    /// REST endpoint for just the requested slice; if the server
    /// ignores the Range header (200 instead of 206), the whole file
    /// is sliced here (``slice(_:of:offset:maxBytes:)``).
    ///
    /// Closes the QA finding from 2026-05-15: "three of eight
    /// Skaha jobs in this engagement existed solely to cat file
    /// contents back through stdout because the agent couldn't
    /// see what it just wrote." One round-trip here replaces an
    /// entire follow-up job.
    func fetchBytes(
        username: String,
        path: String,
        offset: Int,
        maxBytes: Int
    ) async throws -> FetchResult {
        guard maxBytes > 0 else {
            throw VOSpaceError.operationFailed("fetchBytes maxBytes must be > 0; got \(maxBytes)")
        }
        guard offset >= 0 else {
            throw VOSpaceError.operationFailed("fetchBytes offset must be >= 0; got \(offset)")
        }
        let relative = try relativePath(path, username: username)
        let urlString = "\(filesBase)/\(Self.encodeSegment(username))/\(Self.encodePath(relative))"
        let (rangeEnd, overflow) = offset.addingReportingOverflow(maxBytes - 1)
        guard !overflow else {
            throw VOSpaceError.operationFailed("fetchBytes offset is too large; got \(offset)")
        }
        let headers = ["Range": "bytes=\(offset)-\(rangeEnd)"]
        do {
            let (data, response) = try await network.get(urlString, additionalHeaders: headers, fresh: true)
            return Self.slice(data, of: response, offset: offset, maxBytes: maxBytes)
        } catch NetworkError.httpError(416, _) {
            // Range Not Satisfiable: the offset is at or past the end.
            return FetchResult(data: Data(), totalBytes: nil)
        }
    }

    /// Part of a file, streamed: no more than `length` bytes are ever held,
    /// whatever ARC answers (plan 47 3.1; `NetworkClient.getRange`).
    func readRange(username: String, path: String, offset: Int, length: Int) async throws -> RangeRead {
        let relative = try relativePath(path, username: username)
        let urlString = "\(filesBase)/\(Self.encodeSegment(username))/\(Self.encodePath(relative))"
        return try await network.getRange(urlString, offset: offset, length: length)
    }

    /// The slice a ranged GET asked for. A 206 is that slice. A 200 is the
    /// whole file — ARC answers some paths so, whatever `Range` said — and
    /// is sliced here at `offset`; keeping its first bytes instead handed a
    /// chunked reader the file's start at every offset.
    static func slice(_ data: Data, of response: HTTPURLResponse, offset: Int, maxBytes: Int) -> FetchResult {
        let stated = response.mimeType
        guard response.statusCode != 206 else {
            return FetchResult(data: Data(data.prefix(maxBytes)), totalBytes: parseContentRangeTotal(response),
                               statedContentType: stated)
        }
        return FetchResult(data: Data(data.dropFirst(offset).prefix(maxBytes)), totalBytes: data.count,
                           statedContentType: stated)
    }

    /// Parse `Content-Range: bytes 0-99/1000` and return the total
    /// (1000 in the example). Returns nil for `*` (size unknown
    /// server-side) or when the header is absent / malformed.
    private static func parseContentRangeTotal(_ response: HTTPURLResponse) -> Int? {
        guard let header = response.value(forHTTPHeaderField: "Content-Range") else {
            return nil
        }
        guard let slash = header.lastIndex(of: "/") else { return nil }
        let totalStr = header[header.index(after: slash)...]
        if totalStr == "*" { return nil }
        return Int(totalStr)
    }

    // MARK: - What is made

    /// Posted as a folder or file is made in storage, whoever makes it:
    /// `path` from home, and `initiator` (`Initiator`'s raw value). The
    /// app's record of what assistants made forgets what the person makes
    /// (plan 95 O2).
    nonisolated static let madeNotification = Notification.Name("VerbinalVOSpaceMade")

    private static func made(_ relative: String) {
        NotificationCenter.default.post(name: madeNotification, object: nil,
                                        userInfo: ["path": relative, "initiator": Initiator.current.rawValue])
    }

    // MARK: - Upload

    /// Protocol / agent-facing entry — no progress. The Storage UI uses the
    /// overload below so large FITS uploads can drive a determinate bar.
    func uploadFile(username: String, remotePath: String, fileURL: URL) async throws {
        try await uploadFile(username: username, remotePath: remotePath, fileURL: fileURL, onProgress: nil)
    }

    func uploadFile(
        username: String,
        remotePath: String,
        fileURL: URL,
        onProgress: NetworkClient.TransferProgressHandler?
    ) async throws {
        try await changes.run("upload_to_vospace", "\(fileURL.lastPathComponent) to storage at \(remotePath)") {
            try await upload(username: username, remotePath: remotePath, fileURL: fileURL, onProgress: onProgress)
        }
    }

    private func upload(
        username: String,
        remotePath: String,
        fileURL: URL,
        onProgress: NetworkClient.TransferProgressHandler?
    ) async throws {
        let relative = try relativePath(remotePath, username: username)
        try Self.checkNames(relative)
        let urlString = "\(filesBase)/\(Self.encodeSegment(username))/\(Self.encodePath(relative))"

        // Sandbox: the source file came from an NSOpenPanel pick by the user,
        // possibly in an earlier transaction. Re-grant access for the read
        // window. The pair is a no-op for files the sandbox already trusts
        // (e.g., temp dir), so it's safe to apply universally.
        let didStart = fileURL.startAccessingSecurityScopedResource()
        defer { if didStart { fileURL.stopAccessingSecurityScopedResource() } }

        let fileSize = Self.fileByteCount(at: fileURL)

        do {
            // Small files: in-memory PUT so CADC gets a real Content-Length
            // body (same shape as `upload_text_to_vospace`). `upload(fromFile:)`
            // on a sandbox-invisible URL was creating 0-byte nodes.
            let smallFileCap: Int64 = 32 * 1024 * 1024
            if fileSize > 0, fileSize <= smallFileCap {
                let data = try Data(contentsOf: fileURL)
                guard !data.isEmpty else {
                    throw VOSpaceError.operationFailed("Upload failed: local file is empty")
                }
                _ = try await network.put(
                    urlString,
                    body: data,
                    contentType: "application/octet-stream",
                    timeout: RequestTimeout.transfer
                )
            } else {
                _ = try await network.putFile(
                    urlString,
                    fileURL: fileURL,
                    contentType: "application/octet-stream",
                    timeout: RequestTimeout.transfer,
                    onProgress: onProgress
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw VOSpaceRequestFailure("Upload failed", error)
        }
        Self.made(relative)
    }

    // MARK: - Create Folder

    func createFolder(username: String, parentPath: String, folderName: String) async throws {
        let shown = parentPath.isEmpty ? folderName : "\(parentPath)/\(folderName)"
        try await changes.run("vospace_mkdir", "folder \(shown) in storage") {
            try await makeFolder(username: username, parentPath: parentPath, folderName: folderName)
        }
    }

    /// Makes sure the folder at `path` is there, parents first, asking
    /// before creating (plan 36 2.9): a folder already there is not made
    /// again — storage refuses that (409), and the log kept a failed change.
    func ensureFolder(username: String, path: String) async throws {
        var parent = ""
        var missing = false
        for folder in try relativePath(path, username: username).split(separator: "/").map(String.init) {
            let here = parent.isEmpty ? folder : "\(parent)/\(folder)"
            // Below a folder just made, nothing is there yet.
            if missing {
                try await createFolder(username: username, parentPath: parent, folderName: folder)
            } else if let there = try await node(username: username, path: here) {
                guard there.type != .dataNode else {
                    throw VOSpaceError.operationFailed(String(localized: "\(here) is a file in your storage, not a folder"))
                }
            } else {
                try await createFolder(username: username, parentPath: parent, folderName: folder)
                missing = true
            }
            parent = here
        }
    }

    private func makeFolder(username: String, parentPath: String, folderName: String) async throws {
        let parent = try relativePath(parentPath, username: username)
        try Self.checkNames(parent.isEmpty ? folderName : "\(parent)/\(folderName)")
        let fullPath = parent.isEmpty ? "\(username)/\(folderName)" : "\(username)/\(parent)/\(folderName)"
        let nodeURI = Self.nodeURI(for: fullPath)
        let xml = VOSpaceXMLParser.buildContainerNodeXml(nodeURI: nodeURI)

        let urlString = "\(nodesBase)/\(Self.encodePath(fullPath))"
        guard let body = xml.data(using: .utf8) else {
            throw VOSpaceError.operationFailed("Could not encode folder XML")
        }
        do {
            _ = try await network.put(urlString, body: body, contentType: "text/xml")
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw VOSpaceRequestFailure("Create folder failed", error)
        }
        Self.made(parent.isEmpty ? folderName : "\(parent)/\(folderName)")
    }

    // MARK: - ACL (sharing)

    /// Update a node's sharing properties via VOSpace setNode. Three-valued
    /// per dimension: `nil` = leave unchanged, `[]` = revoke all groups,
    /// values = replace the whole list. Groups are full GMS URIs
    /// (`ivo://cadc.nrc.ca/gms?Name`). Wire protocol matches the Windows
    /// client: GET the node first (setNode must echo the existing type and
    /// cannot change it; also confirms existence), then POST the setNode
    /// document to the same URL.
    func setNodeACL(
        username: String,
        path: String,
        groupRead: [String]?,
        groupWrite: [String]?,
        isPublic: Bool?
    ) async throws {
        try await changes.run("set_vospace_acl", "sharing of \(path.isEmpty ? "home" : path) in storage") {
            try await setACL(username: username, path: path, groupRead: groupRead, groupWrite: groupWrite, isPublic: isPublic)
        }
    }

    private func setACL(
        username: String,
        path: String,
        groupRead: [String]?,
        groupWrite: [String]?,
        isPublic: Bool?
    ) async throws {
        let relative = try relativePath(path, username: username)
        let fullPath = relative.isEmpty ? username : "\(username)/\(relative)"
        let urlString = "\(nodesBase)/\(Self.encodePath(fullPath))"

        let (data, _) = try await network.get("\(urlString)?detail=min", accept: "text/xml", fresh: true)
        guard let currentXML = String(data: data, encoding: .utf8) else {
            throw VOSpaceError.invalidResponse
        }
        let nodeType = VOSpaceXMLParser.parseRootNodeType(currentXML)

        let xml = VOSpaceXMLParser.buildSetACLNodeXml(
            nodeURI: Self.nodeURI(for: fullPath),
            nodeType: nodeType,
            groupRead: groupRead,
            groupWrite: groupWrite,
            isPublic: isPublic
        )
        guard let body = xml.data(using: .utf8) else {
            throw VOSpaceError.operationFailed("Could not encode ACL XML")
        }
        do {
            _ = try await network.post(urlString, body: body, contentType: "text/xml")
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw VOSpaceError.operationFailed("Set ACL failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - Errors

/// A request to storage that failed, in words, keeping what it failed with:
/// the sync asks again after a passing one, and knows a 404 for "not there".
struct VOSpaceRequestFailure: LocalizedError {
    let message: String
    let underlying: any Error

    init(_ what: String, _ underlying: any Error) {
        message = "\(what): \(underlying.localizedDescription)"
        self.underlying = underlying
    }

    init(message: String, underlying: any Error) {
        self.message = message
        self.underlying = underlying
    }

    var errorDescription: String? { message }
}

enum VOSpaceError: LocalizedError, Equatable {
    case invalidResponse
    /// Storage's answer about the folder or file at `path` is not whole, or is no answer of its own: what is
    /// there is not known, so it is neither empty nor missing.
    case unreadable(path: String)
    case invalidPath
    case operationFailed(String)
    /// Recursive walk hit the safety cap; `deleted` nodes are already gone.
    case recursiveDeleteCapExceeded(deleted: Int, path: String)
    /// A name storage cannot take (`StorageName.problem`), refused before
    /// asking: asked, storage answers 500 or 400, or writes elsewhere.
    case unsafeName(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "Invalid VOSpace response"
        case .unreadable(let path):
            let name = path.split(separator: "/").last.map(String.init) ?? String(localized: "Home")
            return String(localized: "Storage's answer for “\(name)” could not be read. A name in it with an accent or a special character can cause this: rename it in a session.")
        case .invalidPath: return "Invalid path"
        case .operationFailed(let msg): return msg
        case .unsafeName(let why): return why
        case .recursiveDeleteCapExceeded(let deleted, let path):
            return String(
                format: String(localized: "Folder delete stopped after %lld items (safety limit of %lld). Retry to continue from “%@”."),
                deleted,
                Int64(VOSpaceBrowserService.recursiveDeleteCap),
                path
            )
        }
    }
}
