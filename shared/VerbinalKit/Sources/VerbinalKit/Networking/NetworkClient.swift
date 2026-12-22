// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

public actor NetworkClient {
    let session: URLSession
    /// Where every request it sends is recorded (plan 23).
    let ledger: RequestLedger
    public private(set) var token: String?
    /// Hosts the bearer token may be attached to. Token is *not* sent to any
    /// other host — important defense against forwarding the user's CADC
    /// credential to a third-party `accessURL` returned by DataLink or VOSpace.
    /// Hostnames are matched suffix-style (so `ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca`
    /// matches the catch-all `cadc-ccda.hia-iha.nrc-cnrc.gc.ca`); empty list
    /// means "send to nothing", which is the safe default for clients that
    /// haven't configured an allow-list.
    public private(set) var trustedAuthHostSuffixes: [String]

    private static let jsonDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        return decoder
    }()

    /// Which 401 of one request the host is asked about (plan 34 A): the
    /// first, or a second after the retry the first allowed.
    public enum UnauthorizedAttempt: Sendable, Equatable {
        case first
        case again
    }

    /// Optional callback invoked when a request returns 401 — the host
    /// surface (`AppState`) plugs in a token refresh / re-prompt here.
    /// Returns `true` if the client should retry the request, with the
    /// token stamped again; `false` if the 401 should propagate as
    /// `NetworkError.unauthorized`. A request is retried at most twice.
    public typealias UnauthorizedHandler = @Sendable (UnauthorizedAttempt) async -> Bool
    var onUnauthorized: UnauthorizedHandler?

    /// Told when a service is not there (`NetworkClient+ServiceTrouble`).
    var onServiceTrouble: TroubleHandler?

    public init(
        session: URLSession = .shared,
        trustedAuthHostSuffixes: [String] = NetworkClient.defaultCADCHosts,
        ledger: RequestLedger = .shared
    ) {
        self.session = session
        self.trustedAuthHostSuffixes = trustedAuthHostSuffixes
        self.ledger = ledger
        RequestService.addDeploymentHosts(trustedAuthHostSuffixes)
    }

    public func setUnauthorizedHandler(_ handler: UnauthorizedHandler?) {
        self.onUnauthorized = handler
    }

    // MARK: - Mutable configuration
    //
    // Concurrency contract: `NetworkClient` is an `actor`, so the config
    // mutators below and `execute` are serialized through the actor's
    // executor — there is no torn read/write. What is *not* promised is a
    // happens-before relationship between a config update and an in-flight
    // request: a `setToken` issued concurrently with an outstanding `get`/
    // `post` may or may not be observed by that request, since the request
    // may already have stamped (or skipped) its Authorization header before
    // the write is serialized. The token a request uses always reflects one
    // of the serialized writes — never a partially-applied value — but
    // callers must not assume an awaited mutator retroactively affects
    // requests that were started before it. To order an update ahead of a
    // request, `await` the mutator before issuing the request.

    /// Set the bearer token attached to requests bound for trusted hosts.
    /// See the concurrency contract above: ordering relative to in-flight
    /// requests is not guaranteed; `await` this before issuing a request
    /// that must see the new token.
    public func setToken(_ token: String?) {
        self.token = token
    }

    /// Replace the host allow-list the bearer token may be attached to.
    /// See the concurrency contract above for ordering relative to in-flight
    /// requests.
    public func setTrustedAuthHostSuffixes(_ hosts: [String]) {
        self.trustedAuthHostSuffixes = hosts
        RequestService.addDeploymentHosts(hosts)
    }

    /// Atomically set the token and host allow-list together. Because both
    /// writes happen within a single actor-isolated call, no request can
    /// observe one without the other (e.g. a new token paired with a stale
    /// allow-list). Prefer this when both values change as a unit, such as on
    /// sign-in. Ordering relative to *already in-flight* requests is still not
    /// guaranteed — see the concurrency contract above.
    public func configure(token: String?, trustedAuthHostSuffixes hosts: [String]) {
        self.token = token
        self.trustedAuthHostSuffixes = hosts
        RequestService.addDeploymentHosts(hosts)
    }

    // MARK: - HTTP Methods

    /// `allowAuthRetry: false` opts a request out of the `onUnauthorized`
    /// interceptor. REQUIRED for the auth flow's own requests (/whoami
    /// validation, /login): the interceptor's recovery path issues those
    /// very requests, so letting them re-enter it on 401 recurses without
    /// bound — the launch-time symptom is an app stuck on "Checking
    /// authentication…" hammering /whoami forever.
    /// `fresh: true` never answers from the local URL cache: for what can
    /// change under the same URL, such as the person's storage.
    public func get(
        _ urlString: String,
        accept: String? = nil,
        additionalHeaders: [String: String]? = nil,
        timeout: TimeInterval = RequestTimeout.standard,
        allowAuthRetry: Bool = true,
        fresh: Bool = false
    ) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest(urlString, method: "GET", timeout: timeout)
        if fresh { request.cachePolicy = .reloadIgnoringLocalCacheData }
        if let accept {
            request.setValue(accept, forHTTPHeaderField: "Accept")
        }
        if let additionalHeaders {
            for (k, v) in additionalHeaders {
                request.setValue(v, forHTTPHeaderField: k)
            }
        }
        return try await execute(request, allowAuthRetry: allowAuthRetry)
    }

    public func getText(_ urlString: String, additionalHeaders: [String: String]? = nil,
                        timeout: TimeInterval = RequestTimeout.standard, allowAuthRetry: Bool = true) async throws -> String {
        let (data, _) = try await get(urlString, additionalHeaders: additionalHeaders, timeout: timeout, allowAuthRetry: allowAuthRetry)
        // A stray byte in a job's log is one replacement character, not an empty log.
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func getJSON<T: Decodable>(_ urlString: String, type: T.Type) async throws -> T {
        let (data, _) = try await get(urlString, accept: "application/json")
        return try Self.jsonDecoder.decode(T.self, from: data)
    }

    public func delete(_ urlString: String) async throws -> HTTPURLResponse {
        let request = try makeRequest(urlString, method: "DELETE")
        let (_, response) = try await execute(request)
        return response
    }

    public func put(
        _ urlString: String,
        body: Data,
        contentType: String,
        timeout: TimeInterval = RequestTimeout.transfer
    ) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest(urlString, method: "PUT", timeout: timeout)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try await execute(request)
    }

    /// Byte-progress callback shared by streaming uploads and downloads.
    /// `bytesTotal` may be a caller-supplied fallback when the session
    /// reports `NSURLSessionTransferSizeUnknown`.
    public typealias TransferProgressHandler = @Sendable (_ bytesTransferred: Int64, _ bytesTotal: Int64) -> Void

    /// Stream a file from disk via `PUT`. Uses `URLSession.upload(for:fromFile:)`
    /// so the body is read incrementally instead of being materialised into
    /// memory. Progress uses the async overload's per-request task delegate
    /// (`didSendBodyData`). Task cancellation cancels the transfer.
    public func putFile(
        _ urlString: String,
        fileURL: URL,
        contentType: String,
        timeout: TimeInterval = RequestTimeout.transfer,
        onProgress: TransferProgressHandler? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var request = try makeRequest(urlString, method: "PUT", timeout: timeout)
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")

        let fileSize: Int64 = {
            if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                return Int64(size)
            }
            return (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?
                .int64Value ?? 0
        }()

        if let onProgress, fileSize > 0 {
            onProgress(0, fileSize)
        }

        return try await retryUnauthorized(original: request) {
            try await self.putFileOnce(
                request: $0,
                fileURL: fileURL,
                fileSize: fileSize,
                onProgress: onProgress
            )
        }
    }

    /// Single PUT attempt — extracted so a 401 can restamp the bearer
    /// token and retry without duplicating the stream/progress setup.
    private func putFileOnce(
        request: URLRequest,
        fileURL: URL,
        fileSize: Int64,
        onProgress: TransferProgressHandler?
    ) async throws -> (Data, HTTPURLResponse) {
        let delegate = onProgress.map {
            TransferProgressTaskDelegate(fallbackTotal: fileSize, onProgress: $0)
        }
        let session = session
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await sendReportingTrouble(request) { request in
                if let delegate {
                    return try await session.upload(for: request, fromFile: fileURL, delegate: delegate)
                }
                return try await session.upload(for: request, fromFile: fileURL)
            }
        } catch {
            throw mapTransferCancellation(error)
        }
        return try validateTransferResponse(data: data, response: response)
    }

    /// Stream a remote file to a temporary URL via `URLSessionDownloadTask`.
    /// Avoids buffering the whole payload in RAM (the old `get` + `Data.write`
    /// path). When `onProgress` is set, uses a dedicated session + download
    /// delegate so `didWriteData` actually fires — the async convenience
    /// `download(for:delegate:)` suppresses those callbacks (and KVO on
    /// `task.progress` often only jumps at completion).
    /// `expectedTotal` seeds the bar when `Content-Length` is missing
    /// (e.g. VOSpace `#length` from the listing). `fresh: true` never
    /// answers from the local URL cache, as `get`'s.
    public func downloadFile(
        _ urlString: String,
        timeout: TimeInterval = RequestTimeout.transfer,
        expectedTotal: Int64 = 0,
        onProgress: TransferProgressHandler? = nil,
        fresh: Bool = false
    ) async throws -> (tempURL: URL, response: HTTPURLResponse) {
        var request = try makeRequest(urlString, method: "GET", timeout: timeout)
        if fresh { request.cachePolicy = .reloadIgnoringLocalCacheData }
        return try await retryUnauthorized(original: request) {
            try await self.downloadFileOnce(
                request: $0,
                expectedTotal: expectedTotal,
                onProgress: onProgress
            )
        }
    }

    private func downloadFileOnce(
        request: URLRequest,
        expectedTotal: Int64,
        onProgress: TransferProgressHandler?
    ) async throws -> (tempURL: URL, response: HTTPURLResponse) {
        let location: URL
        let response: URLResponse
        do {
            (location, response) = try await sendReportingTrouble(request) { request in
                if let onProgress {
                    if expectedTotal > 0 { onProgress(0, expectedTotal) }
                    return try await downloadWithProgressDelegate(
                        request,
                        expectedTotal: expectedTotal,
                        onProgress: onProgress
                    )
                }
                return try await session.download(for: request)
            }
        } catch {
            throw mapTransferCancellation(error)
        }

        do {
            guard let http = response as? HTTPURLResponse else {
                throw NetworkError.invalidResponse
            }
            if http.statusCode == 401 {
                throw NetworkError.unauthorized
            }
            if http.statusCode >= 400 {
                throw NetworkError.httpError(http.statusCode, Self.errorText(atFile: location))
            }
            return (location, http)
        } catch {
            // The file of a refused download is nobody's.
            try? FileManager.default.removeItem(at: location)
            throw error
        }
    }

    /// Classic download-task session — required for live `didWriteData`.
    /// Configured as the client's session is, so a download goes the same way
    /// with a progress bar as without (and unit tests' `MockURLProtocol`
    /// still intercepts).
    private func downloadWithProgressDelegate(
        _ request: URLRequest,
        expectedTotal: Int64,
        onProgress: @escaping TransferProgressHandler
    ) async throws -> (URL, URLResponse) {
        let configuration = session.configuration   // a copy
        // A stall ends the download; its length does not. Capping the
        // whole transfer at the stall timeout failed any download that
        // took over five minutes, however steadily it arrived.
        configuration.timeoutIntervalForRequest = request.timeoutInterval
        let controller = ProgressDownloadController(
            fallbackTotal: expectedTotal,
            onProgress: onProgress,
            configuration: configuration
        )
        return try await withTaskCancellationHandler {
            try await controller.start(request)
        } onCancel: {
            controller.cancel()
        }
    }

    func mapTransferCancellation(_ error: Error) -> Error {
        if error is CancellationError { return CancellationError() }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return CancellationError()
        }
        return error
    }

    private func validateTransferResponse(data: Data, response: URLResponse) throws -> (Data, HTTPURLResponse) {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        if httpResponse.statusCode == 401 {
            throw NetworkError.unauthorized
        }
        if httpResponse.statusCode >= 400 {
            throw NetworkError.httpError(httpResponse.statusCode, Self.errorText(data))
        }
        return (data, httpResponse)
    }

    /// The bytes of a refusal's body that its error keeps: a service can
    /// answer with a whole web page.
    private static let errorBytes = 2048

    private static func errorText(_ data: Data) -> String {
        String(decoding: data.prefix(errorBytes), as: UTF8.self)
    }

    private static func errorText(atFile url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        return errorText((try? handle.read(upToCount: errorBytes)) ?? Data())
    }

    // MARK: - Private

    /// Sends through the ledger, and tells the host when the service is not
    /// there (plan 53 C3): requests, uploads and downloads alike.
    private func sendReportingTrouble<T>(
        _ request: URLRequest,
        _ send: (URLRequest) async throws -> (T, URLResponse)
    ) async throws -> (T, URLResponse) {
        let result: (T, URLResponse)
        do {
            result = try await ledger.send(request, send)
        } catch {
            if Self.isServiceTrouble(error) { reportTrouble(at: request.url) }
            throw error
        }
        if let http = result.1 as? HTTPURLResponse, Self.isServiceTrouble(status: http.statusCode) {
            reportTrouble(at: request.url)
        }
        return result
    }

    func makeRequest(_ urlString: String, method: String, timeout: TimeInterval = RequestTimeout.standard) throws -> URLRequest {
        guard let url = URL(string: urlString) else {
            throw NetworkError.invalidURL(urlString)
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout

        // Attach the bearer token *only* to hosts in the trusted allow-list,
        // and only over https.
        // DataLink/VOSpace responses can redirect to partner archives whose
        // hostnames we didn't pre-approve; sending CADC credentials there
        // would leak the user's token cross-origin.
        if let token, !token.isEmpty, mayCarryToken(url) {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        return request
    }

    func execute(_ request: URLRequest, allowAuthRetry: Bool = true) async throws -> (Data, HTTPURLResponse) {
        try await execute(request, attempt: allowAuthRetry ? .first : nil)
    }

    private func execute(_ request: URLRequest, attempt: UnauthorizedAttempt?) async throws -> (Data, HTTPURLResponse) {
        let session = session
        let (data, response) = try await sendReportingTrouble(request) { try await session.data(for: $0) }
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.invalidResponse
        }
        if httpResponse.statusCode == 401 {
            // Give the auth-lifecycle host a chance to refresh the token
            // (or surface a re-login UI) before we propagate the failure:
            // a first 401, and a second after its retry (plan 34 A). The
            // handler returns true if a retry is worth attempting.
            if let attempt, let handler = signInHandler(for: request.url), await handler(attempt) {
                return try await execute(restamped(request), attempt: Self.next(after: attempt))
            }
            throw NetworkError.unauthorized
        }
        // Skaha took a request that carried a token as anonymous: the sign-in
        // is checked once — an expired one renews or asks — and the request
        // goes again. A token CADC accepts is not signed in again for it: then
        // it is CANFAR's trouble (plan 52 E4).
        if NetworkError.isAnonymousRefusal(httpResponse.statusCode, data), attempt == .first,
           request.value(forHTTPHeaderField: "Authorization") != nil,
           let handler = signInHandler(for: request.url), await handler(.first) {
            return try await execute(restamped(request), attempt: nil)
        }
        if httpResponse.statusCode >= 400 {
            throw NetworkError.httpError(httpResponse.statusCode, Self.errorText(data))
        }
        return (data, httpResponse)
    }
}

