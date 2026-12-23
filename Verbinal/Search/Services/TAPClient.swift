// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Actor-based HTTP client for public CADC TAP and resolver services.
/// Does NOT use authentication — all endpoints are public.
actor TAPClient {
    private let session: URLSession

    /// Dedicated session with bounded timeouts. `URLSession.shared`
    /// carries a 7-DAY resource timeout — a mirror that accepts the
    /// connection and then trickles bytes could hold a TAP call (and,
    /// through it, the MCP dispatch) essentially forever. Per-request
    /// `timeoutInterval`s set at call sites still apply on top.
    static let boundedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = RequestTimeout.standard
        config.timeoutIntervalForResource = 300
        return URLSession(configuration: config)
    }()

    init(session: URLSession? = nil) {
        self.session = session ?? Self.boundedSession
    }

    // MARK: - TAP Query

    /// Execute a synchronous TAP query against CADC's Argus service.
    /// Returns the raw CSV response text.
    ///
    /// Retried (`retrying(.longRequests)`): 5xx, network drops, and DNS hiccups
    /// get one or two automatic retries with exponential backoff before
    /// surfacing the failure. 4xx (bad ADQL etc.) is *not* retried.
    func tapQuery(adql: String, maxRec: Int = TAPConfig.maxRecords) async throws -> String {
        try await tapQueryAt(
            endpoint: TAPConfig.syncURL,
            adql: adql,
            maxRec: maxRec
        )
    }

    /// TAP-1.1 sync POST against an arbitrary endpoint. Reused
    /// by VizieR / SIMBAD / any TAP-compliant service the agent
    /// might want to reach — same form-encoded ADQL wire shape,
    /// same retry policy on 5xx, same `MAXREC` semantics.
    /// Caller is responsible for picking the right endpoint URL
    /// and (for non-CADC services) any `FORMAT` other than CSV
    /// if their server doesn't speak that dialect.
    /// `timeout`: how long it may go without an answer — shorter for a
    /// mirror while others remain to be asked (plan 58 D2).
    func tapQueryAt(endpoint: String, adql: String, maxRec: Int, timeout: TimeInterval = RequestTimeout.standard) async throws -> String {
        guard let url = URL(string: endpoint) else {
            throw SearchError.networkError("Invalid TAP URL")
        }

        // A query that gave no answer in the standard timeout is not asked
        // again (plan 21 D5).
        return try await retrying(.longRequests) {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = timeout

            // TAP 1.1 requires REQUEST=doQuery on /sync. CADC accepts it;
            // VizieR TAPVizieR returns HTTP 400 without it (2026-08-28 QA).
            let params = Self.tapPOSTFields(adql: adql, maxRec: maxRec)

            request.httpBody = params
                .map { key, value in
                    let encodedKey = Self.formEncode(key)
                    let encodedValue = Self.formEncode(value)
                    return "\(encodedKey)=\(encodedValue)"
                }
                .joined(separator: "&")
                .data(using: .utf8)

            let (data, response) = try await session.recordedData(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw NetworkError.invalidResponse
            }

            // 5xx is a `NetworkError.httpError`, which the retry helper and the
            // mirror failover recognise.
            guard httpResponse.statusCode == 200 else {
                let reason = Self.errorReason(String(decoding: data, as: UTF8.self))
                if httpResponse.statusCode >= 500 {
                    throw NetworkError.httpError(httpResponse.statusCode, reason)
                }
                throw SearchError.networkError("TAP query failed (HTTP \(httpResponse.statusCode)): \(reason)")
            }

            // Bytes that are not UTF-8 spoil a character, not the whole answer.
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// Form fields for a TAP `/sync` POST. Exposed for tests so we pin
    /// `REQUEST=doQuery` without hitting the network.
    static func tapPOSTFields(adql: String, maxRec: Int) -> [String: String] {
        [
            "REQUEST": "doQuery",
            "LANG": "ADQL",
            "FORMAT": TAPConfig.format,
            "QUERY": adql,
            "MAXREC": String(maxRec),
        ]
    }

    /// Execute a TAP query and parse results into rows.
    func tapQueryRows(adql: String, maxRec: Int = TAPConfig.maxRecords) async throws -> (headers: [String], rows: [[String]]) {
        let csv = try await tapQuery(adql: adql, maxRec: maxRec)
        return CSVParser.parse(csv)
    }

    /// Build the VizieR TAP ADQL for a cone search. `TOP` is intentionally
    /// omitted — VizieR TAP 1.1 rejects `SELECT TOP N` when `MAXREC` is
    /// also posted (HTTP 400 on every catalogue, 2026-08-28 QA). Row
    /// capping is `MAXREC` only. Position columns are qualified; Gaia DR3
    /// (`I/355/…`) defaults to `RA_ICRS`/`DE_ICRS` rather than `RAJ2000`.
    /// The cone, nearest first, each row with its separation from the
    /// centre (`sep_arcsec`) — with MAXREC the rows kept are the nearest,
    /// not any (QA M9) — and only `columns` when given (Gaia DR3 has ~250).
    static func vizierConeADQL(
        catalogue: String,
        raDeg: Double,
        decDeg: Double,
        radiusDeg: Double,
        raColumn: String,
        decColumn: String,
        columns: [String]? = nil
    ) -> String {
        let chosen = (columns ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let list = chosen.isEmpty ? "*" : chosen.map(Self.adqlColumn).joined(separator: ", ")
        // Names a caller gives are quoted, so none can end its place in the query.
        let (raColumn, decColumn) = (adqlColumn(raColumn), adqlColumn(decColumn))
        let table = catalogue.replacingOccurrences(of: "\"", with: "\"\"")
        return """
        SELECT \(list),
            DISTANCE(POINT('ICRS', \(raColumn), \(decColumn)), POINT('ICRS', \(raDeg), \(decDeg))) * 3600 AS sep_arcsec
        FROM "\(table)"
        WHERE 1 = CONTAINS(
            POINT('ICRS', \(raColumn), \(decColumn)),
            CIRCLE('ICRS', \(raDeg), \(decDeg), \(radiusDeg))
        )
        ORDER BY sep_arcsec
        """
    }

    /// A column name as ADQL takes it: quoted unless it is a plain identifier.
    static func adqlColumn(_ name: String) -> String {
        let plain = name.first.map { $0.isLetter || $0 == "_" } == true && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
        return plain ? name : "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    /// What a TAP service says went wrong, as a sentence (plan 36 2.6):
    /// a VOTable error's `QUERY_STATUS` text, else the body without markup.
    /// The VOTable's XML prologue was all that survived the clip before.
    static func errorReason(_ body: String) -> String {
        let status = #"(?i)<INFO[^>]*name=["']QUERY_STATUS["'][^>]*>([\s\S]*?)</INFO>"#
        var text = body
        if let range = body.range(of: status, options: .regularExpression),
           let inner = body[range].range(of: #">([\s\S]*?)</"#, options: .regularExpression) {
            text = String(body[range][inner].dropFirst().dropLast(2))
        } else {
            text = body.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return words.isEmpty ? "no reason given" : words
    }

    /// Default RA/Dec column names for a VizieR catalogue identifier.
    static func vizierDefaultPositionColumns(catalogue: String) -> (ra: String, dec: String) {
        let lower = catalogue.lowercased()
        if lower.hasPrefix("i/355") || lower.contains("gaiadr3") || lower.contains("gaia_dr3") {
            return ("RA_ICRS", "DE_ICRS")
        }
        return ("RAJ2000", "DEJ2000")
    }

    /// Predicate for "this error means *this host* is the problem,
    /// try the next one." Any `URLError` (DNS failure, TLS handshake,
    /// connection refused, timeout) is host-specific. Any 5xx from
    /// the server is host-specific. 4xx is *not* — the request is
    /// wrong and every mirror will tell us the same thing. Parse
    /// errors aren't either — the response came back, so the host
    /// works; the catalogue / column shape is the issue.
    static func isHostFailoverWorthy(_ error: Error) -> Bool {
        // Stopped by us, or an address that is wrong: no other host helps.
        if let url = error as? URLError { return ![.cancelled, .badURL, .unsupportedURL].contains(url.code) }
        if let net = error as? NetworkError {
            switch net {
            case .httpError(let code, _) where code >= 500 && code < 600:
                return true
            case .invalidResponse:
                return true
            default:
                return false
            }
        }
        // SearchError.networkError wraps both transport and 4xx via the
        // existing `tapQueryAt` path; only the transport-shaped ones
        // (which encapsulate URLError underneath) warrant failover.
        if let search = error as? SearchError, case .networkError(let msg) = search {
            // Cheap heuristic: messages from URLError carry "could not
            // be found" / "could not connect" / "timed out" / "internet
            // connection appears to be offline". Messages from a 4xx
            // wrap server body text and don't.
            // A refusal's body can hold any of these words.
            guard !msg.hasPrefix("TAP query failed (HTTP ") else { return false }
            let lc = msg.lowercased()
            let transportMarkers = [
                "could not be found",
                "could not connect",
                "timed out",
                "appears to be offline",
                "network connection was lost",
                "tls",
                "ssl",
                "dns",
            ]
            return transportMarkers.contains(where: lc.contains)
        }
        return false
    }

    // MARK: - Target Resolver

    /// Resolve a target name to coordinates using the CADC target resolver.
    func resolveTarget(name: String, service: String = "all") async throws -> ResolverResult {
        guard var components = URLComponents(string: TAPConfig.resolverURL) else {
            throw SearchError.networkError("Invalid resolver URL")
        }
        components.setQueryItemsEncodingPlus([
            URLQueryItem(name: "target", value: name),
            URLQueryItem(name: "service", value: service.lowercased()),
            URLQueryItem(name: "format", value: "ascii"),
            URLQueryItem(name: "detail", value: "max"),
            URLQueryItem(name: "cached", value: "true"),
        ])

        guard let url = components.url else {
            throw SearchError.networkError("Invalid resolver URL")
        }

        var request = URLRequest(url: url)
        // The CADC target resolver consults SIMBAD / NED / VizieR
        // upstream, all of which can stall.
        request.timeoutInterval = RequestTimeout.standard

        let (data, response) = try await session.recordedData(for: request)

        // A gateway that did not answer is not a name that is unknown (CADC
        // answers a miss with other codes).
        if let code = (response as? HTTPURLResponse)?.statusCode, (502...504).contains(code) {
            throw SearchError.queryError("The target resolver did not answer for \"\(name)\" (HTTP \(code)). Try again later.")
        }
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw SearchError.networkError("Target resolution failed for \"\(name)\"")
        }

        let text = String(data: data, encoding: .utf8) ?? ""
        // A miss can come back as 200 too, with `error=` and a 0, 0 position that is no position.
        if text.split(whereSeparator: \.isNewline).contains(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("error=") }) {
            throw SearchError.networkError("Target resolution failed for \"\(name)\"")
        }
        let result = parseResolverResponse(text, target: name, service: service)
        // An answer without a position would be cached as one.
        guard Double(result.coordsRA) != nil, Double(result.coordsDec) != nil else {
            throw SearchError.networkError("Target resolution failed for \"\(name)\"")
        }
        return result
    }

    // MARK: - DataLink

    /// LRU cap for the in-memory DataLink cache. Browsing 10 000 results
    /// should not bloat memory unboundedly; once we pass this many distinct
    /// publisher IDs, the least-recently-inserted entries are evicted.
    private static let datalinkCacheCapacity = 200

    /// In-memory cache for DataLink results keyed by publisherID.
    /// Access-order is maintained by `datalinkCacheOrder` — on hit we re-append
    /// the key to the end; on miss we append and trim from the front.
    private var datalinkCache: [String: DataLinkResult] = [:]
    private var datalinkCacheOrder: [String] = []

    /// Fetch thumbnail and preview image URLs for an observation via DataLink.
    func fetchDataLinks(publisherID: String) async throws -> DataLinkResult {
        if let cached = datalinkCache[publisherID] {
            // Promote to most-recently-used.
            if let idx = datalinkCacheOrder.firstIndex(of: publisherID) {
                datalinkCacheOrder.remove(at: idx)
            }
            datalinkCacheOrder.append(publisherID)
            return cached
        }

        guard var components = URLComponents(string: TAPConfig.datalinkURL) else {
            throw SearchError.networkError("Invalid DataLink URL")
        }
        components.setQueryItemsEncodingPlus([
            URLQueryItem(name: "id", value: publisherID),
            URLQueryItem(name: "request", value: "downloads-only"),
        ])

        guard let url = components.url else {
            throw SearchError.networkError("Invalid DataLink URL")
        }

        var request = URLRequest(url: url)
        request.setValue("application/x-votable+xml", forHTTPHeaderField: "Accept")
        // DataLink routinely takes 20–30s: the rest of the CADC stack's
        // patience.
        request.timeoutInterval = RequestTimeout.standard

        let (data, response) = try await session.recordedData(for: request)

        let status = (response as? HTTPURLResponse)?.statusCode
        guard status == 200 else {
            // 404 and 204 say there are none. Anything else says nothing about
            // the files, which `faults` tells; it is not kept.
            let none = status == 404 || status == 204
            let answered = status.map { "HTTP \($0)" } ?? "without an HTTP status"
            return DataLinkResult(thumbnails: [], previews: [], directFiles: [], faults: none ? [] : [
                "DataLink answered \(answered): files[] is empty, not known to be none. Try again.",
            ])
        }

        let xml = String(decoding: data, as: UTF8.self)
        let result = DataLinkResult.fromVOTable(xml)
        insertIntoCache(publisherID: publisherID, result: result)
        return result
    }

    /// Insert into the DataLink cache, evicting oldest entries past the cap.
    private func insertIntoCache(publisherID: String, result: DataLinkResult) {
        datalinkCache[publisherID] = result
        // Two calls for one product can both get here.
        datalinkCacheOrder.removeAll { $0 == publisherID }
        datalinkCacheOrder.append(publisherID)
        while datalinkCacheOrder.count > Self.datalinkCacheCapacity {
            let oldest = datalinkCacheOrder.removeFirst()
            datalinkCache.removeValue(forKey: oldest)
        }
    }

    // MARK: - URL Builders

    /// Build single-file download URL for an observation.
    static func downloadURL(publisherID: String) -> URL? {
        var components = URLComponents(string: TAPConfig.downloadURL)
        components?.setQueryItemsEncodingPlus([URLQueryItem(name: "ID", value: publisherID)])
        return components?.url
    }

    /// Build CAOM2 UI observation detail URL.
    static func detailURL(publisherID: String) -> URL? {
        // Strip trailing /productID to get observation-level URI
        let observationURI: String
        if let lastSlash = publisherID.lastIndex(of: "/") {
            observationURI = String(publisherID[publisherID.startIndex..<lastSlash])
        } else {
            observationURI = publisherID
        }
        var components = URLComponents(string: CADCExternalURLs.caom2uiView)
        components?.setQueryItemsEncodingPlus([URLQueryItem(name: "ID", value: observationURI)])
        return components?.url
    }

    // MARK: - Private

    /// Parse the resolver's key=value text format into a ResolverResult.
    private func parseResolverResponse(_ text: String, target: String, service: String) -> ResolverResult {
        var dict: [String: String] = [:]
        for line in text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n") {
            guard let eqIdx = line.firstIndex(of: "=") else { continue }
            // Trim newlines as well as whitespace — CADC resolver lines
            // are CRLF-terminated, and a trailing \r in `coordsRA`
            // makes `Double(coordsRA)` return nil downstream, which
            // surfaces as a spurious `unknownTarget` error in
            // `search_observations(target:)`. (Closes F-9 and F-12 from
            // the 2026-04-29 platform review.)
            var key = String(line[line.startIndex..<eqIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(line[line.index(after: eqIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "time(ms)" { key = "time" }
            dict[key] = value
        }

        return ResolverResult(
            target: dict["target"] ?? target,
            service: dict["service"] ?? service,
            coordsRA: dict["ra"] ?? "",
            coordsDec: dict["dec"] ?? "",
            coordsys: dict["coordsys"],
            objectType: dict["otype"],
            morphologyType: dict["mtype"]
        )
    }

    /// Percent-encode a string for application/x-www-form-urlencoded.
    /// Unlike .urlQueryAllowed, this properly encodes quotes, ampersands, plus signs, etc.
    private static let formAllowed: CharacterSet = {
        var cs = CharacterSet.alphanumerics
        cs.insert(charactersIn: "-._~")
        return cs
    }()

    private static func formEncode(_ string: String) -> String {
        string.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? string
    }
}
