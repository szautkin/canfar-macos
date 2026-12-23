// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

/// What is known of each compute image's environment for the analyses
/// (plan 55 "Verifying the compute environment"): its last report, and
/// whether it still holds. Kept on this Mac, by image — it describes this
/// account's sessions on it, and is checked again rather than synced.
///
/// A report is never silently trusted: one from another package version,
/// or one an import error has since contradicted, is stale, and the next
/// analysis checks again in its own request.
@Observable
@MainActor
final class ComputeEnvironment {
    /// Where an image's environment stands.
    enum State: Equatable {
        /// Never checked: the first analysis checks it.
        case unverified
        case checking
        case verified(ComputeEnvReport)
        /// Checked, but it may no longer hold, and why.
        case stale(ComputeEnvReport, Staleness)
    }

    enum Staleness: String, Codable, Sendable {
        /// Verbinal's analysis package is not the one checked.
        case packageUpdated
        /// A run failed importing a package the report found usable.
        case importFailed
        /// The account's `~/.local` site packages changed: one may now hide
        /// the image's, or stand in for one missing.
        case userSiteChanged
        /// Kept before a check was kept as the image its run went to: it may
        /// be the check of the session's other image (found 2026-11-10).
        case imageUnsure
    }

    struct Kept: Codable, Equatable, Sendable {
        var report: ComputeEnvReport
        var stale: Staleness?
        /// True for a check kept as the image its run went to; nil for one
        /// kept before that, which is not trusted.
        var imageSure: Bool?
    }

    private(set) var kept: [String: Kept] = [:]
    /// The checks under way of each image: two can be, and the first to end leaves the other's.
    private(set) var checking: [String: Int] = [:]
    @ObservationIgnored private let persistence: DiskPersistence<[String: Kept]>?

    init(persistence: DiskPersistence<[String: Kept]>? = ComputeEnvironment.productionPersistence) {
        self.persistence = persistence
        if case .value(let stored) = persistence?.readResult() { kept = stored }
    }

    nonisolated static let productionPersistence = DiskPersistence<[String: Kept]>(
        subdirectory: "Verbinal", fileName: "compute_env_reports.json",
        logger: Logger(subsystem: "com.codebg.Verbinal", category: "ComputeEnvironment"))

    /// A public CADC product whose file a check asks for (`HEAD`), found
    /// through DataLink so its URL is the registry's of the day: the
    /// ESPaDOnS spectrum of plan 55's spike 0.4c.
    nonisolated static let knownDataProduct = "ivo://cadc.nrc.ca/CFHT?1525350/1525350i"

    // MARK: - Where it stands

    /// `image`'s state, against the package `manifest` the app would deploy.
    func state(of image: String, manifest: String?) -> State {
        if checking[image] != nil { return .checking }
        guard let kept = kept[image] else { return .unverified }
        if let stale = kept.stale { return .stale(kept.report, stale) }
        if kept.imageSure != true { return .stale(kept.report, .imageUnsure) }
        if let manifest, kept.report.packageManifest != manifest { return .stale(kept.report, .packageUpdated) }
        return .verified(kept.report)
    }

    /// Whether the next analysis on `image` checks it first.
    func needsCheck(_ image: String, manifest: String?) -> Bool {
        if case .verified = state(of: image, manifest: manifest) { return false }
        return true
    }

    /// Whether `descriptor` can run on `image`: blocked by what a report
    /// that holds finds unusable; otherwise ready, since a first run, or one
    /// after the report went stale, checks with it.
    func availability(of descriptor: AnalysisDescriptor, on image: String, manifest: String?) -> AnalysisAvailability {
        guard case .verified(let report) = state(of: image, manifest: manifest) else { return .ready }
        return report.block(of: descriptor).map { .blocked($0) } ?? .ready
    }

    // MARK: - Changes

    func begin(_ image: String) { checking[image, default: 0] += 1 }

    func end(_ image: String) {
        guard let count = checking[image] else { return }
        checking[image] = count > 1 ? count - 1 : nil
    }

    /// Keeps `report` as its image's, which no longer is stale.
    func record(_ report: ComputeEnvReport) {
        kept[report.image] = Kept(report: report, stale: nil, imageSure: true)
        save()
    }

    func markStale(_ image: String, _ why: Staleness) {
        guard var entry = kept[image], entry.stale == nil else { return }
        entry.stale = why
        kept[image] = entry
        save()
    }

    /// Whether `failure` says a package would not import: the report that
    /// called it usable no longer holds.
    static func isImportFailure(_ text: String) -> Bool {
        ["ImportError", "ModuleNotFoundError", "undefined symbol"].contains { text.contains($0) }
    }

    private func save() {
        _ = persistence?.write(kept)
    }
}
