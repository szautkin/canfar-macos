// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import Foundation
import MCPCore
import VerbinalKit

/// A Remote Analysis project (plan 55 tier 1.3): the spectra worked on together
/// and how they are shown, kept as `project.json` in its folder — in the
/// person's CANFAR storage, or on this Mac. Marks are not copied in: they
/// stay with each file (`MarkStore`, by the identity every device shares),
/// one owner of marks. Its analysis runs are listed here, each one's whole
/// record in `runs/<id>/run.json` beside it (plan 55 2.3).
struct SpecProject: Equatable, Sendable {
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
        /// What the person said of it that its file does not say (plan 59
        /// M4); nil when nothing, as every project before it has it.
        var facts: SourceFacts?
        /// Who said each fact (`SourceFacts.Name` → author): an assistant's
        /// is its own (2026-11-12); nil before it was kept, all the person's.
        var factsBy: [String: MadeBy]?
        /// An item's keys this Verbinal does not know, as a newer one wrote
        /// them (plan 67 3.2): written back as they were.
        var extra: [String: JSONValue] = [:]

        private enum CodingKeys: String, CodingKey { case id, identity, name, choice, kind, facts, factsBy }

        init(id: String, identity: String, name: String, choice: String, kind: AnalysisDescriptor.DataKind? = nil,
             facts: SourceFacts? = nil, factsBy: [SourceFacts.Name: MadeBy] = [:]) {
            self.id = id
            self.identity = identity
            self.name = name
            self.choice = choice
            self.kind = kind
            self.facts = facts?.isEmpty == true ? nil : facts
            self.factsBy = factsBy.isEmpty ? nil : Dictionary(uniqueKeysWithValues: factsBy.map { ($0.key.rawValue, $0.value) })
        }

        /// Who said each fact, by name.
        var authors: [SourceFacts.Name: MadeBy] {
            Dictionary(uniqueKeysWithValues: (factsBy ?? [:]).compactMap { key, value in SourceFacts.Name(rawValue: key).map { ($0, value) } })
        }
    }

    /// How the spectra are shown — what the viewer's display keeps that is
    /// worth keeping.
    struct View: Codable, Equatable, Sendable {
        /// The spectral unit's id (`SpectralUnit.id`); a project kept before
        /// plan 59 has its label, still read.
        var spectralUnit: String?
        /// The flux unit's machine text (`FluxUnit.machine`); before, its label.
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
        /// Its sources' file names, and the value that tells it from other
        /// runs (plan 59 2.9); nil in a run kept before.
        var names: [String]?
        var telling: Telling?

        /// A run's telling value: which, and what it was.
        struct Telling: Codable, Equatable, Sendable {
            let key: String
            let measured: AnalysisEnvelope.Measured
        }

        /// Why a run gave no result (plan 59 2.6): kept in the list, marked,
        /// with what it asked, so it can be changed and run again. It has no
        /// record folder: nothing came back.
        var failure: Failure?
        /// A failed run's request: its band, its values, each source's choice.
        var request: Request?
        /// Who ran it — the person or an assistant, its author; nil in a run
        /// kept before it was said (2026-11-12).
        var by: MadeBy?

        struct Failure: Codable, Equatable, Sendable {
            let code: String
            let text: String
        }

        struct Request: Codable, Equatable, Sendable {
            let band: AnalysisBand?
            let parameters: [String: JSONValue]
            /// The unit its spectral parameters are in without a band (plan 68 T1).
            var parametersUnit: String?
            let choices: [String?]
        }

        /// A run that failed: `request` as asked, `failure` as it came back.
        init(failed request: AnalysisRequest, version: String, engine: AnalysisDescriptor.Kind, failure: AnalysisFailure,
             id: String, at date: Date) {
            self.id = id
            analysis = request.analysis
            self.version = version
            self.engine = engine.rawValue
            finishedAt = date
            cacheKey = nil
            sources = request.inputs.map(\.identity)
            names = request.inputs.map(\.name)
            self.failure = Failure(code: failure.code, text: failure.english)
            self.request = Request(band: request.band, parameters: request.parameters, parametersUnit: request.parametersUnit, choices: request.inputs.map(\.choice))
            by = request.by
        }

        init(_ run: AnalysisRun) {
            id = run.id
            analysis = run.analysis
            version = run.version
            engine = run.engine.rawValue
            finishedAt = run.finishedAt
            cacheKey = run.cacheKey
            sources = run.inputs.map(\.identity)
            names = run.inputs.map(\.name)
            telling = AnalysisCatalog.standard[run.analysis]?.telling.flatMap { key in
                run.envelope.values[key].map { Telling(key: key, measured: $0) }
            }
            by = run.by
        }

        /// Its record, in the project's folder.
        var record: String { "runs/\(id)/run.json" }
    }

    /// Never changes: what the project is, whatever its title or folder
    /// (plan 67 D6). A UUID; one read from format 1, derived from its name
    /// and date, the same on every Mac.
    var id: String
    /// What the person calls it; its folder keeps the name it was made with (D1).
    var title: String
    /// Its purpose, in the person's words.
    var notes: String = ""
    var created: Date
    var sources: [Source] = []
    var view = View()
    var runs: [Run] = []
    /// What this Verbinal does not know, kept as a newer one wrote it.
    var kept = Kept()

    struct Kept: Equatable, Sendable {
        /// The file's own keys.
        var file: [String: JSONValue] = [:]
        /// Other apps' items.
        var items: [JSONValue] = []
        /// Other apps' sections.
        var apps: [String: JSONValue] = [:]
        /// Spec Viewer's own section's other keys.
        var spec: [String: JSONValue] = [:]
    }

    init(title: String, created: Date, id: String = UUID().uuidString, notes: String = "",
         sources: [Source] = [], view: View = View(), runs: [Run] = []) {
        self.id = id
        self.title = title
        self.notes = notes
        self.created = created
        self.sources = sources
        self.view = view
        self.runs = runs
    }
}

