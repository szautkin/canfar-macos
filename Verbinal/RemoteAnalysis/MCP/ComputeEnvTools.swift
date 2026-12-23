// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The compute environment for Verbinal's analyses, for assistants (plan 55
/// 2.4): what the last check found, and a check now.
enum ComputeEnvTools {
    struct Output: Encodable, Sendable, Equatable {
        /// The compute image the analyses run on; nil when none is chosen.
        let image: String?
        /// signedOut, notSetUp, unverified, checking, verified or stale.
        let state: String
        /// Why a report no longer holds: packageUpdated, importFailed or userSiteChanged.
        let stale: String?
        let verifiedAt: String?
        /// session (checked on it) or imageManifest (from its package list).
        let source: String?
        let package: String?
        let python: String?
        let requirements: [Requirement]?
        let knownAnswers: KnownAnswers?
        let linearAlgebra: Bool?
        let projectWritable: Bool?
        let proxyCertificate: Bool?
        let dataReachable: Bool?
        let cores: Double?
        let memoryGB: Double?
        let analyses: [Analysis]
        let note: String

        struct Requirement: Encodable, Sendable, Equatable {
            let name: String
            let minimum: String?
            let status: String
            let version: String?
            let origin: String?
            let shadows: String?
            let error: String?
        }

        struct KnownAnswers: Encodable, Sendable, Equatable {
            let passed: Int
            let total: Int
            let wrong: [String]
        }

        struct Analysis: Encodable, Sendable, Equatable {
            let id: String
            let title: String
            let engine: String
            /// ready, or blocked with why.
            let availability: String
            let blockedBy: String?
            let why: String?
        }
    }

    /// The answer for `image` (nil: none chosen), as `environment` knows it.
    @MainActor
    static func output(image: String?, signedIn: Bool, environment: ComputeEnvironment, manifest: String?,
                       analyses: [(AnalysisDescriptor, AnalysisAvailability)]) -> Output {
        let rows = analyses.map { descriptor, availability -> Output.Analysis in
            switch availability {
            case .ready:
                return .init(id: descriptor.id, title: descriptor.title, engine: descriptor.engine.kind.rawValue,
                             availability: "ready", blockedBy: nil, why: nil)
            case .blocked(let block):
                return .init(id: descriptor.id, title: descriptor.title, engine: descriptor.engine.kind.rawValue,
                             availability: "blocked", blockedBy: block.code, why: block.english)
            }
        }
        guard signedIn else {
            return empty("signedOut", image: image, analyses: rows,
                         note: "The person is signed out: CANFAR analyses run on their account. Native ones run on this Mac.")
        }
        guard let image, !image.isEmpty else {
            return empty("notSetUp", image: nil, analyses: rows,
                         note: "No compute image is chosen in Settings ▸ AI Compute: the person chooses it.")
        }
        let state = environment.state(of: image, manifest: manifest)
        let report: ComputeEnvReport?
        let stale: String?
        let name: String
        switch state {
        case .unverified: (report, stale, name) = (nil, nil, "unverified")
        case .checking: (report, stale, name) = (environment.kept[image]?.report, nil, "checking")
        case .verified(let found): (report, stale, name) = (found, nil, "verified")
        case .stale(let found, let why): (report, stale, name) = (found, why.rawValue, "stale")
        }
        guard let report else {
            return empty(name, image: image, analyses: rows,
                         note: name == "checking" ? "A check is running."
                             : "Not checked yet: verify_compute_env checks it, and the first CANFAR analysis checks it in its own request.")
        }
        let wrong = report.knownAnswers.filter(\.isWrong).map(\.name)
        let note = if name == "checking" {
            "A check is running: what is here is from the one before."
        } else if let stale {
            "Checked, but it may no longer hold (\(stale)): the next CANFAR analysis checks again, or verify_compute_env now."
        } else {
            "Checked on the session: each package's status, where it came from (image, verbinal or userSite), and the known answers."
        }
        return Output(
            image: image, state: name, stale: stale, verifiedAt: report.verifiedAt.formatted(.iso8601),
            source: report.source.rawValue, package: report.package, python: report.python,
            requirements: report.requirements.map {
                .init(name: $0.name, minimum: $0.minimum, status: $0.status.rawValue, version: $0.version,
                      origin: $0.origin, shadows: $0.shadows, error: $0.error)
            },
            knownAnswers: .init(passed: report.knownAnswersPassed, total: report.knownAnswers.count, wrong: wrong),
            linearAlgebra: report.linearAlgebra, projectWritable: report.projectWritable,
            proxyCertificate: report.proxyCertificate, dataReachable: report.dataReachable,
            cores: report.cores, memoryGB: report.memoryBytes.map { Double($0) / 1_073_741_824 },
            analyses: rows, note: note)
    }

