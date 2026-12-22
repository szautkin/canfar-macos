// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What a ranged read got.
public struct RangeRead: Sendable, Equatable {
    /// The bytes asked for; fewer at the end of the file, none past it.
    public let data: Data
    /// The whole file's size, when the server said.
    public let totalBytes: Int?
    /// False when the server answered with the whole file (200) instead of the
    /// range: `data` is then the file's start, and only when the read began at 0.
    public let honoredRange: Bool

    public init(data: Data, totalBytes: Int?, honoredRange: Bool) {
        self.data = data
        self.totalBytes = totalBytes
        self.honoredRange = honoredRange
    }
}

extension NetworkClient {
    /// `length` bytes from `offset`, streamed, so no more than that is ever
    /// held (plan 47 3.1). ARC answers some paths with 200 and the whole file
    /// whatever `Range` said: then only the file's start up to `length` is
    /// read, and the transfer is cancelled — a 3 GB cube never lands in a
    /// phone's memory. Past the end (416), no bytes.
    public func getRange(_ urlString: String, offset: Int, length: Int,
                         timeout: TimeInterval = RequestTimeout.standard) async throws -> RangeRead {
        var request = try makeRequest(urlString, method: "GET", timeout: timeout)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return try await retryUnauthorized(original: request) { request in
            do {
                return try await self.session.rangeRead(request, offset: offset, length: length, in: self.ledger)
            } catch {
                // A service that is not there, as `execute` tells it.
                if Self.isServiceTrouble(error) { self.reportTrouble(at: request.url) }
                if case NetworkError.httpError(let status, _) = error, Self.isServiceTrouble(status: status) {
                    self.reportTrouble(at: request.url)
                }
                throw self.mapTransferCancellation(error)
            }
        }
    }
}

extension URLSession {
    /// `length` bytes of `request`'s file from `offset` — its `Range` is set
    /// here — streamed, recorded in `ledger`: the one reading of a range, for
    /// the network client and for the archive's downloads alike (plan 55 1.5,
    /// a file's headers read where it is). A 200 is the whole file: its start
    /// is the range only when the range began there. Past the end (416), no bytes.
    public func rangeRead(_ request: URLRequest, offset: Int, length: Int,
                          in ledger: RequestLedger = .shared) async throws -> RangeRead {
        precondition(offset >= 0 && length > 0, "a range starts at 0 or later and asks for at least a byte")
        var request = request
        let (last, overflow) = offset.addingReportingOverflow(length - 1)
        request.setValue("bytes=\(offset)-\(overflow ? Int.max : last)", forHTTPHeaderField: "Range")
        let (bytes, response) = try await recordedBytes(for: request, in: ledger)
        guard let http = response as? HTTPURLResponse else { throw NetworkError.invalidResponse }
        defer { bytes.task.cancel() }
        switch http.statusCode {
        case 206:
            return RangeRead(data: try await Self.read(bytes, upTo: length),
                             totalBytes: Self.contentRangeTotal(http), honoredRange: true)
        case 200:
            let total = http.expectedContentLength >= 0 ? Int(http.expectedContentLength) : nil
            let data = offset == 0 ? try await Self.read(bytes, upTo: length) : Data()
            return RangeRead(data: data, totalBytes: total, honoredRange: false)
        case 416:
            return RangeRead(data: Data(), totalBytes: Self.contentRangeTotal(http), honoredRange: true)
        case 401:
            throw NetworkError.unauthorized
        default:
            // A character cut at the limit is one replacement, not an empty body.
            let body = String(decoding: try await Self.read(bytes, upTo: 500), as: UTF8.self)
            throw NetworkError.httpError(http.statusCode, body)
        }
    }

    /// Up to `limit` bytes of the body; reading stops there.
    private static func read(_ bytes: URLSession.AsyncBytes, upTo limit: Int) async throws -> Data {
        var data = Data()
        data.reserveCapacity(min(limit, 1 << 20))
        // Stops at the byte after the limit, so a body that ends there is
        // read to its end and its connection is left whole.
        for try await byte in bytes {
            if data.count >= limit { break }
            data.append(byte)
        }
        return data
    }

    /// `Content-Range: bytes 0-99/1000` → 1000; nil for `*`, another unit or none.
    static func contentRangeTotal(_ response: HTTPURLResponse) -> Int? {
        guard let header = response.value(forHTTPHeaderField: "Content-Range"),
              header.lowercased().hasPrefix("bytes"),
              let slash = header.lastIndex(of: "/"),
              let total = Int(header[header.index(after: slash)...].trimmingCharacters(in: .whitespaces)),
              total >= 0 else { return nil }
        return total
    }
}