// MARK: - The file's form (plan 67 3.2)

extension SpecProject: Codable {
    /// The format this Verbinal writes, and the newest it reads.
    static let format = 2

    struct Key: CodingKey {
        let stringValue: String
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }

    private static let format1: Set<String> = ["format", "name", "created", "sources", "view", "runs"]
    private static let format2: Set<String> = ["format", "id", "title", "notes", "created", "items", "apps"]

    /// Format 2: its id, title, notes; its references as `items` any app
    /// reads; Spec Viewer's view and runs in `apps.spec`; what it does not
    /// know, as it was. Format 1, every project before, is read as it was.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let format = try c.decodeIfPresent(Int.self, forKey: Key("format")) ?? 1
        guard format <= Self.format else { throw SpecProjectFile.Newer(format: format) }
        guard format >= 1 else { throw CocoaError(.fileReadCorruptFile) }
        created = try c.decode(Date.self, forKey: Key("created"))
        func unknown(_ known: Set<String>) throws -> [String: JSONValue] {
            var out: [String: JSONValue] = [:]
            for key in c.allKeys where !known.contains(key.stringValue) { out[key.stringValue] = try c.decode(JSONValue.self, forKey: key) }
            return out
        }
        if format == 1 {
            title = try c.decode(String.self, forKey: Key("name"))
            id = Self.legacyID(title, created)
            sources = try c.decodeIfPresent([Source].self, forKey: Key("sources")) ?? []
            view = try c.decodeIfPresent(View.self, forKey: Key("view")) ?? View()
            runs = try c.decodeIfPresent([Run].self, forKey: Key("runs")) ?? []
            // Format 2's own keys are not carried: written back beside what this Verbinal writes under them.
            kept.file = try unknown(Self.format1.union(Self.format2))
            return
        }
        id = try c.decode(String.self, forKey: Key("id"))
        title = try c.decode(String.self, forKey: Key("title"))
        notes = try c.decodeIfPresent(String.self, forKey: Key("notes")) ?? ""
        for item in try c.decodeIfPresent([JSONValue].self, forKey: Key("items")) ?? [] {
            if case .object(let object) = item, object["app"] == .string("spec"), Source.knowsKind(of: object) {
                sources.append(try Source(item: object))
            } else {
                kept.items.append(item)
            }
        }
        if c.contains(Key("apps")) {
            let apps = try c.nestedContainer(keyedBy: Key.self, forKey: Key("apps"))
            for key in apps.allKeys where key.stringValue != "spec" { kept.apps[key.stringValue] = try apps.decode(JSONValue.self, forKey: key) }
            if apps.contains(Key("spec")) {
                let spec = try apps.nestedContainer(keyedBy: Key.self, forKey: Key("spec"))
                view = try spec.decodeIfPresent(View.self, forKey: Key("view")) ?? View()
                runs = try spec.decodeIfPresent([Run].self, forKey: Key("runs")) ?? []
                for key in spec.allKeys where !["view", "runs"].contains(key.stringValue) {
                    kept.spec[key.stringValue] = try spec.decode(JSONValue.self, forKey: key)
                }
            }
        }
        kept.file = try unknown(Self.format2)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        for (key, value) in kept.file { try c.encode(value, forKey: Key(key)) }
        try c.encode(Self.format, forKey: Key("format"))
        try c.encode(id, forKey: Key("id"))
        try c.encode(title, forKey: Key("title"))
        if !notes.isEmpty { try c.encode(notes, forKey: Key("notes")) }
        try c.encode(created, forKey: Key("created"))
        try c.encode(try sources.map { try $0.item() } + kept.items, forKey: Key("items"))
        var apps = c.nestedContainer(keyedBy: Key.self, forKey: Key("apps"))
        for (key, value) in kept.apps { try apps.encode(value, forKey: Key(key)) }
        var spec = apps.nestedContainer(keyedBy: Key.self, forKey: Key("spec"))
        for (key, value) in kept.spec { try spec.encode(value, forKey: Key(key)) }
        try spec.encode(view, forKey: Key("view"))
        try spec.encode(runs, forKey: Key("runs"))
    }

    /// A format 1 project's id: from its name and date, so every Mac that
    /// reads it gives it the same.
    static func legacyID(_ name: String, _ created: Date) -> String {
        let seed = "\(name)|\(created.timeIntervalSince1970)"
        let digest = SHA256.hash(data: Data(seed.utf8)).map { String(format: "%02x", $0) }.joined()
        return "v1-" + digest.prefix(32)
    }
}

