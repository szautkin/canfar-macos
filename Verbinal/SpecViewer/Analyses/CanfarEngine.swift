// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// Runs Verbinal's CANFAR analyses through Remote Compute, the one compute
/// channel (plan 55 2.3): the package deployed, each source sent as the
/// spectrum the viewer reads, the request in the run's own folder, a stub
/// sent through `RemoteComputeService.submit`, and the envelope read back.
/// It knows nothing of the viewer: the runner holds it to the contract.
@MainActor
final class CanfarEngine: AnalysisEngine {
    nonisolated let kind: AnalysisDescriptor.Kind = .canfar

    /// A run's source as the engine sends it (plan 55 2.10): a spectrum as
    /// the viewer reads it, photometry, or an image's file and where else it
    /// is — in the person's storage (its path there) or CADC's archive (a
    /// file URL the session fetches) — so it is not moved when it need not be.
    enum Source {
        case spectrum(Spectrum1D)
        case photometry(PhotometryTable)
        case image(file: URL, storagePath: String?, archiveURL: String?)
    }

    /// A source of `kind` for a run, as the person sees it.
    typealias Sources = @MainActor (AnalysisInput, AnalysisDescriptor.DataKind) async throws -> Source
    /// The largest image sent with a run from this Mac; one larger is read
    /// in place from storage or fetched from the archive.
    static let largestImageSent: Int64 = 2 << 30
    /// Keeps a product brought back from Verbinal's scratch in the project
    /// on this Mac, by its path in the project (`products/…`).
    typealias Products = @MainActor (_ path: String, _ data: Data) async throws -> Void

    /// Where a run's folder is.
    enum Workplace: Equatable, Sendable {
        /// The open project's folder in storage, from the person's home: the
        /// run and its products stay there.
        case storage(String)
        /// A project on this Mac (D4): the run goes to a scratch folder of its
        /// own, its products come back, and the folder is removed.
        case mac
    }

    /// The most of a product brought back from scratch.
    static let maxProductBytes = 64 << 20

    let compute: RemoteComputeService
    /// The image analyses run on now, as last read: the live session's,
    /// else the one chosen — what availability is said about.
    private let imageNow: @MainActor () -> String
    let files: any ComputeFiles
    let deployer: AnalysisDeployer?
    /// What is known of each image's environment (plan 55 2.4).
    let environment: ComputeEnvironment
    let username: @MainActor () -> String
    private let workplace: @MainActor () -> Workplace
    private let sources: Sources
    private let products: Products
    /// A CADC data file's URL for a check to ask for, from DataLink.
    let dataURL: @MainActor () async -> String?
    /// When the account's user site last changed: its fingerprint.
    let userSite: (any ComputeFolderChanges)?
    /// How often the run's state, kept here, is looked at while waiting.
    let waitStep: Duration
    /// Whether the compute session is up, as last read: a run says it starts
    /// one when it is not (plan 59 2.5).
    private let sessionUp: @MainActor () -> Bool
    /// Whether Verbinal's runner does not answer on the live session, as last
    /// read: then nothing sent to it would run (plan 62).
    private let runnerSilent: @MainActor () -> Bool

    init(compute: RemoteComputeService, files: any ComputeFiles, deployer: AnalysisDeployer?,
         environment: ComputeEnvironment, username: @escaping @MainActor () -> String,
         workplace: @escaping @MainActor () -> Workplace, sources: @escaping Sources, products: @escaping Products,
         dataURL: @escaping @MainActor () async -> String? = { nil }, userSite: (any ComputeFolderChanges)? = nil,
         imageNow: (@MainActor () -> String)? = nil, sessionUp: @escaping @MainActor () -> Bool = { false },
         runnerSilent: @escaping @MainActor () -> Bool = { false },
         waitStep: Duration = .milliseconds(250)) {
        self.imageNow = imageNow ?? { compute.current.image }
        self.sessionUp = sessionUp
        self.runnerSilent = runnerSilent
        self.compute = compute
        self.files = files
        self.deployer = deployer
        self.environment = environment
        self.username = username
        self.workplace = workplace
        self.sources = sources
        self.products = products
        self.dataURL = dataURL
        self.userSite = userSite
        self.waitStep = waitStep
    }

