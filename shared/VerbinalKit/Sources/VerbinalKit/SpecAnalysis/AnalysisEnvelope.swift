// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// What a run gives back, whichever engine ran it: the JSON a recipe of
/// `verbinal_analysis` prints, and what a native analysis returns, so the
/// results, the runs table and the provenance never depend on the engine.
///
/// ```json
/// { "analysis": "spec_fit_line_profile", "version": "1.0.0", "status": "ok",
///   "values": { "flux_1": { "value": 3.1e-15, "sigma": 0.2e-15, "unit": "erg / (s cm2)" } },
///   "series": { "model": { "x": [], "y": [] } },
///   "products": { "profile": "products/HD12345_Halpha_profile.ecsv" },
///   "warnings": [ { "code": "noErrorColumn", "text": "…" } ],
///   "env": { "python": "3.11.15", "astropy": "8.0.1" },
///   "timing": { "seconds": 1.8 } }
/// ```
///
/// A series holds only finite numbers: a recipe leaves the others out, as
/// JSON has no NaN.
public struct AnalysisEnvelope: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable {
        case ok
        /// The recipe refused an input; `problem` says which and why.
        case invalidInput
        /// It ran and failed; `problem` says why.
        case failed
        /// The package's files are not what its manifest says: redeploy.
        case packageChanged
    }

    public struct Measured: Codable, Sendable, Equatable {
        public var value: Double
        public var sigma: Double?
        public var unit: String?
        public init(value: Double, sigma: Double? = nil, unit: String? = nil) {
            self.value = value
            self.sigma = sigma
            self.unit = unit
        }
    }

    public struct Series: Codable, Sendable, Equatable {
        public var x: [Double]
        public var y: [Double]
        public init(x: [Double], y: [Double]) {
            self.x = x
            self.y = y
        }
    }

    /// A warning: its code, its English — what tools give — and the numbers
    /// in it by name, so the app says it in the person's language, as a
    /// parameter's problem is typed.
    public struct Note: Codable, Sendable, Equatable {
        public var code: String
        public var text: String
        public var args: [String: JSONValue]?
        /// What the person can do about it (plan 59 M3), beside its args.
        public var remedies: [AnalysisRemedy]?
        public init(code: String, text: String, args: [String: JSONValue]? = nil, remedies: [AnalysisRemedy]? = nil) {
            self.code = code
            self.text = text
            self.args = args
            self.remedies = remedies
        }

        /// A number among its args, whether written as an integer or not.
        public func number(_ name: String) -> Double? {
            args?[name]?.number
        }
    }

    public struct Problem: Codable, Sendable, Equatable {
        public var code: String
        /// The input or parameter refused, for `invalidInput`.
        public var input: String?
        public var text: String
        public init(code: String, input: String? = nil, text: String) {
            self.code = code
            self.input = input
            self.text = text
        }
    }

    public struct Timing: Codable, Sendable, Equatable {
        public var seconds: Double
        public init(seconds: Double) { self.seconds = seconds }
    }

    public var analysis: String
    public var version: String
    public var status: Status
    public var values: [String: Measured]
    /// Results in words, such as which template matched.
    public var texts: [String: String]
    public var series: [String: Series]
    /// A product's output name → its path in the project folder.
    public var products: [String: String]
    public var warnings: [Note]
    public var problem: Problem?
    /// What it ran with: the interpreter and the packages' versions, or the
    /// engine for a native analysis.
    public var env: [String: String]
    public var timing: Timing?
    /// What the engine adds, never the recipe: its log (stderr), behind
    /// Details when the run failed.
    public var details: String?

    public init(analysis: String, version: String, status: Status = .ok,
                values: [String: Measured] = [:], texts: [String: String] = [:], series: [String: Series] = [:],
                products: [String: String] = [:], warnings: [Note] = [], problem: Problem? = nil,
                env: [String: String] = [:], timing: Timing? = nil) {
        self.analysis = analysis
        self.version = version
        self.status = status
        self.values = values
        self.texts = texts
        self.series = series
        self.products = products
        self.warnings = warnings
        self.problem = problem
        self.env = env
        self.timing = timing
    }

    private enum CodingKeys: String, CodingKey {
        case analysis, version, status, values, texts, series, products, warnings, problem, env, timing, details
    }

    /// Absent sections read as empty: a failed run says only its problem.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        analysis = try container.decode(String.self, forKey: .analysis)
        version = try container.decode(String.self, forKey: .version)
        status = try container.decode(Status.self, forKey: .status)
        values = try container.decodeIfPresent([String: Measured].self, forKey: .values) ?? [:]
        texts = try container.decodeIfPresent([String: String].self, forKey: .texts) ?? [:]
        series = try container.decodeIfPresent([String: Series].self, forKey: .series) ?? [:]
        products = try container.decodeIfPresent([String: String].self, forKey: .products) ?? [:]
        warnings = try container.decodeIfPresent([Note].self, forKey: .warnings) ?? []
        problem = try container.decodeIfPresent(Problem.self, forKey: .problem)
        env = try container.decodeIfPresent([String: String].self, forKey: .env) ?? [:]
        timing = try container.decodeIfPresent(Timing.self, forKey: .timing)
        details = try container.decodeIfPresent(String.self, forKey: .details)
    }

    // MARK: - The contract

    /// What is wrong with this envelope as `descriptor`'s answer: the
    /// runner refuses a result that breaks the contract rather than show
    /// half of one. Empty when it holds.
    public func problems(for descriptor: AnalysisDescriptor) -> [String] {
        var problems: [String] = []
        if analysis != descriptor.id { problems.append("it answers for \(analysis), not \(descriptor.id)") }
        if version != descriptor.version {
            problems.append("it was made by version \(version), not \(descriptor.version)")
        }
        switch status {
        case .ok:
            problems += missingOutputs(of: descriptor)
            problems += missingUnits(of: descriptor)
        case .invalidInput, .failed, .packageChanged:
            if problem == nil { problems.append("it says \(status.rawValue) without saying why") }
        }
        for (name, measured) in values.sorted(by: { $0.key < $1.key }) {
            if !measured.value.isFinite { problems.append("\(name) is not a finite number") }
            if let sigma = measured.sigma, !(sigma.isFinite && sigma >= 0) {
                problems.append("\(name)'s σ is not a finite number ≥ 0")
            }
        }
        // JSON has no NaN: a run that held one could not be kept.
        for (name, series) in series.sorted(by: { $0.key < $1.key }) {
            if series.x.count != series.y.count {
                problems.append("series \(name) has \(series.x.count) x and \(series.y.count) y")
            }
            if !(series.x.allSatisfy(\.isFinite) && series.y.allSatisfy(\.isFinite)) {
                problems.append("series \(name) holds a number that is not finite")
            }
        }
        if let seconds = timing?.seconds, !(seconds.isFinite && seconds >= 0) {
            problems.append("its time is not a finite number ≥ 0")
        }
        for (name, path) in products.sorted(by: { $0.key < $1.key }) where !Self.isProductPath(path) {
            problems.append("product \(name) is not inside products/: \(path)")
        }
        // A remedy names only what the descriptor has: a button that cannot apply is worse than none.
        for note in warnings {
            for remedy in note.remedies ?? [] {
                problems += remedy.problems(for: descriptor).map { "warning \(note.code): \($0)" }
            }
        }
        return problems
    }

    private func missingOutputs(of descriptor: AnalysisDescriptor) -> [String] {
        descriptor.outputs.filter { !$0.optional }.compactMap { output in
            let key = output.keys.first
            switch output.kind {
            case .value:
                return values[key] == nil ? "it gives no \(output.keys.pattern)" : nil
            case .text:
                return texts[key] == nil ? "it gives no \(output.keys.pattern)" : nil
            case .series:
                return series[key] == nil ? "it gives no series \(output.keys.pattern)" : nil
            case .product:
                return products[key] == nil ? "it gives no product \(output.keys.pattern)" : nil
            }
        }
    }

    /// Every value given with a unit to say, the optional ones and each component's too.
    private func missingUnits(of descriptor: AnalysisDescriptor) -> [String] {
        let united = descriptor.outputs.filter { if case .value(let unit) = $0.kind { unit.hasUnit } else { false } }
        return values.keys.sorted().filter { key in
            (values[key]?.unit ?? "").isEmpty && united.contains { output in
                guard output.perComponent else { return key == output.name }
                return key.hasPrefix(output.name + "_") && Int(key.dropFirst(output.name.count + 1)) != nil
            }
        }.map { "\($0) has no unit" }
    }

    /// A path a recipe may write: relative, inside `products/`, never up —
    /// asked before a product is fetched, too.
    public static func isProductPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.first == "products" && !parts.contains("..")
            && !parts.contains(".") && !parts.dropFirst().contains("") && !path.hasPrefix("/")
            && !path.unicodeScalars.contains { $0 == "\\" || $0.properties.generalCategory == .control }
    }
}
