// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What a check of the compute environment found, for one image (plan 55
/// "Verifying the compute environment"): each package the analyses need,
/// whether the known answers came out right, and what else the session
/// can do. Facts only; which analyses they allow is said from the
/// descriptors (`unusable(_:)`).
struct ComputeEnvReport: Codable, Equatable, Sendable {
    /// Where it was learned: the image's cached package list (layer 1),
    /// or the session itself (layers 2 and 3).
    enum Source: String, Codable, Sendable {
        case imageManifest, session
    }

    struct Requirement: Codable, Equatable, Sendable {
        enum Status: String, Codable, Sendable {
            case ok, missing, tooOld, broken, shadowed
        }
        let name: String
        let minimum: String?
        let status: Status
        let version: String?
        /// image, verbinal, userSite or other.
        let origin: String?
        /// The version a user-site copy hides.
        let shadows: String?
        let error: String?

        /// Whether an analysis can use it: a shadowed one works, and is
        /// said to be shadowed.
        var isUsable: Bool { status == .ok || status == .shadowed }
    }

    struct KnownAnswer: Codable, Equatable, Sendable {
        enum Status: String, Codable, Sendable { case ok, wrong, error, skipped }
        let name: String
        let status: Status
        /// What a wrong answer blames, as the case itself says (plan 59 Q1):
        /// the package it tests, or the recipe it is of — never the packages
        /// a recipe needs. A report kept before says it by the case's name.
        let needs: [String]
        let error: String?

        var isWrong: Bool { status == .wrong || status == .error }
    }

    var source: Source
    var verifiedAt: Date
    var image: String
    /// The analysis package checked, and its manifest's hash.
    var package: String
    var packageManifest: String?
    var python: String?
    /// Whether `python` is older than the recipes run on, as the image's list says it.
    var pythonTooOld: Bool?
    var requirements: [Requirement]
    var knownAnswers: [KnownAnswer]
    var linearAlgebra: Bool?
    var projectWritable: Bool?
    var proxyCertificate: Bool?
    /// Whether a CADC data file answered a HEAD; nil when not asked.
    var dataReachable: Bool?
    var cores: Double?
    var memoryBytes: Int?
    /// The account's user site for this Python, from the home
    /// (`.local/lib/python3.11/site-packages`), as the check found it.
    var userSitePath: String?
    /// When that user site last changed, as the check found it ("none"
    /// when there is none); nil when it could not be read. Another later
    /// makes the report stale.
    var userSite: String?

    /// Of `needs`, the packages that stop an analysis: missing, too old or
    /// broken, or computing a known answer wrongly.
    func unusable(_ needs: [String]) -> [String] {
        let wrong = Set(knownAnswers.filter(\.isWrong).flatMap(\.needs))
        return needs.filter { name in
            guard let requirement = requirements.first(where: { $0.name == name }) else { return source == .session }
            return !requirement.isUsable || wrong.contains(name)
        }
    }

    /// The analyses whose own known answer came out wrong: their results
    /// on this image cannot be trusted, whatever their packages say.
    var recipesWrong: [String] {
        knownAnswers.filter { $0.isWrong && $0.needs == [$0.name] && AnalysisCatalog.standard[$0.name] != nil }.map(\.name)
    }

    /// What stops `descriptor` on this image, by the rule the runner keeps
    /// on the session too: a package it needs that is unusable, else its own
    /// known answer wrong (plan 59 Q1); nil when nothing does. The one rule
    /// the form, the chip, Settings and the tools read.
    func block(of descriptor: AnalysisDescriptor) -> AnalysisBlock? {
        let lacking = unusable(descriptor.engine.needs)
        if !lacking.isEmpty { return .needs(lacking) }
        // Its own case by name, so a recipe of any catalogue is held to it.
        let wrong = knownAnswers.contains { $0.isWrong && $0.name == descriptor.id && $0.needs == [$0.name] }
        return wrong ? .knownAnswerWrong : nil
    }

