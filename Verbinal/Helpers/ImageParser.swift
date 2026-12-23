// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

enum ImageParser {

    /// The project of an image reference: `canucs` in
    /// `images.canfar.net/canucs/notebook:1.0`; empty for a bare name.
    static func project(of reference: String) -> String {
        parse(RawImage(id: reference, types: [])).project
    }

    static func parse(_ raw: RawImage) -> ParsedImage {
        let fullId = raw.id
        let parts = fullId.split(separator: "/", omittingEmptySubsequences: true).map(String.init)

        let registry: String
        let project: String
        let nameWithVersion: String

        // A registry is told from a project by its dot or port.
        let isHost = parts.count == 2 && (parts[0].contains(".") || parts[0].contains(":") || parts[0] == "localhost")

        switch parts.count {
        case 3...:
            registry = parts[0]
            project = parts[1]
            nameWithVersion = parts[2...].joined(separator: "/")
        case 2:
            registry = isHost ? parts[0] : ""
            project = isHost ? "" : parts[0]
            nameWithVersion = parts[1]
        default:
            registry = ""
            project = ""
            nameWithVersion = parts.first ?? fullId
        }

        let name: String
        let version: String

        // A digest (`@sha256:…`) has a colon of its own, and is no tag.
        let tagged = nameWithVersion.prefix { $0 != "@" }

        if let lastColon = tagged.lastIndex(of: ":") {
            name = String(tagged[..<lastColon])
            let tag = tagged[tagged.index(after: lastColon)...]
            version = tag.isEmpty ? "latest" : String(tag)
        } else {
            name = String(tagged)
            version = "latest"
        }

        let label = "\(name):\(version)"

        return ParsedImage(
            id: fullId,
            registry: registry,
            project: project,
            name: name,
            version: version,
            label: label,
            types: raw.types
        )
    }

    /// The last part of an image reference: `astroml:latest` in
    /// `images.canfar.net/skaha/astroml:latest`. A reference ending in "/" is given
    /// back whole, rather than its parent's name.
    static func shortLabel(_ image: String) -> String {
        let parts = image.split(separator: "/", omittingEmptySubsequences: false)
        guard let last = parts.last, !last.isEmpty else { return image }
        return String(last)
    }

    /// Groups parsed images by session type and then by project.
    /// Result: [type: [project: [ParsedImage]]]
    static func groupByTypeAndProject(_ rawImages: [RawImage]) -> [String: [String: [ParsedImage]]] {
        var result: [String: [String: [ParsedImage]]] = [:]

        for raw in rawImages {
            let parsed = parse(raw)
            for type in parsed.types {
                let typeLower = type.lowercased()
                result[typeLower, default: [:]][parsed.project, default: []].append(parsed)
            }
        }

        // Within a project: names from the last, and a name's versions newest first,
        // numbers compared as numbers (10 before 9), `latest` first of all.
        for type in result.keys {
            guard var projects = result[type] else { continue }
            for project in projects.keys {
                projects[project]?.sort { $0.label.localizedStandardCompare($1.label) == .orderedDescending }
            }
            result[type] = projects
        }

        return result
    }
}