    /// The package's manifest — any file of it changed is other code — and
    /// the readers' version: a spectrum read otherwise is other data from
    /// the same file (plan 59 Q7).
    func codeIdentity() async -> String? {
        deployer.map { "\($0.manifestHash) readers \(SpectrumFile.readerVersion)" }
    }

    /// Ready once the person is signed in with a compute image chosen —
    /// unless a report that holds finds what it needs unusable. Unchecked,
    /// it is ready: its first run checks the environment with it.
    func availability(of descriptor: AnalysisDescriptor) -> AnalysisAvailability {
        guard let deployer else { return .blocked(.noEngine(.canfar)) }
        guard compute.isSignedIn else { return .blocked(.signedOut) }
        guard compute.current.isConfigured else { return .blocked(.noComputeImage) }
        guard !runnerSilent() else { return .blocked(.noRunner(image: ComputeImageHistory.shortName(imageNow()))) }
        return environment.availability(of: descriptor, on: imageNow(), manifest: deployer.manifestHash)
    }

    func run(_ call: AnalysisCall) async throws -> AnalysisEnvelope {
        guard let deployer else { throw AnalysisFailure.blocked(.noEngine(.canfar)) }
        let user = username()
        guard !user.isEmpty else { throw AnalysisFailure.blocked(.signedOut) }
        let place = workplace()
        let folder: AnalysisRunFolder
        switch place {
        case .storage(let project): folder = AnalysisRunFolder(workdir: project, runID: call.runID)
        case .mac: folder = AnalysisRunFolder(workdir: "\(AnalysisRunFolder.scratch)/\(call.runID)", runID: call.runID)
        }
        await AnalysisProgress.say(.deploying)
        try await deployer.ensureDeployed(user)
        // Not yet checked, or no longer: the check rides with this run — of
        // the image it runs on, the session's when one is up.
        let image = await compute.imageForNextRun()
        await noteUserSiteChange(on: image, as: user)
        let withCheck = environment.needsCheck(image, manifest: deployer.manifestHash)
        if withCheck { environment.begin(image) }
        defer { if withCheck { environment.end(image) } }
        var envelope: AnalysisEnvelope
        do {
            await AnalysisProgress.say(.sending)
            let inputs = try await send(call, to: folder, as: user)
            let request = AnalysisRunRequest(
                call: call, folder: folder, inputs: inputs,
                parameters: Self.inDataUnit(call, unit: inputs.first?.spectralUnit.flatMap(SpectralUnit.parse)),
                check: withCheck, dataURL: withCheck ? await dataURL() : nil)
            try await upload(try request.data(), to: folder.home(folder.request), as: user)
            await AnalysisProgress.say(withCheck ? .checking : (sessionUp() ? .running : .starting))
            envelope = try await submit(call, folder, attempt: 1)
            await AnalysisProgress.say(.reading)
            if envelope.status == .packageChanged {
                // A file in the person's home was not as deployed: deploy again, once.
                try await deployer.redeploy(user)
                envelope = try await submit(call, folder, attempt: 2)
            }
            if withCheck { await keepCheck(at: folder.home(folder.check), image: image, as: user) }
            try settle(envelope, image: image)
            if place == .mac, envelope.status == .ok { try await bringBack(envelope, from: folder, as: user) }
        } catch let failure as AnalysisFailure where failure.code == Self.productNotKept {
            throw failure // its scratch stays: the product is there
        } catch {
            if place == .mac { await clearScratch(folder, as: user) }
            throw error
        }
        if place == .mac { await clearScratch(folder, as: user) }
        return envelope
    }

