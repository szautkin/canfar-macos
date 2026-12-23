// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// One source a run reads, by an identity every device shares when it has
/// one (`vos:`, `caom:`), else its path on this Mac.
public struct AnalysisInput: Codable, Sendable, Equatable {
    public var identity: String
    /// The file's name, for the person.
    public var name: String
    /// Which spectrum of the file, by its reader's choice.
    public var choice: String?
    /// The content's checksum. Without one a run is never reused: the same
    /// identity may hold other data by now.
    public var checksum: String?
    /// What the person said of it (plan 59 M4): sent with it, and part of the
    /// cache key — a run on what they said is not one on what the file said.
    public var facts: SourceFacts?

    public init(identity: String, name: String, choice: String? = nil, checksum: String? = nil, facts: SourceFacts? = nil) {
        self.identity = identity
        self.name = name
        self.choice = choice
        self.checksum = checksum
        self.facts = facts?.isEmpty == true ? nil : facts
    }
}

/// A spectral band, `[lower, upper]`, in `unit` (a FITS/VO unit string).
public struct AnalysisBand: Codable, Sendable, Hashable {
    public var lower: Double
    public var upper: Double
    public var unit: String

    public init(lower: Double, upper: Double, unit: String) {
        self.lower = lower
        self.upper = upper
        self.unit = unit
    }
}

/// What is asked: an analysis, its sources, a band and the parameters as
/// given — by the Inspector's form or a tool's arguments.
public struct AnalysisRequest: Sendable, Equatable {
    public var analysis: String
    public var inputs: [AnalysisInput]
    public var band: AnalysisBand?
    public var parameters: [String: JSONValue]
    /// The unit the parameters on the spectral axis are given in, when the
    /// run has no band to say it (plan 68 T1): a baseline's line windows on
    /// the whole spectrum. With a band, the band's unit; nil besides.
    public var parametersUnit: String?
    /// Who asked for it: kept with the run, never part of its cache key.
    public var by: MadeBy

    public init(analysis: String, inputs: [AnalysisInput], band: AnalysisBand? = nil,
                parameters: [String: JSONValue] = [:], parametersUnit: String? = nil, by: MadeBy = .person) {
        self.analysis = analysis
        self.inputs = inputs
        self.band = band
        self.parameters = parameters
        self.parametersUnit = parametersUnit
        self.by = by
    }
}

/// A request that holds to its descriptor, as an engine is given it: the
/// parameters checked, each with its value or default.
public struct AnalysisCall: Sendable, Equatable {
    /// The run's id, also its folder's name, `runs/<id>/`.
    public let runID: String
    public let descriptor: AnalysisDescriptor
    public let inputs: [AnalysisInput]
    public let band: AnalysisBand?
    public let parameters: [String: JSONValue]
    /// The unit its spectral parameters are in without a band (`AnalysisRequest.parametersUnit`).
    public var parametersUnit: String?
    /// Who asked for it.
    public var by: MadeBy = .person

    /// The unit the parameters on the spectral axis are in: the band's, else the one said.
    public var spectralParametersUnit: String? { band?.unit ?? parametersUnit }
}

/// Why an analysis cannot run now, said without language: the person's
/// view and an assistant's answer each say it their way.
public enum AnalysisBlock: Sendable, Equatable {
    /// CANFAR analyses run on the person's account.
    case signedOut
    /// No compute image is chosen in Settings ▸ AI Compute.
    case noComputeImage
    /// The chosen image lacks these, or has them too old.
    case needs([String])
    /// Its own known answer came out wrong on the chosen image: what it
    /// would give there cannot be trusted (plan 59 Q1).
    case knownAnswerWrong
    /// The compute session runs this image, on which Verbinal's runner does
    /// not answer: nothing sent to it would run (plan 62).
    case noRunner(image: String)
    /// No engine of its kind is set up in this build.
    case noEngine(AnalysisDescriptor.Kind)

    public var code: String {
        switch self {
        case .signedOut: "signedOut"
        case .noComputeImage: "noComputeImage"
        case .needs: "needsPackages"
        case .knownAnswerWrong: "knownAnswerWrong"
        case .noRunner: "noRunner"
        case .noEngine: "noEngine"
        }
    }

    public var english: String {
        switch self {
        case .signedOut: "It runs on CANFAR: sign in first."
        case .noComputeImage: "It runs on CANFAR: choose a compute image in Settings ▸ AI Compute first."
        case .needs(let packages): "The compute image needs \(packages.joined(separator: ", ")): Get Ready for Analyses."
        case .knownAnswerWrong: "Its own known answer came out wrong on this compute image: its results there cannot be trusted. Get Ready for Analyses to check again, or choose another image."
        case .noRunner(let image): "The compute session runs \(image), and Verbinal's runner does not answer on it: nothing sent there runs. Choose an image with the runner in Settings ▸ AI Compute, then stop the session."
        case .noEngine(let kind): "This build of Verbinal cannot run \(kind.rawValue) analyses."
        }
    }
}