    static func empty(_ state: String, image: String?, analyses: [Output.Analysis], note: String) -> Output {
        Output(image: image, state: state, stale: nil, verifiedAt: nil, source: nil, package: nil, python: nil,
               requirements: nil, knownAnswers: nil, linearAlgebra: nil, projectWritable: nil, proxyCertificate: nil,
               dataReachable: nil, cores: nil, memoryGB: nil, analyses: analyses, note: note)
    }

    /// One sentence of what a check found, for the person and the answer.
    static func sentence(_ report: ComputeEnvReport, descriptors: [AnalysisDescriptor]) -> String {
        let blocked = report.blocked(descriptors)
        var said = "Checked on \(report.image): \(report.requirements.filter(\.isUsable).count) of \(report.requirements.count) packages usable, "
            + "known answers \(report.knownAnswersPassed) of \(report.knownAnswers.count) right."
        if blocked.analyses == 0 {
            said += " Every CANFAR analysis can run."
        } else {
            let why = (blocked.packages.isEmpty ? [] : ["\(blocked.packages.joined(separator: ", ")) missing or not working"])
                + (blocked.wrong.isEmpty ? [] : ["known answer wrong: \(blocked.wrong.joined(separator: ", "))"])
            said += " \(blocked.analyses) of \(descriptors.count) CANFAR analyses blocked: \(why.joined(separator: "; "))."
        }
        if !report.shadowed.isEmpty {
            said += " Shadowed by ~/.local: \(report.shadowed.map(\.name).joined(separator: ", "))."
        }
        return said
    }
}

/// `get_compute_env`: what the last check of the compute environment found.
struct GetComputeEnvTool: JSONReadTool {
    typealias Args = EmptyArgs
    typealias Output = ComputeEnvTools.Output

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_compute_env",
        description: "What is known of the compute environment Verbinal's CANFAR analyses run on — the image chosen in Settings ▸ AI Compute: `state` (signedOut, notSetUp, unverified, checking, verified, or stale with why: packageUpdated, importFailed, userSiteChanged — the account's ~/.local changed since); and, once checked, each package the analyses need with its status (ok, missing, tooOld, broken, shadowed by the account's ~/.local), version and where it came from (image, verbinal, userSite), the known answers right of those run, numpy's linear algebra, whether the project can be written, the proxy certificate, CADC data reachable, cores and memory. `analyses` lists every analysis, native and CANFAR, ready or blocked with why. verify_compute_env checks it now. Read-only; asks nothing of CANFAR.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    let read: @Sendable () async -> Output
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output { await read() }
}

/// `verify_compute_env`: a check of the compute environment now — a
/// proposal, as it uses the person's compute session.
struct VerifyComputeEnvTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite
    typealias Args = EmptyArgs

    let definition = AIToolDefinition.withStaticSchema(
        name: "verify_compute_env",
        description: "Check the compute environment of the image chosen in Settings ▸ AI Compute for Verbinal's CANFAR analyses, now, as the person's Verify Now does: Verbinal's analysis package is deployed to ~/.verbinal/analysis/<version>/ when it is not there, and checks, on the compute session, each package the analyses need — whether it imports, its version, where it came from — then computes a known answer with each. Starts the compute session when it is stopped (about 1–2 min); the check itself takes seconds. Proposal-gated: it uses the person's CANFAR allocation. Once applied, `note` says what it found; get_compute_env gives the whole report. The first CANFAR analysis on an image not checked checks it anyway, in its own request.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)

    let ready: @Sendable () async -> ToolFailureReason?

    func plan(_ args: EmptyArgs, context: AIToolContext) async throws -> ProposalPlan {
        if let why = await ready() { throw why }
        return ProposalPlan(kind: "verify_compute_env",
                            summary: "Check the compute environment for Verbinal's analyses, on your compute session",
                            payload: Data("{}".utf8))
    }
}