extension SpecProject.Source {
    private static let itemKeys: Set<String> = ["id", "app", "kind", "name", "identity", "choice", "facts", "factsBy"]

    /// Whether this Verbinal knows what kind of source the item is: a newer one's kind is kept as
    /// it was, and the rest of the project opens.
    static func knowsKind(of object: [String: JSONValue]) -> Bool {
        guard case .string(let kind)? = object["kind"] else { return true }
        return AnalysisDescriptor.DataKind(rawValue: kind) != nil
    }

    /// An item of the file (plan 67 3.3) as Spec Viewer's source.
    init(item object: [String: JSONValue]) throws {
        var plain = object.filter { ["id", "name", "identity", "choice", "facts", "factsBy"].contains($0.key) }
        if case .string(let kind)? = object["kind"], kind != "spectrum" { plain["kind"] = .string(kind) }
        if plain["choice"] == nil { plain["choice"] = .string("") }
        self = try JSONDecoder().decode(Self.self, from: JSONEncoder().encode(plain))
        extra = object.filter { !Self.itemKeys.contains($0.key) }
    }

    /// This source as an item of the file: any app reads its kind and where it is.
    func item() throws -> JSONValue {
        guard case .object(var object) = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(self)) else {
            throw CocoaError(.coderInvalidValue)
        }
        object["app"] = .string("spec")
        object["kind"] = .string(kind?.rawValue ?? "spectrum")
        for (key, value) in extra where object[key] == nil { object[key] = value }
        return .object(object)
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

