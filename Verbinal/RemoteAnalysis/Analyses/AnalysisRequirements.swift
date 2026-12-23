// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What Verbinal's CANFAR analyses need: the package's `requirements.json`,
/// the one list the app and the session both read (plan 55 2.2). Its
/// versions compare as the session's check compares them — the leading
/// numbers — so the image's list and the live check never disagree on what
/// "too old" is.
struct AnalysisRequirements: Decodable, Equatable, Sendable {
    struct Package: Decodable, Equatable, Sendable {
        let name: String
        let minimum: String
    }

    let format: Int
    /// The oldest Python the recipes run on.
    let python: String
    let packages: [Package]

    /// The bundled package's list.
    static func bundled(in package: AnalysisPackage) -> AnalysisRequirements? {
        let url = package.folder.appendingPathComponent("requirements.json")
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AnalysisRequirements.self, from: $0) }
    }

    /// `"2.4.6"` → `[2, 4, 6]`; `"2.0rc1"` → `[2, 0]`: as `environment.parse_version`.
    static func leading(_ version: String) -> [Int] {
        var numbers: [Int] = []
        for part in version.split(separator: ".", omittingEmptySubsequences: false) {
            let digits = part.prefix { $0.isASCII && $0.isNumber }
            guard let number = Int(digits) else { break }
            numbers.append(number)
            if digits.count != part.count { break }
        }
        return numbers
    }

    /// Whether `found` is `minimum` or newer, as `environment.at_least`.
    static func atLeast(_ found: String, _ minimum: String) -> Bool {
        let a = leading(found), b = leading(minimum)
        let width = max(a.count, b.count)
        let padded = (a + Array(repeating: 0, count: width - a.count), b + Array(repeating: 0, count: width - b.count))
        return !padded.0.lexicographicallyPrecedes(padded.1)
    }

    /// A package name as Python's packaging compares them: `Foo_Bar` is `foo-bar`.
    static func normalized(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "[-_.]+", with: "-", options: .regularExpression)
    }
}

// MARK: - Layer 1: the image's package list

extension ComputeEnvReport {
    /// What the image's cached package list says (layer 1), before any
    /// session: each requirement present, too old or missing. Said honestly
    /// as "from the image's package list" — blind to the account's
    /// `~/.local`, and to whether anything imports.
    init(manifest: ImageManifest, requirements: AnalysisRequirements) {
        source = .imageManifest
        verifiedAt = manifest.capturedAt
        image = manifest.imageID
        package = ""
        packageManifest = nil
        python = manifest.pythonVersion == "unknown" ? nil : manifest.pythonVersion
        pythonTooOld = python.map { !AnalysisRequirements.atLeast($0, requirements.python) }
        let installed = Dictionary(manifest.pythonPackages.map { (AnalysisRequirements.normalized($0.name), $0.version) },
                                   uniquingKeysWith: { a, b in AnalysisRequirements.atLeast(a, b) ? a : b })
        self.requirements = requirements.packages.map { wanted in
            guard let version = installed[AnalysisRequirements.normalized(wanted.name)] else {
                return Requirement(name: wanted.name, minimum: wanted.minimum, status: .missing, version: nil,
                                   origin: nil, shadows: nil, error: nil)
            }
            return Requirement(name: wanted.name, minimum: wanted.minimum,
                               status: AnalysisRequirements.atLeast(version, wanted.minimum) ? .ok : .tooOld,
                               version: version, origin: "image", shadows: nil, error: nil)
        }
        knownAnswers = []
        linearAlgebra = nil
        projectWritable = nil
        proxyCertificate = nil
        dataReachable = nil
        cores = nil
        memoryBytes = nil
    }

    /// How many requirements it lacks, missing or too old.
    var lacking: Int { requirements.filter { !$0.isUsable }.count }
}

// MARK: - Images for the analyses (D16)

/// An image suggested for the analyses, with what its package list says.
struct AnalysisImageSuggestion: Equatable, Sendable {
    let image: String
    /// Nil for the person's image when it was never looked inside.
    let report: ComputeEnvReport?
    /// The image the person has chosen now: always listed, ready or not.
    let isCurrent: Bool
    /// The first one listed, with everything present.
    var isRecommended = false
    /// Its place among the images compute sessions ran on, the newest 0;
    /// nil for one never used.
    var usedRank: Int?

    /// The images whose package lists Image Discovery holds, ranked for the
    /// analyses — everything present; then the fewest missing; then newer
    /// versions of what is needed; then the ones the person has used — with
    /// the person's current image always among them.
    /// `history`: the images compute sessions have run on — listed too when
    /// Image Discovery never looked inside them, so one used before is
    /// always there to go back to.
    static func ranked(_ reports: [ComputeEnvReport], current: String?, used: Set<String>,
                       history: [String] = []) -> [AnalysisImageSuggestion] {
        // Each report's measures once, not at every comparison. A Python too old runs none of them.
        let measured = reports.map { (report: $0, old: $0.pythonTooOld == true, lacking: $0.lacking, versions: Self.versions($0)) }
        let sorted = measured.sorted { a, b in
            if a.old != b.old { return b.old }
            if a.lacking != b.lacking { return a.lacking < b.lacking }
            if a.versions != b.versions { return b.versions.lexicographicallyPrecedes(a.versions) }
            let aUsed = used.contains(a.report.image), bUsed = used.contains(b.report.image)
            if aUsed != bUsed { return aUsed }
            return a.report.image < b.report.image
        }.map(\.report)
        var listed = sorted.map { AnalysisImageSuggestion(image: $0.image, report: $0, isCurrent: $0.image == current) }
        if let first = listed.first?.report, first.lacking == 0, first.pythonTooOld != true { listed[0].isRecommended = true }
        if let current, !current.isEmpty, !listed.contains(where: { $0.image == current }) {
            listed.append(AnalysisImageSuggestion(image: current, report: nil, isCurrent: true))
        }
        var seen = Set(listed.map(\.image))
        for image in history where seen.insert(image).inserted {
            listed.append(AnalysisImageSuggestion(image: image, report: nil, isCurrent: false))
        }
        let ranks = Dictionary(history.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        for index in listed.indices { listed[index].usedRank = ranks[listed[index].image] }
        return listed
    }

    /// The image step's three groups: the person's own; those compute
    /// sessions ran on, the newest first — always in sight, not among a few
    /// hundred suggestions (2026-11-10); and the rest, as ranked.
    static func groups(_ found: [AnalysisImageSuggestion])
        -> (yours: [AnalysisImageSuggestion], usedBefore: [AnalysisImageSuggestion], suggested: [AnalysisImageSuggestion]) {
        let yours = found.filter(\.isCurrent)
        let usedBefore = found.filter { !$0.isCurrent && $0.usedRank != nil }.sorted { ($0.usedRank ?? 0) < ($1.usedRank ?? 0) }
        let suggested = found.filter { !$0.isCurrent && $0.usedRank == nil }
        return (yours, usedBefore, suggested)
    }

    /// Each requirement's version as numbers, in the list's order: what
    /// "newer versions of what is needed" compares.
    private static func versions(_ report: ComputeEnvReport) -> [Int] {
        report.requirements.flatMap { (AnalysisRequirements.leading($0.version ?? "0") + [0, 0, 0]).prefix(3) }
    }
}