    /// What a failed run says of the environment: packages the check
    /// found it lacks block it; an import that failed makes the report stale.
    private func settle(_ envelope: AnalysisEnvelope, image: String) throws {
        guard envelope.status == .failed, let problem = envelope.problem else { return }
        if problem.code == "needsPackages" {
            let needs = (problem.input ?? "").split(separator: ",").map(String.init).filter { !$0.isEmpty }
            throw AnalysisFailure.blocked(.needs(needs))
        }
        if ComputeEnvironment.isImportFailure(problem.text + (envelope.details ?? "")) {
            environment.markStale(image, .importFailed)
        }
    }

    // MARK: - A project on this Mac (D4)

    static let productNotKept = "productNotKept"

    /// Each product into the project on this Mac. One that cannot come
    /// fails the run, saying where it still is: a product is never lost.
    private func bringBack(_ envelope: AnalysisEnvelope, from folder: AnalysisRunFolder, as user: String) async throws {
        for path in envelope.products.values.sorted() {
            do {
                guard let data = try await files.readFile(username: user, path: folder.home(path), maxBytes: Self.maxProductBytes) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                try await products(path, data)
            } catch {
                throw AnalysisFailure.failed(
                    code: Self.productNotKept,
                    text: "\(path) could not be brought to this Mac (\(error.localizedDescription)). It is still in your storage, at \(folder.home(path)).",
                    details: nil)
            }
        }
    }

    /// Removes the run's scratch folder: Verbinal's own, made for this run.
    private func clearScratch(_ folder: AnalysisRunFolder, as user: String) async {
        try? await files.removeFolder(username: user, path: folder.workdir)
    }

    // MARK: - Sources

    /// Each source as ECSV, cut to the band when the analysis takes one.
    private func send(_ call: AnalysisCall, to folder: AnalysisRunFolder, as user: String) async throws -> [AnalysisRunRequest.Input] {
        var sent: [AnalysisRunRequest.Input] = []
        // Its parents with it: a missing parent fails an upload.
        try await files.ensureFolder(username: user, path: folder.home(call.inputs.isEmpty ? folder.run : "\(folder.run)/inputs"))
        for (index, input) in call.inputs.enumerated() {
            switch try await sources(input, call.descriptor.inputs.data) {
            case .spectrum(let spectrum):
                let range = try call.band.map { try Self.range(of: $0, in: spectrum.spectralUnit) }
                let points = SpectrumTable.count(spectrum, over: range)
                guard points > 0 else {
                    throw AnalysisFailure.invalidInput(input: "band", why: "The band holds none of \(input.name)'s points.")
                }
                // What it is goes with it, for the run's product to carry (plan 66 piece 0); the time
                // and place an analysis asks for besides; each key once.
                let all = [("identity", input.identity), ("name", input.name), ("medium", spectrum.medium.rawValue)]
                    + (input.choice.map { [("choice", $0)] } ?? [])
                    + spectrum.observation.described
                    + (call.descriptor.inputs.observations ? spectrum.observation.meta : [])
                    + Self.said(input.facts)
                var seen: Set<String> = []
                let meta = all.filter { seen.insert($0.0).inserted }
                let text = SpectrumTable.text(spectrum, over: range, format: .ecsv, meta: meta)
                try await upload(Data(text.utf8), to: folder.home(folder.input(index)), as: user)
                sent.append(.spectrum(input, table: folder.input(index), spectralUnit: spectrum.spectralUnit.machine,
                                      fluxUnit: spectrum.fluxUnit.machine, medium: spectrum.medium.rawValue,
                                      points: points))
            case .photometry(let table):
                let text = table.ecsv(meta: [("identity", input.identity), ("name", input.name)])
                try await upload(Data(text.utf8), to: folder.home(folder.input(index)), as: user)
                sent.append(.photometry(input, table: folder.input(index), spectralUnit: table.spectralUnit.machine,
                                        fluxUnit: table.fluxUnit.machine, points: table.points.count))
            case .image(let file, let storagePath, let archiveURL):
                if let storagePath {
                    sent.append(.image(input, file: "~/\(storagePath)", url: nil))
                } else if let archiveURL {
                    sent.append(.image(input, file: nil, url: archiveURL))
                } else {
                    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                    guard size <= Self.largestImageSent else {
                        throw AnalysisFailure.invalidInput(input: "sources", why: "\(input.name) is only on this Mac and larger than 2 GB: put it in your CANFAR storage, and it is read there.")
                    }
                    try await files.uploadFile(username: user, remotePath: folder.home(folder.image(index)), fileURL: file)
                    sent.append(.image(input, file: folder.image(index), url: nil))
                }
            }
        }
        return sent
    }

