// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The analyses, as the app holds them (plan 55 tier 2): the one runner
/// the viewer and the tools know, the CANFAR engine behind it, and what is
/// known of each compute image's environment.
@MainActor
final class Analyses {
    let runner: AnalysisRunner
    let canfar: CanfarEngine
    let environment: ComputeEnvironment
    /// Spec Viewer's Inspector: what the person chose and ran (plan 55 2.6).
    let inspector = AnalysisInspectorModel()
    /// The project a run is kept in when none is open (D18); nil: none made.
    var projectForRun: (@MainActor (AnalysisDescriptor, AnalysisRequest) async throws -> SpecProjectStore.Entry?)?
    /// Keeps a run that failed in the open project, marked (plan 59 2.6).
    var keepFailed: (@MainActor (SpecProject.Run) async -> Void)?

    /// A run, and the project made to keep it when none was open.
    struct Ran: Equatable, Sendable {
        let outcome: AnalysisOutcome
        var madeProject: SpecProjectStore.Entry?
    }

    init(runner: AnalysisRunner, canfar: CanfarEngine, environment: ComputeEnvironment) {
        self.runner = runner
        self.canfar = canfar
        self.environment = environment
    }

    /// Whether `descriptor` can run now, said at once for the person's view:
    /// the runner's answer, from the engine of its kind.
    func availabilityNow(of descriptor: AnalysisDescriptor) -> AnalysisAvailability {
        switch descriptor.engine.kind {
        case .canfar: canfar.availability(of: descriptor)
        case .native: .blocked(.noEngine(.native))
        }
    }

    /// Runs `request`, for the person and the tools alike: a run on CANFAR
    /// with no project open first gets one (D18), so what it gives is kept.
    func run(_ request: AnalysisRequest, rerun: Bool) async throws -> Ran {
        var made: SpecProjectStore.Entry?
        if let descriptor = runner.catalog[request.analysis], descriptor.engine.kind == .canfar {
            made = try await projectForRun?(descriptor, request)
        }
        do throws(AnalysisFailure) {
            return Ran(outcome: try await runner.run(request, rerun: rerun), madeProject: made)
        } catch {
            let failure = error
            // A run that was sent and gave no result is kept in sight, with its request (plan 59 2.6); one stopped
            // waiting for, or never sent, is not a run.
            if Self.isKept(failure), let descriptor = runner.catalog[request.analysis] {
                await keepFailed?(SpecProject.Run(failed: request, version: descriptor.version, engine: descriptor.engine.kind,
                                                  failure: failure, id: AnalysisRunner.runID(), at: Date()))
            }
            throw failure
        }
    }

    /// Whether a failure is of a run that was sent: kept in the runs list.
    nonisolated static func isKept(_ failure: AnalysisFailure) -> Bool {
        switch failure {
        case .failed, .badResult, .invalidInput: true
        case .cancelled, .blocked, .unknownAnalysis: false
        }
    }

    /// A made project, as a run's answer says it.
    nonisolated static func said(made entry: SpecProjectStore.Entry) -> String {
        entry.place == .storage
            ? String(localized: "Kept in the new project “\(entry.name)”, in your CANFAR storage.")
            : String(localized: "Kept in the new project “\(entry.name)”, on this Mac.")
    }

    /// A descriptor's English text in the person's language: each is a key
    /// of the app's strings (a kit test holds each to its French).
    static func said(_ english: String) -> String {
        Bundle.main.localizedString(forKey: english, value: english, table: nil)
    }
}

/// What the analyses need of the app: Remote Compute, the person's
/// storage, the viewer's spectra and the open project.
extension AppState {
    /// The image Spec Viewer's CANFAR analyses run on now: the live session's,
    /// which it keeps until stopped, else the one chosen in Settings — what
    /// readiness is said about, and what a check checks (seen live,
    /// 2026-11-10: Settings named openscience, the session ran
    /// verbinal-execution, and the check was kept as openscience's).
    var analysisImageNow: String { remoteComputeModel.liveImage ?? remoteCompute.current.image }

    /// Whether `analysisImageNow` is known: signed in with an image, the
    /// session not yet read, it is not — what readiness then says.
    var analysisImageKnown: Bool {
        username.isEmpty || !remoteCompute.current.isConfigured || remoteComputeModel.hasRead
    }

