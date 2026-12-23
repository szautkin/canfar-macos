// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import Foundation
import MCPCore

/// Runs analyses of one kind: Swift on this Mac, recipes on CANFAR, or
/// fixtures in tests. Each honours one contract, which the runner holds
/// it to: it is given only a call that holds to its descriptor, and only
/// when it said it was ready; what it answers must hold to the descriptor
/// too (`AnalysisEnvelope.problems(for:)`). It knows nothing of the UI.
public protocol AnalysisEngine: Sendable {
    var kind: AnalysisDescriptor.Kind { get }
    /// Whether it can run `descriptor` now, and why not.
    func availability(of descriptor: AnalysisDescriptor) async -> AnalysisAvailability
    /// Runs `call`. Throws an `AnalysisFailure`, or stops on cancellation.
    func run(_ call: AnalysisCall) async throws -> AnalysisEnvelope
    /// What identifies the code it runs: a result from other code is never
    /// reused, whatever its data. Nil when it has no such thing.
    func codeIdentity() async -> String?
}

public extension AnalysisEngine {
    func codeIdentity() async -> String? { nil }
}

/// Where finished runs are kept — every one — and found again by their
/// cache key: the same analysis, version, parameters and data give the
/// earlier result at once.
public protocol AnalysisCache: Sendable {
    func run(for key: String) async -> AnalysisRun?
    /// Keeps a finished run; one without a cache key is kept, never reused.
    func keep(_ run: AnalysisRun) async
}

/// A cache held in memory, for tests and until a project keeps its runs.
public actor AnalysisMemoryCache: AnalysisCache {
    private var runs: [String: AnalysisRun] = [:]
    /// The keys, oldest first: a run's series are large, and it lives as long as the app.
    private var keys: [String] = []
    private let capacity: Int
    public init(capacity: Int = 64) { self.capacity = max(1, capacity) }
    public func run(for key: String) -> AnalysisRun? { runs[key] }
    public func keep(_ run: AnalysisRun) {
        guard let key = run.cacheKey else { return }
        if runs.updateValue(run, forKey: key) == nil { keys.append(key) }
        while keys.count > capacity { runs[keys.removeFirst()] = nil }
    }
}

/// A run's result, and whether it is an earlier run's, reused.
public struct AnalysisOutcome: Sendable, Equatable {
    public let run: AnalysisRun
    public let reused: Bool

    public init(run: AnalysisRun, reused: Bool) {
        self.run = run
        self.reused = reused
    }
}

/// The one front to the analyses: the viewer and the tools know only this.
/// It checks a request against its descriptor, asks the descriptor's engine
/// whether it can run — a blocked analysis is never sent — reuses an
/// earlier identical run unless asked to run again, and holds what comes
/// back to the contract.
public struct AnalysisRunner: Sendable {
    public let catalog: AnalysisCatalog
    private let engines: [AnalysisDescriptor.Kind: any AnalysisEngine]
    private let cache: (any AnalysisCache)?
    private let now: @Sendable () -> Date
    private let newRunID: @Sendable () -> String

    public init(catalog: AnalysisCatalog, engines: [any AnalysisEngine], cache: (any AnalysisCache)? = nil,
                now: @escaping @Sendable () -> Date = { Date() },
                newRunID: @escaping @Sendable () -> String = { AnalysisRunner.runID() }) {
        self.catalog = catalog
        self.engines = Dictionary(engines.map { ($0.kind, $0) }, uniquingKeysWith: { first, _ in first })
        self.cache = cache
        self.now = now
        self.newRunID = newRunID
    }

    /// Whether `descriptor` can run now, and why not.
    public func availability(of descriptor: AnalysisDescriptor) async -> AnalysisAvailability {
        guard let engine = engines[descriptor.engine.kind] else { return .blocked(.noEngine(descriptor.engine.kind)) }
        return await engine.availability(of: descriptor)
    }

    /// `request` checked against its descriptor, with every parameter's
    /// value or default — what an engine would be given. The form and the
    /// tools check with it before anything is asked of the person.
    public func call(for request: AnalysisRequest) throws(AnalysisFailure) -> AnalysisCall {
        guard let descriptor = catalog[request.analysis] else { throw .unknownAnalysis(request.analysis) }
        return try Self.call(for: request, of: descriptor, runID: newRunID())
    }

    /// An id for a run to come, when its caller keeps one that fails.
    public func nextRunID() -> String { newRunID() }