    /// The call's parameters as the recipe compares them with the data:
    /// those a descriptor gives in the band's spectral unit (a line's
    /// starting centres) converted to `unit`, the data's. The run's record
    /// keeps them as given, with the band's unit.
    static func inDataUnit(_ call: AnalysisCall, unit: SpectralUnit?) -> [String: JSONValue] {
        guard let band = call.band, let unit,
              let from = SpectralUnit.parse(band.unit) ?? SpectralUnit.unit(withID: band.unit), from != unit else {
            return call.parameters
        }
        return spectralParameters(call.parameters, of: call.descriptor, from: from, to: unit)
    }

    /// `parameters` with those `descriptor` gives on the spectral axis (a
    /// line's starting centres) converted from `from` to `unit`; the others
    /// as they are. The one rule for a run's data unit and a velocity axis's
    /// (plan 64).
    static func spectralParameters(_ given: [String: JSONValue], of descriptor: AnalysisDescriptor,
                                   from: SpectralUnit, to unit: SpectralUnit) -> [String: JSONValue] {
        guard from != unit else { return given }
        func converted(_ value: JSONValue) -> JSONValue {
            let number: Double
            switch value {
            case .double(let given): number = given
            case .int(let given): number = Double(given)
            default: return value
            }
            return SpectralUnit.convert(number, from: from, to: unit).map { .double($0) } ?? value
        }
        var parameters = given
        for parameter in descriptor.parameters {
            guard let value = parameters[parameter.name] else { continue }
            switch parameter.kind {
            case .number(.spectral, _, _):
                parameters[parameter.name] = converted(value)
            case .numbers(.spectral, _):
                if case .array(let items) = value { parameters[parameter.name] = .array(items.map { converted($0) }) }
            case .ranges(.spectral, _):
                // Each end in the spectrum's unit, low first again: a frequency axis runs the other way.
                if case .array(let items) = value {
                    parameters[parameter.name] = .array(items.map { item in
                        guard case .array(let ends) = item, ends.count == 2 else { return item }
                        let both = ends.map { converted($0) }
                        guard case .double(let a) = both[0], case .double(let b) = both[1] else { return .array(both) }
                        return .array([.double(min(a, b)), .double(max(a, b))])
                    })
                }
            default:
                break
            }
        }
        return parameters
    }

    /// `band` in `unit` (`AnalysisBand.range(in:)`), or why not.
    static func range(of band: AnalysisBand, in unit: SpectralUnit) throws -> ClosedRange<Double> {
        guard let range = band.range(in: unit) else {
            throw AnalysisFailure.invalidInput(input: "band", why: "The band's unit, \(band.unit), is not one a spectrum is in.")
        }
        return range
    }

    /// What the person said of a source, in its table's meta (plan 59 M4):
    /// the run's record says which of its facts were theirs.
    static func said(_ facts: SourceFacts?) -> [(String, String)] {
        guard let facts, !facts.isEmpty else { return [] }
        let names = [facts.medium.map { _ in "medium" }, facts.spectralUnit.map { _ in "spectral_unit" },
                     facts.frame.map { _ in "frame" }, facts.magnitudes.map { _ in "magnitudes" }].compactMap { $0 }
        return [("said_by_person", names.joined(separator: ","))]
    }

}