    func makeAnalyses() -> Analyses {
        let files = VOSpaceBrowserService(network: network, endpoints: liveEndpoints)
        let environment = ComputeEnvironment()
        let canfar = CanfarEngine(
            compute: remoteCompute, files: files,
            deployer: AnalysisPackage.bundled().map { AnalysisDeployer(files: files, package: $0, listing: files) },
            environment: environment,
            username: { [weak self] in self?.username ?? "" },
            workplace: { [weak self] in self?.analysisWorkplace ?? .mac },
            sources: { [weak self] input, kind in
                guard let self else { throw AnalysisFailure.invalidInput(input: "sources", why: "\(input.name) is not open in Spec Viewer.") }
                return try await self.analysisSource(input, kind)
            },
            products: { [weak self] path, data in
                guard let self else { return }
                try await self.specViewer.projects.writeFile(data, path)
            },
            dataURL: { [weak self] in await self?.checkDataURL() }, userSite: files,
            imageNow: { [weak self] in self?.analysisImageNow ?? "" },
            sessionUp: { [weak self] in self?.remoteComputeModel.liveImage != nil },
            runnerSilent: { [weak self] in self?.remoteComputeModel.runner == .silent })
        let runner = AnalysisRunner(catalog: .standard, engines: [canfar], cache: ProjectRunLog(projects: specViewer.projects))
        let analyses = Analyses(runner: runner, canfar: canfar, environment: environment)
        analyses.inspector.tasks = tasks
        analyses.keepFailed = { [weak self] entry in await self?.specViewer.projects.keep(failed: entry) }
        analyses.projectForRun = { [weak self] _, request in
            guard let self else { return nil }
            let viewer = self.specViewer
            let source = viewer.sources.first { $0.identity == request.inputs.first?.identity } ?? viewer.selected
            return try await viewer.projectForRun(of: source)
        }
        return analyses
    }

    /// The file a check asks CADC for, as DataLink names it today.
    func checkDataURL() async -> String? {
        let links = try? await searchModel.tapClient.fetchDataLinks(publisherID: ComputeEnvironment.knownDataProduct)
        return links?.directFiles.first?.url.absoluteString
    }

    /// Where a CANFAR run's folder goes: the open project's, when it is kept
    /// in storage; else a scratch folder of its own (D4), for one on the Mac.
    var analysisWorkplace: CanfarEngine.Workplace {
        guard let open = specViewer.projects.open, open.entry.place == .storage else { return .mac }
        return .storage("\(StorageProjectPlace.folder)/\(open.entry.name)")
    }

    /// A run's source of `kind`, as Spec Viewer has it open (plan 55 2.10):
    /// a spectrum as it reads it, photometry, or an image's file and where
    /// else it is — the person's storage, or CADC's archive by DataLink.
    func analysisSource(_ input: AnalysisInput, _ kind: AnalysisDescriptor.DataKind) async throws -> CanfarEngine.Source {
        let notOpen = AnalysisFailure.invalidInput(input: "sources", why: "\(input.name) is not open in Spec Viewer.")
        switch kind {
        case .spectrum:
            guard let spectrum = analysisSpectrum(input) else { throw notOpen }
            return .spectrum(spectrum)
        case .photometry:
            guard let table = specViewer.photometry.first(where: { $0.identity == input.identity }) else { throw notOpen }
            return .photometry(table.table)
        case .image:
            guard let image = specViewer.images.first(where: { $0.identity == input.identity }) else { throw notOpen }
            if input.identity.hasPrefix("vos:") {
                return .image(file: image.url, storagePath: String(input.identity.dropFirst(4)), archiveURL: nil)
            }
            return .image(file: image.url, storagePath: nil, archiveURL: await archiveFileURL(input.identity))
        }
    }

    /// An archive file's URL, by DataLink, for a `caom:` identity
    /// (`caom:<publisher ID>/<file>`); nil for another, or none found.
    func archiveFileURL(_ identity: String) async -> String? {
        guard identity.hasPrefix("caom:"), let slash = identity.lastIndex(of: "/") else { return nil }
        let publisherID = String(identity[identity.index(identity.startIndex, offsetBy: 5)..<slash])
        let file = String(identity[identity.index(after: slash)...])
        let links = try? await searchModel.tapClient.fetchDataLinks(publisherID: publisherID)
        return links?.directFiles.first { $0.filename == file }?.url.absoluteString
    }

    /// The spectrum the viewer reads for `input`: its source by identity,
    /// the spectrum chosen of the ones it offers, and what the request says
    /// the person said of it (plan 59 M4) — what its cache key holds, even
    /// when the person has said otherwise since.
    func analysisSpectrum(_ input: AnalysisInput) -> Spectrum1D? {
        let matches = specViewer.sources.filter { $0.identity == input.identity }
        let source = matches.first { input.choice == nil || $0.chosen == input.choice } ?? matches.first
        guard let source else { return nil }
        let asRead = input.choice.flatMap { choice in source.choices.first { $0.id == choice }?.spectrum } ?? source.asRead
        return asRead?.saying(input.facts ?? SourceFacts())
    }
}
