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
/// one owner of marks. Its analysis runs are listed here, each one's whole
/// record in `runs/<id>/run.json` beside it (plan 55 2.3).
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
        /// What it is: nil for a spectrum, as every project before images
        /// and photometry (plan 55 2.10) has it.
        var kind: AnalysisDescriptor.DataKind?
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

    /// An analysis run of the project, as its runs table lists it; the
    /// run's provenance and result are its `runs/<id>/run.json`.
    struct Run: Codable, Equatable, Sendable, Identifiable {
        let id: String
        let analysis: String
        let version: String
        let engine: String
        let finishedAt: Date
        /// Nil when a source had no checksum: kept, never reused.
        let cacheKey: String?
        /// Its sources, by identity.
        let sources: [String]

        init(_ run: AnalysisRun) {
            id = run.id
            analysis = run.analysis
            version = run.version
            engine = run.engine.rawValue
            finishedAt = run.finishedAt
            cacheKey = run.cacheKey
            sources = run.inputs.map(\.identity)
        }

        /// Its record, in the project's folder.
        var record: String { "runs/\(id)/run.json" }
    }

    var format = 1
    var name: String
    var created: Date
    var sources: [Source] = []
    var view = View()
    var runs: [Run] = []

    init(name: String, created: Date, sources: [Source] = [], view: View = View(), runs: [Run] = []) {
        self.name = name
        self.created = created
        self.sources = sources
        self.view = view
        self.runs = runs
    }

    private enum CodingKeys: String, CodingKey { case format, name, created, sources, view, runs }

    /// A project written before a field was added reads with its default.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decodeIfPresent(Int.self, forKey: .format) ?? 1
        name = try container.decode(String.self, forKey: .name)
        created = try container.decode(Date.self, forKey: .created)
        sources = try container.decodeIfPresent([Source].self, forKey: .sources) ?? []
        view = try container.decodeIfPresent(View.self, forKey: .view) ?? View()
        runs = try container.decodeIfPresent([Run].self, forKey: .runs) ?? []
    }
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
    /// storage's. Sources and runs merge one by one, by id, so two devices
    /// adding a spectrum or running an analysis each keep both. Sources go
    /// in this device's order, then theirs; runs by when they finished.
    static func merge(base: SpecProject?, mine: SpecProject, theirs: SpecProject) throws -> SpecProject {
        func keyed(_ project: SpecProject?) throws -> [String: JSONValue]? {
            guard let project else { return nil }
            var object = try Self.content(of: project)
            object["sources"] = try Self.byID(project.sources)
            object["runs"] = try Self.byID(project.runs)
            return object
        }
        let merged = SyncMerge.merge(base: try keyed(base), mine: try keyed(mine) ?? [:], theirs: try keyed(theirs) ?? [:]).merged
        var fields = merged
        let order = mine.sources.map(\.id) + theirs.sources.map(\.id).filter { id in !mine.sources.contains { $0.id == id } }
        let sources: [SpecProject.Source] = try Self.items(merged["sources"], order: order)
        let runs: [SpecProject.Run] = try Self.items(merged["runs"], order: (mine.runs + theirs.runs).map(\.id))
        fields["sources"] = .array([])
        fields["runs"] = .array([])
        var made = try Self.project(from: fields)
        made.sources = sources
        var seen: Set<String> = []
        made.runs = runs.filter { seen.insert($0.id).inserted }.sorted { $0.finishedAt < $1.finishedAt }
        return made
    }

    private static func byID<Item: Encodable & Identifiable>(_ items: [Item]) throws -> JSONValue where Item.ID == String {
        .object(try Dictionary(items.map { ($0.id, try Self.json($0)) }, uniquingKeysWith: { first, _ in first }))
    }

    private static func items<Item: Decodable>(_ value: JSONValue?, order: [String]) throws -> [Item] {
        guard case .object(let byID)? = value else { return [] }
        return try order.compactMap { id in
            guard let item = byID[id] else { return nil }
            return try Self.decoded(Item.self, from: item)
        }
    }

    private static func json<Item: Encodable>(_ item: Item) throws -> JSONValue {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try JSONDecoder().decode(JSONValue.self, from: encoder.encode(item))
    }

    private static func decoded<Item: Decodable>(_ type: Item.Type, from value: JSONValue) throws -> Item {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: JSONEncoder().encode(value))
    }
}
