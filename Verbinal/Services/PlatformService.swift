// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

final class PlatformService: Sendable {
    private let network: NetworkClient
    /// Where the services are, read on each request (plan 53 A2).
    private let endpointsSource: any EndpointsSource
    private var endpoints: APIEndpoints { endpointsSource.current }

    init(network: NetworkClient, endpoints: any EndpointsSource = APIEndpoints()) {
        self.network = network
        self.endpointsSource = endpoints
    }

    func getStats() async throws -> SkahaStatsResponse {
        let (data, _) = try await network.get(endpoints.statsURL, accept: "application/json")
        let decoder = JSONDecoder()

        // API may return a single object or an array-wrapped object; which one
        // is read off the text, so the error is that shape's own.
        let isList = data.first { !" \t\r\n".utf8.contains($0) } == UInt8(ascii: "[")
        guard isList else { return try decoder.decode(SkahaStatsResponse.self, from: data) }
        guard let first = try decoder.decode([SkahaStatsResponse].self, from: data).first else {
            throw DecodingError.valueNotFound(SkahaStatsResponse.self, .init(codingPath: [], debugDescription: "an empty list of statistics"))
        }
        return first
    }
}
