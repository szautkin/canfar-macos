// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Runs Verbinal's CANFAR analyses through Remote Compute, the one compute
/// channel (plan 55 2.3): the package deployed, each source sent as the
/// spectrum the viewer reads, the request in the run's own folder, a stub
/// sent through `RemoteComputeService.submit`, and the envelope read back.
/// It knows nothing of the viewer: the runner holds it to the contract.
@MainActor
final class CanfarEngine: AnalysisEngine {
    nonisolated let kind: AnalysisDescriptor.Kind = .canfar

    /// The spectrum the viewer reads for a source, as the person sees it.
    typealias Spectra = @MainActor (AnalysisInput) async throws -> Spectrum1D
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

    private let compute: RemoteComputeService
    private let files: any ComputeFiles
    private let deployer: AnalysisDeployer?
    private let username: @MainActor () -> String
    private let workplace: @MainActor () -> Workplace
    private let spectra: Spectra
    private let products: Products
    /// How often the run's state, kept here, is looked at while waiting.
    private let waitStep: Duration

    init(compute: RemoteComputeService, files: any ComputeFiles, deployer: AnalysisDeployer?,
         username: @escaping @MainActor () -> String, workplace: @escaping @MainActor () -> Workplace,
         spectra: @escaping Spectra, products: @escaping Products, waitStep: Duration = .milliseconds(250)) {
        self.compute = compute
        self.files = files
        self.deployer = deployer
        self.username = username
        self.workplace = workplace
        self.spectra = spectra
        self.products = products
        self.waitStep = waitStep
    }

    /// Ready once the person is signed in with a compute image chosen; the
    /// environment's report joins in 2.4.
    func availability(of descriptor: AnalysisDescriptor) -> AnalysisAvailability {
        guard deployer != nil else { return .blocked(.noEngine(.canfar)) }
        guard compute.isSignedIn else { return .blocked(.signedOut) }
        guard compute.current.isConfigured else { return .blocked(.noComputeImage) }
        return .ready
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
        try await deployer.ensureDeployed(user)
        var envelope: AnalysisEnvelope
        do {
            let inputs = try await send(call, to: folder, as: user)
            let request = AnalysisRunRequest(call: call, folder: folder, inputs: inputs)
            try await upload(try request.data(), to: folder.home(folder.request), as: user)
            let package = "\(AnalysisPackage.home)/\(deployer.version)"
            envelope = try await submit(call, folder, package: package, attempt: 1)
            if envelope.status == .packageChanged {
                // A file in the person's home was not as deployed: deploy again, once.
                try await deployer.redeploy(user)
                envelope = try await submit(call, folder, package: package, attempt: 2)
            }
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
            let spectrum = try await spectra(input)
            let range = try call.band.map { try Self.range(of: $0, in: spectrum.spectralUnit) }
            let points = SpectrumTable.count(spectrum, over: range)
            guard points > 0 else {
                throw AnalysisFailure.invalidInput(input: "band", why: "The band holds none of \(input.name)'s points.")
            }
            let meta = [("identity", input.identity), ("name", input.name), ("medium", spectrum.medium.rawValue)]
                + (input.choice.map { [("choice", $0)] } ?? [])
            let text = SpectrumTable.text(spectrum, over: range, format: .ecsv, meta: meta)
            try await upload(Data(text.utf8), to: folder.home(folder.input(index)), as: user)
            sent.append(.init(identity: input.identity, name: input.name, choice: input.choice, checksum: input.checksum,
                              table: folder.input(index), spectralUnit: UnitText.machine(spectrum.spectralUnit.label),
                              fluxUnit: UnitText.machine(spectrum.fluxUnit.label), medium: spectrum.medium.rawValue,
                              points: points))
        }
        return sent
    }