    /// What the report blocks of `descriptors`, by `block(of:)`.
    struct Blocked: Equatable {
        /// How many are blocked.
        var analyses = 0
        /// The packages missing or not working that block them.
        var packages: [String] = []
        /// The titles of those whose own known answer came out wrong.
        var wrong: [String] = []
    }

    func blocked(_ descriptors: [AnalysisDescriptor]) -> Blocked {
        let blocks = descriptors.compactMap { descriptor in block(of: descriptor).map { (descriptor, $0) } }
        let packages = blocks.flatMap { _, block -> [String] in if case .needs(let names) = block { names } else { [] } }
        return Blocked(analyses: blocks.count, packages: Set(packages).sorted(),
                       wrong: blocks.filter { $0.1 == .knownAnswerWrong }.map(\.0.title))
    }

    /// Those shadowed by the account's `~/.local`, to be said.
    var shadowed: [Requirement] { requirements.filter { $0.status == .shadowed } }

    var knownAnswersPassed: Int { knownAnswers.filter { $0.status == .ok }.count }
}

// MARK: - From the package's answer

extension ComputeEnvReport {
    /// The report from the package's `check` answer (layers 2 and 3), for
    /// `image`, made at `date`.
    init(check data: Data, image: String, at date: Date = Date()) throws {
        let answer = try JSONDecoder().decode(CheckAnswer.self, from: data)
        let environment = answer.environment
        source = .session
        // To the second, as it is kept and said ("verified 10:42").
        verifiedAt = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        self.image = image
        package = environment.package.version ?? answer.package
        packageManifest = environment.package.manifest
        python = environment.python.version
        requirements = environment.packages
        knownAnswers = answer.knownAnswers.cases.map { found in
            KnownAnswer(name: found.name, status: found.status,
                        needs: found.blames ?? found.needs ?? Self.needs(ofCase: found.name, in: environment.packages.map(\.name)),
                        error: found.error)
        }
        linearAlgebra = environment.linearAlgebra.ok
        projectWritable = environment.writable.map { $0.project.ok && $0.cache.ok }
        proxyCertificate = environment.cadc?.proxyCertificate
        dataReachable = environment.cadc.flatMap { $0.data == "notChecked" ? nil : $0.data == "ok" }
        cores = environment.resources?.cores
        memoryBytes = environment.resources?.memoryBytes
        userSitePath = environment.places?.userSite.flatMap(Self.fromHome)
    }

    /// `/arc/home/someone/.local/lib/…` as a path from the home: `.local/lib/…`.
    static func fromHome(_ path: String) -> String? {
        guard let home = path.range(of: "/home/") else { return nil }
        let rest = path[home.upperBound...]
        guard let slash = rest.firstIndex(of: "/") else { return nil }
        let inside = String(rest[rest.index(after: slash)...])
        return inside.isEmpty ? nil : inside
    }

    /// A case named for a package (`scipy.optimize.least_squares`) needs it.
    static func needs(ofCase name: String, in packages: [String]) -> [String] {
        let first = name.split(separator: ".").first.map(String.init) ?? name
        return packages.contains(first) ? [first] : []
    }

    private struct CheckAnswer: Decodable {
        let package: String
        let environment: Environment
        let knownAnswers: Answers

        struct Environment: Decodable {
            let python: Python
            let packages: [Requirement]
            let linearAlgebra: Flag
            let writable: Writable?
            let cadc: CADC?
            let resources: Resources?
            let package: Package
            let places: Places?
        }
        struct Places: Decodable { let userSite: String? }
        struct Python: Decodable { let version: String? }
        struct Flag: Decodable { let ok: Bool }
        struct Writable: Decodable { let project: Flag; let cache: Flag }
        struct CADC: Decodable { let proxyCertificate: Bool; let data: String }
        struct Resources: Decodable { let cores: Double?; let memoryBytes: Int? }
        struct Package: Decodable { let version: String?; let manifest: String? }
        struct Answers: Decodable { let cases: [Case] }
        struct Case: Decodable {
            let name: String
            let status: KnownAnswer.Status
            /// What a wrong answer blames, by the case's own word (plan 59 Q1).
            let blames: [String]?
            let needs: [String]?
            let error: String?
        }
    }
}