/// Owns a one-shot ephemeral `URLSession` + download task so
/// `didWriteData` is delivered (unlike `URLSession.download(for:delegate:)`).
private final class ProgressDownloadController: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let fallbackTotal: Int64
    private let onProgress: NetworkClient.TransferProgressHandler
    private let configuration: URLSessionConfiguration

    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var movedURL: URL?
    private var finished = false
    private var cancelled = false

    init(
        fallbackTotal: Int64,
        onProgress: @escaping NetworkClient.TransferProgressHandler,
        configuration: URLSessionConfiguration
    ) {
        self.fallbackTotal = fallbackTotal
        self.onProgress = onProgress
        self.configuration = configuration
    }

    func start(_ request: URLRequest) async throws -> (URL, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            // `delegateQueue: nil` → URLSession creates a serial queue; callbacks
            // are not on MainActor (UI hop happens in StorageBrowserModel).
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
            let task = session.downloadTask(with: request)

            // A cancel either comes first and is seen here, or finds both stored.
            self.lock.lock()
            let alreadyCancelled = self.cancelled
            if !alreadyCancelled {
                self.continuation = continuation
                self.session = session
                self.task = task
            }
            self.lock.unlock()

            guard !alreadyCancelled else {
                session.invalidateAndCancel()
                continuation.resume(throwing: CancellationError())
                return
            }
            task.resume()
        }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let task = self.task
        lock.unlock()
        task?.cancel()
        finish(.failure(CancellationError()))
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let expected = totalBytesExpectedToWrite > 0
            ? totalBytesExpectedToWrite
            : fallbackTotal
        onProgress(totalBytesWritten, expected > 0 ? max(expected, totalBytesWritten) : 0)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // Temp download location is deleted when this callback returns —
        // move it under our control first.
        let dest = FileManager.default.temporaryDirectory
            .appendingPathComponent("verbinal-dl-\(UUID().uuidString)")
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: location, to: dest)
            lock.lock()
            let late = finished
            if !late { movedURL = dest }
            lock.unlock()
            if late { try FileManager.default.removeItem(at: dest) }
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            finish(.failure(error))
            return
        }
        lock.lock()
        let fileURL = movedURL
        lock.unlock()
        guard let fileURL else {
            finish(.failure(NetworkError.invalidResponse))
            return
        }
        guard let response = task.response else {
            finish(.failure(NetworkError.invalidResponse))
            return
        }
        finish(.success((fileURL, response)))
    }

    private func finish(_ result: Result<(URL, URLResponse), Error>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let cont = continuation
        continuation = nil
        let session = self.session
        self.session = nil
        self.task = nil
        let moved = movedURL
        lock.unlock()

        session?.finishTasksAndInvalidate()
        switch result {
        case .success(let value):
            cont?.resume(returning: value)
        case .failure(let error):
            if let moved { try? FileManager.default.removeItem(at: moved) }
            cont?.resume(throwing: error)
        }
    }
}