    /// `band` in `unit`, lower to higher (a band in Å becomes one in GHz),
    /// a hair wider than converted: 655 nm is 6550.000000000001 Å, and the
    /// point at its edge stays in.
    static func range(of band: AnalysisBand, in unit: SpectralUnit) throws -> ClosedRange<Double> {
        guard let from = SpectralUnit.parse(band.unit) ?? SpectralUnit.unit(withID: band.unit),
              let a = SpectralUnit.convert(band.lower, from: from, to: unit),
              let b = SpectralUnit.convert(band.upper, from: from, to: unit) else {
            throw AnalysisFailure.invalidInput(input: "band", why: "The band's unit, \(band.unit), is not one a spectrum is in.")
        }
        let hair = max(abs(a), abs(b)) * 1e-12
        return (min(a, b) - hair)...(max(a, b) + hair)
    }

    // MARK: - The run

    /// Sends the stub and waits for what it answers.
    private func submit(_ call: AnalysisCall, _ folder: AnalysisRunFolder, package: String,
                        attempt: Int) async throws -> AnalysisEnvelope {
        let id = attempt == 1 ? "analysis-\(call.runID)" : "analysis-\(call.runID)-\(attempt)"
        let descriptor = call.descriptor
        let request = RunCodeContract.Request(
            id: id, language: "python",
            code: AnalysisRunRequest.stub(package: package, request: folder.home(folder.request)),
            timeout_seconds: Self.timeout(of: descriptor))
        let purpose = ComputeRun.Purpose(analysis: descriptor.id, title: descriptor.title, runID: call.runID,
                                         workdir: folder.workdir)
        try await compute.submit(request, by: Initiator.current == .assistant ? .agent : .user,
                                 purpose: purpose, waitedOn: true)
        let result = try await finished(id)
        return try await envelope(of: result, folder, id: id)
    }

    /// How long a run may take on the session: ten times its usual, at
    /// least two minutes, within what a session run may have.
    static func timeout(of descriptor: AnalysisDescriptor) -> Int {
        RunCodeContract.clampTimeout(max(120, descriptor.usualSeconds.upperBound * 10))
    }

    /// The run once Remote Compute has settled it: its watcher reads the
    /// result; this only looks at what it recorded.
    private func finished(_ id: String) async throws -> ComputeRun {
        while true {
            try Task.checkCancellation()
            if let run = compute.runs.find(id), run.isFinished { return run }
            try await Task.sleep(for: waitStep)
        }
    }

    /// The envelope the package printed, or kept in the run's folder when
    /// the output was cut short; and why there is none.
    private func envelope(of run: ComputeRun, _ folder: AnalysisRunFolder, id: String) async throws -> AnalysisEnvelope {
        let result: RunCodeContract.ResultFile?
        if case .done(let file) = try await compute.fetchOut(id) { result = file } else { result = nil }
        let log = result?.decodedStderr.map(Self.tail)
        var envelope = Self.decode(result?.decodedStdout, truncated: result?.truncated == true)
        let user = username()
        if envelope == nil, !user.isEmpty,
           let kept = try? await files.readFile(username: user, path: folder.home(folder.result), maxBytes: RunCodeContract.maxResultBytes) {
            envelope = try? JSONDecoder().decode(AnalysisEnvelope.self, from: kept)
        }
        guard var envelope else {
            switch run.state {
            case "timeout":
                throw AnalysisFailure.failed(code: "timeout", text: "It took longer than its \(run.timeoutSeconds) s on the session.", details: log)
            case ComputeRun.noResult:
                throw AnalysisFailure.failed(code: "noResult", text: "No result came back from the compute session.", details: log)
            default:
                throw AnalysisFailure.failed(code: "noEnvelope", text: "The compute session answered without a result.", details: log)
            }
        }
        envelope.details = log
        return envelope
    }

    /// The last line of `stdout` that is an envelope, unless it was cut short.
    static func decode(_ stdout: String?, truncated: Bool) -> AnalysisEnvelope? {
        guard !truncated, let stdout else { return nil }
        let line = stdout.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        return try? JSONDecoder().decode(AnalysisEnvelope.self, from: Data(line.utf8))
    }

    /// The end of a log, where a traceback says what happened.
    static func tail(_ log: String) -> String {
        let trimmed = log.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 8000 ? "…" + trimmed.suffix(8000) : trimmed
    }

    private func upload(_ data: Data, to path: String, as user: String) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("verbinal-analysis-\(UUID().uuidString)")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try await files.uploadFile(username: user, remotePath: path, fileURL: file)
    }
}
