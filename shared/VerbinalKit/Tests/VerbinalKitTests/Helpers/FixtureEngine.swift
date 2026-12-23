// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// An engine that answers what it is told to, and remembers what it was
/// asked: for tests of the runner, the Inspector and the tools without a
/// Mac's analysis code or a CANFAR session. The app's tests compile this file
/// too (project.yml); no app does.
actor FixtureEngine: AnalysisEngine {
    typealias Answer = @Sendable (AnalysisCall) async throws -> AnalysisEnvelope

    nonisolated let kind: AnalysisDescriptor.Kind
    private var answer: Answer
    private var availability: AnalysisAvailability
    private var code: String?
    /// Every call it was given, in order.
    private(set) var calls: [AnalysisCall] = []

    /// Answers `answer`, by default an envelope that holds to the
    /// descriptor (`FixtureEngine.holding(_:)`).
    init(kind: AnalysisDescriptor.Kind, availability: AnalysisAvailability = .ready, code: String? = nil,
                answer: @escaping Answer = { FixtureEngine.holding($0) }) {
        self.kind = kind
        self.availability = availability
        self.code = code
        self.answer = answer
    }

    func availability(of descriptor: AnalysisDescriptor) -> AnalysisAvailability { availability }

    func run(_ call: AnalysisCall) async throws -> AnalysisEnvelope {
        calls.append(call)
        return try await answer(call)
    }

    func codeIdentity() -> String? { code }

    func set(availability: AnalysisAvailability) { self.availability = availability }
    func set(code: String?) { self.code = code }
    func set(answer: @escaping Answer) { self.answer = answer }

    /// An answer that gives every output the descriptor declares: 1 in `unit`
    /// for a value (± 0.1 where it has a σ), `[0, 1]` for a series, and a file in
    /// `products/` for a product.
    static func holding(_ call: AnalysisCall) -> AnalysisEnvelope {
        let descriptor = call.descriptor
        var envelope = AnalysisEnvelope(analysis: descriptor.id, version: descriptor.version,
                                        env: ["engine": "fixture"], timing: .init(seconds: 0))
        for output in descriptor.outputs {
            let key = output.keys.first
            switch output.kind {
            case .value(let unit):
                envelope.values[key] = .init(value: 1, sigma: output.hasSigma && unit != .none ? 0.1 : nil,
                                             unit: unit.hasUnit ? "unit" : nil)
            case .text:
                envelope.texts[key] = "words"
            case .series:
                envelope.series[key] = .init(x: [0, 1], y: [0, 1])
            case .product(let fileExtension):
                envelope.products[key] = "products/\(call.runID)_\(output.name).\(fileExtension)"
            }
        }
        return envelope
    }
}
