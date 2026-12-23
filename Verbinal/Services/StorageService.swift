// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

final class StorageService: Sendable {
    private let network: NetworkClient
    /// Where the services are, read on each request (plan 53 A2).
    private let endpointsSource: any EndpointsSource
    private var endpoints: APIEndpoints { endpointsSource.current }

    init(network: NetworkClient, endpoints: any EndpointsSource = APIEndpoints()) {
        self.network = network
        self.endpointsSource = endpoints
    }

    /// Fetches storage quota for a user from VOSpace.
    func getQuota(username: String) async throws -> StorageQuota {
        let (data, _) = try await network.get(
            endpoints.storageURL(username),
            accept: "text/xml"
        )

        guard let xmlString = String(data: data, encoding: .utf8) else {
            throw StorageError.invalidXML
        }

        return try parseVOSpaceXML(xmlString)
    }

    /// Parses VOSpace XML to extract quota and usage.
    private func parseVOSpaceXML(_ xmlString: String) throws -> StorageQuota {
        // A node with no quota says zero; what is not a node at all (an error
        // page, a document cut short) says nothing.
        guard !SimpleXML.elements(localName: "node", in: xmlString).isEmpty else { throw StorageError.invalidXML }

        var quotaBytes: Int64 = 0
        var usedBytes: Int64 = 0

        let properties = SimpleXML.elements(localName: "property", in: xmlString)

        for prop in properties {
            guard let uri = prop.attributes["uri"] else { continue }
            let value = prop.text.trimmingCharacters(in: .whitespacesAndNewlines)

            if uri.contains("core#quota") {
                quotaBytes = Int64(value) ?? 0
            } else if uri.contains("core#length") {
                usedBytes = Int64(value) ?? 0
            }
        }

        return StorageQuota(
            quotaBytes: quotaBytes,
            usedBytes: usedBytes
        )
    }
}

enum StorageError: LocalizedError {
    case invalidXML

    var errorDescription: String? {
        switch self {
        case .invalidXML: return "Failed to parse storage information"
        }
    }
}