/// Whether an analysis can run now.
public enum AnalysisAvailability: Sendable, Equatable {
    case ready
    case blocked(AnalysisBlock)
}

/// Why a run gave no result. Typed, so the person's view, an assistant's
/// answer and the run record each say it their way.
public enum AnalysisFailure: Error, Sendable, Equatable {
    case unknownAnalysis(String)
    /// A source, the band or a parameter does not hold to the descriptor —
    /// checked before anything is sent — or the recipe refused it. `why` is
    /// one whole sentence, the input named in it.
    case invalidInput(input: String, why: String)
    /// It cannot run now, and was not sent.
    case blocked(AnalysisBlock)
    /// The engine or the recipe failed; `details` is the log behind Details.
    case failed(code: String, text: String, details: String?)
    /// What came back breaks the contract.
    case badResult([String])
    case cancelled

    public var code: String {
        switch self {
        case .unknownAnalysis: "unknownAnalysis"
        case .invalidInput: "invalidInput"
        case .blocked(let block): block.code
        case .failed(let code, _, _): code
        case .badResult: "badResult"
        case .cancelled: "cancelled"
        }
    }

    public var english: String {
        switch self {
        case .unknownAnalysis(let id): "There is no analysis \(id)."
        // `why` is a sentence that names the input already.
        case .invalidInput(_, let why): why
        case .blocked(let block): block.english
        case .failed(_, let text, _): text
        case .badResult(let problems): "Its result could not be used: \(problems.joined(separator: "; "))."
        case .cancelled: "It was cancelled."
        }
    }
}

/// A finished run, as the project keeps it in `runs/<id>/run.json`: the
/// provenance — which analysis, version, engine and method, with what
/// parameters on which data — and what it gave.
public struct AnalysisRun: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let analysis: String
    public let version: String
    public let engine: AnalysisDescriptor.Kind
    public let method: String
    public let inputs: [AnalysisInput]
    public let band: AnalysisBand?
    /// Every parameter, given or by default.
    public let parameters: [String: JSONValue]
    /// The unit its spectral parameters are in, for a run with no band; nil
    /// with a band, without such a parameter, or in a run kept before plan 68.
    public let parametersUnit: String?
    /// Nil when an input had no checksum, so it is never reused.
    public let cacheKey: String?
    public let startedAt: Date
    public let finishedAt: Date
    public let envelope: AnalysisEnvelope
    /// Who asked for it — the person or an assistant, its author; nil in a
    /// run kept before it was said (2026-11-12).
    public let by: MadeBy?

    /// The unit its spectral parameters are in: its band's, else the one it
    /// says (plan 68 T1); nil when neither says one.
    public var spectralParametersUnit: String? { band?.unit ?? parametersUnit }

    /// As a project keeps it, `runs/<id>/run.json`: dates as ISO 8601 to the
    /// millisecond, keys sorted, for a person or a script to read.
    public func data() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(AnalysisDates.shared.string(from: date, fractional: true))
        }
        return try encoder.encode(self)
    }

    /// A record, its dates with or without their fraction of a second.
    public static func decoded(from data: Data) throws -> AnalysisRun {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = AnalysisDates.shared.date(from: text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not an ISO 8601 date: \(text)"))
            }
            return date
        }
        return try decoder.decode(AnalysisRun.self, from: data)
    }

    public init(call: AnalysisCall, cacheKey: String?, startedAt: Date, finishedAt: Date,
                envelope: AnalysisEnvelope) {
        id = call.runID
        analysis = call.descriptor.id
        version = call.descriptor.version
        engine = call.descriptor.engine.kind
        method = call.descriptor.method
        inputs = call.inputs
        band = call.band
        parameters = call.parameters
        parametersUnit = call.parametersUnit
        self.cacheKey = cacheKey
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.envelope = envelope
        by = call.by
    }
}

/// The two ISO 8601 formatters run records and tables are written with, made
/// once. `Date.ISO8601FormatStyle` truncates where these round.
final class AnalysisDates: @unchecked Sendable {
    static let shared = AnalysisDates()
    private let lock = NSLock()
    private let fractional = ISO8601DateFormatter()
    private let whole = ISO8601DateFormatter()

    private init() {
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        whole.formatOptions = [.withInternetDateTime]
    }

    func string(from date: Date, fractional withFraction: Bool) -> String {
        lock.withLock { (withFraction ? fractional : whole).string(from: date) }
    }

    /// With or without its fraction of a second.
    func date(from text: String) -> Date? {
        lock.withLock { fractional.date(from: text) ?? whole.date(from: text) }
    }
}