    /// Runs `request`, or answers an earlier identical run's result unless
    /// `rerun`; a run sent is `runID`, else a new one.
    public func run(_ request: AnalysisRequest, rerun: Bool = false,
                    runID: String? = nil) async throws(AnalysisFailure) -> AnalysisOutcome {
        var call = try self.call(for: request)
        if let runID { call = try Self.call(for: request, of: call.descriptor, runID: runID) }
        let descriptor = call.descriptor
        guard let engine = engines[descriptor.engine.kind] else { throw .blocked(.noEngine(descriptor.engine.kind)) }
        if case .blocked(let block) = await engine.availability(of: descriptor) { throw .blocked(block) }
        let key = Self.cacheKey(of: call, code: await engine.codeIdentity())
        if !rerun, let key, let earlier = await cache?.run(for: key) {
            return AnalysisOutcome(run: earlier, reused: true)
        }
        guard !Task.isCancelled else { throw .cancelled }
        let started = now()
        let envelope: AnalysisEnvelope
        do {
            envelope = try await engine.run(call)
        } catch let failure as AnalysisFailure {
            throw failure
        } catch is CancellationError {
            throw .cancelled
        } catch {
            // A cancelled upload or poll ends in URLSession's own error.
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { throw .cancelled }
            throw .failed(code: "engineFailed", text: error.localizedDescription, details: String(describing: error))
        }
        let problems = envelope.problems(for: descriptor)
        guard problems.isEmpty else { throw .badResult(problems) }
        switch envelope.status {
        case .ok:
            break
        case .invalidInput:
            let problem = envelope.problem
            throw .invalidInput(input: problem?.input ?? "input", why: problem?.text ?? "")
        case .failed, .packageChanged:
            let problem = envelope.problem
            throw .failed(code: problem?.code ?? envelope.status.rawValue, text: problem?.text ?? "", details: envelope.details)
        }
        let run = AnalysisRun(call: call, cacheKey: key, startedAt: started, finishedAt: now(), envelope: envelope)
        await cache?.keep(run)
        return AnalysisOutcome(run: run, reused: false)
    }

    // MARK: - The call

    static func call(for request: AnalysisRequest, of descriptor: AnalysisDescriptor,
                     runID: String) throws(AnalysisFailure) -> AnalysisCall {
        let inputs = descriptor.inputs
        guard inputs.count.contains(request.inputs.count) else {
            let count = inputs.count
            let needed = count.lowerBound == count.upperBound
                ? "\(count.lowerBound)" : "from \(count.lowerBound) to \(count.upperBound)"
            let said = count.upperBound == 1 ? inputs.data.said.one : inputs.data.said.several
            throw .invalidInput(input: "sources", why: "It takes \(needed) \(said), not \(request.inputs.count).")
        }
        if let empty = request.inputs.first(where: { $0.identity.isEmpty }) {
            throw .invalidInput(input: "sources", why: "\(empty.name.isEmpty ? "A source" : empty.name) has no identity.")
        }
        switch (inputs.band, request.band) {
        case (.none, .some):
            throw .invalidInput(input: "band", why: "It takes no band.")
        case (.required, nil):
            throw .invalidInput(input: "band", why: "It needs a band: give one, or select one in the viewer.")
        case (_, .some(let band)):
            guard band.lower.isFinite, band.upper.isFinite, band.lower < band.upper else {
                throw .invalidInput(input: "band", why: "The band must go from a lower to a higher value.")
            }
            guard !band.unit.isEmpty else { throw .invalidInput(input: "band", why: "The band needs its unit.") }
        default:
            break
        }
        let names = descriptor.parameters.map(\.name)
        if let unknown = request.parameters.keys.sorted().first(where: { !names.contains($0) }) {
            let problem = AnalysisParameter.Problem.unknown(takes: names)
            throw .invalidInput(input: unknown, why: "\(unknown) \(problem.english).")
        }
        var parameters: [String: JSONValue] = [:]
        for parameter in descriptor.parameters {
            switch parameter.checked(request.parameters[parameter.name]) {
            case .success(let value): parameters[parameter.name] = value
            case .failure(let problem):
                throw .invalidInput(input: parameter.name, why: "\(parameter.name) \(problem.english).")
            }
        }
        // The unit spectral parameters are in, kept only where it says something: with no band, and
        // a spectral value given (plan 68 T1). Otherwise absent, and the run's key is as it was.
        let said = request.parametersUnit.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
        let unit = request.band == nil && descriptor.givesSpectralValues(parameters) ? said : nil
        return AnalysisCall(runID: runID, descriptor: descriptor, inputs: request.inputs, band: request.band,
                            parameters: parameters, parametersUnit: unit, by: request.by)
    }

    // MARK: - The cache key

    /// A hash of the analysis, its version, the code that runs it, the
    /// parameters, the band and each input's identity, choice, checksum and
    /// the facts the person said of it;
    /// nil when an input has no checksum, as its data may have changed under
    /// the same name.
    public static func cacheKey(of call: AnalysisCall, code: String? = nil) -> String? {
        guard call.inputs.allSatisfy({ !($0.checksum ?? "").isEmpty }) else { return nil }
        struct Keyed: Encodable {
            let analysis: String
            let version: String
            let code: String?
            let inputs: [AnalysisInput]
            let band: AnalysisBand?
            let parameters: [String: JSONValue]
            /// Absent when nil: a run's key from before plan 68 is the same.
            let parametersUnit: String?
        }
        let keyed = Keyed(analysis: call.descriptor.id, version: call.descriptor.version, code: code,
                          inputs: call.inputs.map {
                              AnalysisInput(identity: $0.identity, name: "", choice: $0.choice, checksum: $0.checksum, facts: $0.facts)
                          },
                          band: call.band, parameters: call.parameters, parametersUnit: call.parametersUnit)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(keyed) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Run ids

    /// `20261109-104233-3fa1`: sorted by when, and unique enough that two
    /// runs started in the same second never share a folder.
    public static func runID(at date: Date = Date()) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let at = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02d-%02d%02d%02d-%04x", at.year ?? 0, at.month ?? 0, at.day ?? 0,
                      at.hour ?? 0, at.minute ?? 0, at.second ?? 0, UInt16.random(in: .min ... .max))
    }
}
