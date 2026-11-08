// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// A Spec Viewer project (plan 55 tier 1.3): the spectra worked on together
/// and how they are shown, kept as `project.json` in its folder — in the
/// person's CANFAR storage, or on this Mac. Marks are not copied in: they
/// stay with each file (`MarkStore`, by the identity every device shares),
/// one owner of marks. Runs and products join it with the analyses.
struct SpecProject: Codable, Equatable, Sendable {
    /// One file of the project, by an identity every device shares when it
    /// has one (`vos:`, `caom:`), else its path on the Mac it was added on.
    struct Source: Codable, Equatable, Sendable, Identifiable {
        let id: String
        var identity: String
        /// The file's name, for when it cannot be opened.
        var name: String
        /// The spectrum shown of the ones it offers.
        var choice: String
    }

    /// How the spectra are shown — what the viewer's display keeps that is
    /// worth keeping.
    struct View: Codable, Equatable, Sendable {
        var spectralUnit: String?
        var fluxUnit: String?
        var selected: String?
        var redshift: Double = 0
        var lineLists: [String] = []
        var lineMedium: Spectrum1D.Medium?
    }

    var format = 1
    var name: String
    var created: Date
    var sources: [Source] = []
    var view = View()
}

/// `project.json`: the project and its revision (plan 45's way, no clock):
/// which revision it is, and which device wrote it.
struct SpecProjectFile: Equatable, Sendable {
    var project: SpecProject
    /// 1 when first written, one more with each write.
    var rev: Int
    var device: String?
    var deviceName: String?

    static let fileName = "project.json"
    private static let envelope: Set<String> = ["rev", "device", "deviceName"]

    init(project: SpecProject, rev: Int, device: SyncDevice?) {
        self.project = project
        self.rev = rev
        self.device = device?.id
        deviceName = device?.name
    }

    init(data: Data) throws {
        let object = try JSONDecoder().decode([String: JSONValue].self, from: data)
        guard case .int(let rev)? = object["rev"] else { throw CocoaError(.fileReadCorruptFile) }
        self.rev = rev
        if case .string(let device)? = object["device"] { self.device = device }
        if case .string(let name)? = object["deviceName"] { deviceName = name }
        project = try Self.project(from: object.filter { !Self.envelope.contains($0.key) })
    }

    func data() throws -> Data {
        var object = try Self.content(of: project)
        object["rev"] = .int(rev)
        if let device { object["device"] = .string(device) }
        if let deviceName { object["deviceName"] = .string(deviceName) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(object)
    }

    // MARK: - Content, for the merge

    static func content(of project: SpecProject) throws -> [String: JSONValue] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try JSONDecoder().decode([String: JSONValue].self, from: encoder.encode(project))
    }

    static func project(from content: [String: JSONValue]) throws -> SpecProject {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SpecProject.self, from: JSONEncoder().encode(content))
    }

    /// `mine` and `theirs` merged from `base` (plan 45's field merge): a
    /// field one side changed takes that side's; one both changed keeps
    /// storage's. Sources merge one by one, by id, so two devices adding a
    /// spectrum each keep both; their order is this device's, then theirs.
    static func merge(base: SpecProject?, mine: SpecProject, theirs: SpecProject) throws -> SpecProject {
        func keyed(_ project: SpecProject?) throws -> [String: JSONValue]? {
            guard let project else { return nil }
            var object = try Self.content(of: project)
            object["sources"] = .object(try Dictionary(uniqueKeysWithValues: project.sources.map {
                ($0.id, JSONValue.object(try Self.content(ofSource: $0)))
            }))
            return object
        }
        let merged = SyncMerge.merge(base: try keyed(base), mine: try keyed(mine) ?? [:], theirs: try keyed(theirs) ?? [:]).merged
        var fields = merged
        var sources: [SpecProject.Source] = []
        if case .object(let byID)? = merged["sources"] {
            let order = mine.sources.map(\.id) + theirs.sources.map(\.id).filter { id in !mine.sources.contains { $0.id == id } }
            for id in order {
                guard case .object(let source)? = byID[id] else { continue }
                sources.append(try JSONDecoder().decode(SpecProject.Source.self, from: JSONEncoder().encode(source)))
            }
        }
        fields["sources"] = .array([])
        var made = try Self.project(from: fields)
        made.sources = sources
        return made
    }

    private static func content(ofSource source: SpecProject.Source) throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: JSONEncoder().encode(source))
    }
}