extension AppState {
    func makeComputeEnvTools() -> [any AITool] {
        makeAnalysisPackageTools() + [makeSuggestAnalysisImagesTool(), GetComputeEnvTool { [weak self] in
            guard let self else { return ComputeEnvTools.empty("signedOut", image: nil, analyses: [], note: "") }
            return await self.computeEnvOutput()
        },
         VerifyComputeEnvTool { [weak self] in
            guard let self else { return .backendError("app state gone") }
            return await self.verifyComputeEnvRefusal()
        }]
    }

    /// Why a check cannot be asked for now; nil when it can.
    func verifyComputeEnvRefusal() -> ToolFailureReason? {
        if username.isEmpty { return .authRequired }
        if !remoteCompute.current.isConfigured {
            return .invalidArgument("No compute image is chosen in Settings ▸ AI Compute: the person chooses it.")
        }
        return nil
    }

    /// `get_compute_env`'s answer now.
    func computeEnvOutput() async -> ComputeEnvTools.Output {
        let runner = analyses.runner
        var rows: [(AnalysisDescriptor, AnalysisAvailability)] = []
        for descriptor in runner.catalog.all { rows.append((descriptor, await runner.availability(of: descriptor))) }
        let config = remoteCompute.current
        // The image analyses run on now: the live session's, else the one chosen.
        return ComputeEnvTools.output(image: config.isConfigured ? analysisImageNow : nil, signedIn: !username.isEmpty,
                                      environment: analyses.environment,
                                      manifest: analyses.canfar.deployer?.manifestHash, analyses: rows)
    }

    func makeComputeEnvAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        makeAnalysisPackageAppliers(activity: activity) + [ResultApplier<EmptyArgs>(
            kind: "verify_compute_env",
            result: { [weak self] _ in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                let canfar = await MainActor.run { self.analyses.canfar }
                do {
                    let report = try await canfar.verify()
                    let descriptors = await MainActor.run { self.analyses.runner.catalog.analyses(.canfar) }
                    return AutoAppliedAck.Extra(note: ComputeEnvTools.sentence(report, descriptors: descriptors))
                } catch let failure as AnalysisFailure {
                    throw ProposalApplyError.backendError(failure.english)
                }
            },
            activity: activity)]
    }
}

// MARK: - get_compute_state's `analyses`

extension AppState {
    /// Whether the CANFAR analyses can run on the compute image, in a line
    /// (plan 55: `get_compute_state.analyses`); nil when no image is chosen.
    func computeAnalysesSummary() -> String? {
        let config = remoteCompute.current
        guard config.isConfigured, !config.image.isEmpty else { return nil }
        let environment = analyses.environment
        switch environment.state(of: analysisImageNow, manifest: analyses.canfar.deployer?.manifestHash) {
        case .unverified:
            return "unverified: never checked on this image; the first CANFAR analysis checks it in its own request, verify_compute_env now"
        case .checking:
            return "checking"
        case .stale(_, let why):
            return "unverified: checked, but it may no longer hold (\(why.rawValue)); the next CANFAR analysis checks again"
        case .verified(let report):
            // The one rule of what blocks an analysis, as the chip and the other tools read it.
            let blocked = analyses.runner.catalog.all.compactMap { descriptor -> String? in
                guard descriptor.engine.kind == .canfar, let block = report.block(of: descriptor) else { return nil }
                if case .needs(let names) = block { return "\(descriptor.id) needs \(names.joined(separator: ", "))" }
                return "\(descriptor.id): \(block.english)"
            }
            return blocked.isEmpty ? "ready" : "blocked: " + blocked.joined(separator: "; ")
        }
    }
}
