// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import VerbinalKit

/// Exporting a run (plan 55 2.9.3b): its figure (PNG, PDF) or its values
/// (ECSV, CSV), into its project's `products/` — in the person's storage
/// first — or onto this Mac. The Export sheet and `export_analysis_run`
/// share it.
struct AnalysisExportRequest: Codable, Sendable, Equatable {
    enum What: String, Codable, Sendable, CaseIterable {
        case figure, values
        var formats: [String] { self == .figure ? ["png", "pdf"] : ["ecsv", "csv"] }
    }

    enum Destination: String, Codable, Sendable {
        /// The run's project, `products/`.
        case project
        /// This Mac: where the person chooses; Downloads for a tool.
        case mac
    }

    let run: String
    let what: What
    let format: String
    var scale: Double = 2
    let to: Destination
    /// Where it is written, `storage` or `mac`: the change's kind.
    let place: String
    var dark: Bool?
    var annotate: Bool?
}

enum AnalysisExport {
    /// `20261109-104233-0001_figure.png`, `…_values.ecsv`: beside the run's
    /// own products, named by it.
    static func fileName(_ run: AnalysisRun, _ what: AnalysisExportRequest.What, format: String) -> String {
        "\(run.id)_\(what == .figure ? "figure" : "values").\(format)"
    }

    /// Writes an export onto this Mac — recorded as a change — and sends it
    /// on to storage when the person keeps their results there.
    @MainActor
    static func writeToMac(_ data: Data, to url: URL, named name: String, of run: AnalysisRun,
                           what: AnalysisExportRequest.What) throws {
        let said = "\(name) of the run \(run.id) to \(url.lastPathComponent)"
        do {
            try data.write(to: url, options: .atomic)
            ChangeLog.shared.done("export_analysis_run", said)
            ResultDestination.shared.kept(url, area: what == .figure ? .figures : .spectra)
        } catch {
            ChangeLog.shared.failed("export_analysis_run", said, because: error.localizedDescription)
            throw error
        }
    }

    /// The bytes of what is exported.
    @MainActor
    static func data(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor, what: AnalysisExportRequest.What, format: String,
                     scale: Double, style: FigureStyle) throws -> Data {
        switch what {
        case .figure:
            return try FigureFile.data(AnalysisFigure(run: run, descriptor: descriptor, style: style),
                                       as: FigureFile.Format(rawValue: format) ?? .png, scale: scale)
        case .values:
            let table = AnalysisResultTable.Format(rawValue: format) ?? .ecsv
            return Data(AnalysisResultTable.values(run, descriptor, format: table).utf8)
        }
    }
}

extension AppState {
    /// Writes `data` as `products/<name>` of `run`'s project — recorded as a
    /// change — and answers where it is, as the person reads it.
    @discardableResult
    func keepInProject(_ data: Data, named name: String, of run: AnalysisRun, tool: String = "export_analysis_run") async throws -> String {
        var what = "\(name) of the run \(run.id), in its project"
        let said: String
        do {
            switch place(of: run) {
            case .storage(let project)?:
                guard let remote = projectSession.projects.remote else {
                    throw Problem(.signInRequired, String(localized: "Sign in to save to your CANFAR storage"), retry: false)
                }
                // The run's product exported before is kept: this one takes a name not there (plan 95 G2).
                let taken = Set((try await remote.list("\(project)/products") ?? []).map(\.name))
                said = "\(project)/products/\(DownloadsFolder.unusedName(name) { taken.contains($0) })"
                try await remote.write(data, to: said)
            case .mac(let folder)?:
                // The run's product exported before is kept: this one is a new file (plan 95 G2).
                let products = folder.appendingPathComponent("products", isDirectory: true)
                let url = DownloadsFolder.unused(products.appendingPathComponent(name))
                try FileManager.default.createDirectory(at: products, withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
                said = url.path
            case nil:
                throw Problem(.refused, String(localized: "Open the run's project to save its products"), retry: false)
            }
        } catch {
            ChangeLog.shared.failed(tool, what, because: Problem(error).message)
            throw error
        }
        // By the name it has there, which may be a new one.
        what = "\((said as NSString).lastPathComponent) of the run \(run.id), in its project"
        ChangeLog.shared.done(tool, what)
        return said
    }

    /// `export_analysis_run`, allowed: the run's figure or values into its
    /// project, or to Downloads; answers where it was written.
    func exportAnalysisRun(_ request: AnalysisExportRequest) async throws -> String {
        guard let run = await projectSession.projects.run(id: request.run),
              let descriptor = analyses.runner.catalog[run.analysis] else {
            throw Problem(.notFound, "No run \(request.run) in the open project", retry: false)
        }
        let style = FigureStyle.stored(keys: .analysis).overridden(annotate: request.annotate, dark: request.dark)
        let data = try AnalysisExport.data(run, descriptor, what: request.what, format: request.format,
                                           scale: request.scale, style: style)
        let name = AnalysisExport.fileName(run, request.what, format: request.format)
        switch request.to {
        case .project:
            return try await keepInProject(data, named: name, of: run)
        case .mac:
            let url = DownloadsFolder.timestampedURL(stem: (name as NSString).deletingPathExtension, ext: request.format)
            try AnalysisExport.writeToMac(data, to: url, named: name, of: run, what: request.what)
            return url.path
        }
    }
}
