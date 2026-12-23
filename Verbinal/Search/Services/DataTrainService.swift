// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log
import VerbinalKit

/// Cache wrapper for data train rows with a timestamp.
private struct DataTrainCache: Codable, Sendable {
    let rows: [DataTrainRow]
    let fetchedAt: Date
}

/// Service for fetching data train enumeration values from CADC, with disk caching.
actor DataTrainService {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "DataTrain")
    private let tapClient: TAPClient
    private let persistence: DiskPersistence<DataTrainCache>
    private static let cacheMaxAge: TimeInterval = 24 * 3600 // 24 hours

    /// The disk cache once read, so asking its age does not decode every row.
    private var cache: DataTrainCache?
    /// Concurrent callers share one query.
    private var inFlight: Task<[DataTrainRow], Error>?

    init(tapClient: TAPClient, cacheFileName: String = "datatrain_cache.json") {
        self.tapClient = tapClient
        self.persistence = DiskPersistence(subdirectory: "Verbinal", fileName: cacheFileName, logger: Self.logger)
    }

    /// Load data train rows: returns cached data if available, fetches fresh if not.
    /// Returns (rows, wasCached) — caller can decide whether to background-refresh.
    func loadCachedOrFetch() async throws -> (rows: [DataTrainRow], wasCached: Bool) {
        if let cached = readCache() {
            return (cached.rows, true)
        }
        let rows = try await fetchFromNetwork()
        return (rows, false)
    }

    /// Fetch fresh data from network and update the disk cache.
    func fetchFresh() async throws -> [DataTrainRow] {
        return try await fetchFromNetwork()
    }

    /// Check if the cache is older than maxAge.
    func isCacheStale() -> Bool {
        guard let cached = readCache() else { return true }
        return Date().timeIntervalSince(cached.fetchedAt) > Self.cacheMaxAge
    }

    /// The timestamp of the last cache write.
    func cacheTimestamp() -> Date? {
        readCache()?.fetchedAt
    }

    // MARK: - Private

    private func fetchFromNetwork() async throws -> [DataTrainRow] {
        if let inFlight { return try await inFlight.value }
        let task = Task { try await queryRows() }
        inFlight = task
        defer { inFlight = nil }
        return try await task.value
    }

    private func queryRows() async throws -> [DataTrainRow] {
        let adql = """
            SELECT energy_emBand, collection, instrument_name, \
            energy_bandpassName, calibrationLevel, dataProductType, type \
            FROM caom2.enumfield \
            ORDER BY energy_emBand, collection, instrument_name, \
            energy_bandpassName, calibrationLevel, dataProductType, type
            """

        let (_, rows) = try await tapClient.tapQueryRows(adql: adql)

        let dataRows = rows.map { row in
            DataTrainRow(values: Array(row.prefix(7)))
        }

        let fetched = DataTrainCache(rows: dataRows, fetchedAt: Date())
        cache = fetched
        persistence.write(fetched)
        Self.logger.info("Fetched \(dataRows.count) data train rows from network")
        return dataRows
    }

    private func readCache() -> DataTrainCache? {
        if cache == nil { cache = persistence.read() }
        return cache
    }
}