    /// A file of a newer format than this Verbinal reads (plan 67 3.2): it
    /// is never written over — opening it says why.
    struct Newer: Error, Equatable, LocalizedError {
        let format: Int
        var errorDescription: String? {
            String(localized: "This project was saved by a newer Verbinal (format \(format)): update Verbinal to open it.")
        }
    }

    init(project: SpecProject, rev: Int, device: SyncDevice?) {
        self.project = project
        self.rev = rev
        self.device = device?.id
        deviceName = device?.name
    }

    init(data: Data) throws {
        let object = try JSONDecoder().decode([String: JSONValue].self, from: data)
        // The format first: a newer one may keep its revision another way.
        if case .int(let format)? = object["format"], format > SpecProject.format { throw Newer(format: format) }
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
    /// storage's. Items — every app's — and runs merge one by one, by id,
    /// so two devices adding a spectrum or running an analysis each keep
    /// both, and one removing one keeps it removed. Items go in this
    /// device's order, then theirs; runs by when they finished.
    static func merge(base: SpecProject?, mine: SpecProject, theirs: SpecProject) throws -> SpecProject {
        /// The project's content with its items and runs keyed, and the items' keys in their order.
        func keyed(_ project: SpecProject?) throws -> (fields: [String: JSONValue], items: [String])? {
            guard let project else { return nil }
            var object = try Self.content(of: project)
            var order: [String] = []
            if case .array(let items)? = object["items"] {
                let byKey = Self.byKey(items)
                order = byKey.order
                object["items"] = .object(byKey.items)
            }
            if case .object(var apps)? = object["apps"], case .object(var spec)? = apps["spec"],
               case .array(let runs)? = spec["runs"] {
                spec["runs"] = .object(Self.byKey(runs).items)
                apps["spec"] = .object(spec)
                object["apps"] = .object(apps)
            }
            return (object, order)
        }
        let ours = try keyed(mine), other = try keyed(theirs)
        var fields = SyncMerge.merge(base: try keyed(base)?.fields, mine: ours?.fields ?? [:], theirs: other?.fields ?? [:]).merged
        // Back to lists: items in this device's order, then theirs; runs by when they finished.
        let mineKeys = ours?.items ?? [], theirKeys = other?.items ?? []
        if case .object(let items)? = fields["items"] {
            let here = Set(mineKeys)
            let order = mineKeys + theirKeys.filter { !here.contains($0) } + items.keys.sorted()
            var seen: Set<String> = []
            fields["items"] = .array(order.compactMap { key in seen.insert(key).inserted ? items[key] : nil })
        }
        if case .object(var apps)? = fields["apps"], case .object(var spec)? = apps["spec"] {
            if case .object(let runs)? = spec["runs"] { spec["runs"] = .array(Array(runs.values)) }
            apps["spec"] = .object(spec)
            fields["apps"] = .object(apps)
        }
        var made = try Self.project(from: fields)
        made.runs.sort { $0.finishedAt < $1.finishedAt }
        return made
    }

    /// `items` keyed by their `id`, the first of two with one; one without, by what it holds, so
    /// an item added or removed before it leaves it the same item. With the keys in their order.
    private static func byKey(_ items: [JSONValue]) -> (items: [String: JSONValue], order: [String]) {
        var out: [String: JSONValue] = [:]
        var order: [String] = []
        var alike: [String: Int] = [:]
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for item in items {
            let key: String
            if case .object(let object) = item, case .string(let id)? = object["id"] {
                key = id
            } else {
                let holds = "#" + ((try? encoder.encode(item)).map { String(decoding: $0, as: UTF8.self) } ?? "")
                alike[holds, default: 0] += 1
                key = "\(holds)#\(alike[holds, default: 0])"
            }
            if out[key] == nil {
                out[key] = item
                order.append(key)
            }
        }
        return (out, order)
    }
}
