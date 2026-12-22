// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Every analysis, in the order the person reads them. An analysis joins by
/// one value here; the catalogue checks each one as it is made, so a
/// malformed descriptor stops the app at launch, not in a person's run.
public struct AnalysisCatalog: Sendable, Equatable {
    public let all: [AnalysisDescriptor]

    public init(_ descriptors: [AnalysisDescriptor]) {
        let problems = Self.problems(in: descriptors)
        precondition(problems.isEmpty, "AnalysisCatalog: \(problems.joined(separator: "; "))")
        all = descriptors
    }

    /// The analyses Verbinal ships.
    public static let standard = AnalysisCatalog([
        SpectrumAnalyses.fitLineProfile,
        SpectrumAnalyses.lineMoments,
        SpectrumAnalyses.normalizeContinuum,
        SpectrumAnalyses.baseline,
        SpectrumAnalyses.stackEpochs,
        SpectrumAnalyses.radialVelocity,
        SpectrumAnalyses.templateRedshift,
    ])

    public subscript(id: String) -> AnalysisDescriptor? {
        all.first { $0.id == id }
    }

    public func analyses(_ kind: AnalysisDescriptor.Kind) -> [AnalysisDescriptor] {
        all.filter { $0.engine.kind == kind }
    }

    /// Names a tool takes besides the parameters: the descriptor's inputs,
    /// and what every analysis tool adds (plan 55 2.7).
    public static let reservedNames: Set<String> = ["source", "sources", "band", "rerun", "wait", "why"]

    // MARK: - Checks

    /// What is wrong with `descriptors` as a catalogue; empty when nothing is.
    public static func problems(in descriptors: [AnalysisDescriptor]) -> [String] {
        var problems: [String] = []
        var ids: Set<String> = []
        for descriptor in descriptors {
            if !ids.insert(descriptor.id).inserted { problems.append("\(descriptor.id) is listed twice") }
            problems += Self.problems(in: descriptor).map { "\(descriptor.id): \($0)" }
            // A value suggested from another analysis's run names a value that analysis gives (plan 68 T5).
            for parameter in descriptor.parameters {
                guard case .fromRun(let analysis, let value, _)? = parameter.suggested else { continue }
                // One value under the output's own name: one per component is `<name>_1`.
                let gives = descriptors.first { $0.id == analysis }?.outputs.contains { output in
                    output.name == value && !output.perComponent && { if case .value = output.kind { true } else { false } }()
                } ?? false
                if !gives { problems.append("\(descriptor.id): \(parameter.name) is suggested from \(analysis)'s \(value), which it does not give") }
            }
        }
        return problems
    }

    static func problems(in descriptor: AnalysisDescriptor) -> [String] {
        var problems: [String] = []
        let id = descriptor.id
        if id.range(of: #"^[a-z][a-z0-9]*(_[a-z0-9]+)+$"#, options: .regularExpression) == nil {
            problems.append("its id is not snake case with an area prefix")
        }
        if !id.hasPrefix(descriptor.area.prefix) {
            problems.append("its id does not start with \(descriptor.area.prefix), its area's prefix")
        }
        if descriptor.version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) == nil {
            problems.append("its version \(descriptor.version) is not major.minor.patch")
        }
        for (name, text) in [("title", descriptor.title), ("summary", descriptor.summary), ("method", descriptor.method)]
        where isBlank(text) {
            problems.append("it has no \(name)")
        }
        if !descriptor.summary.hasSuffix(".") { problems.append("its summary is not a sentence ending in a full stop") }
        if descriptor.inputs.count.lowerBound < 1 { problems.append("it takes no sources") }
        if descriptor.inputs.band != .none, descriptor.inputs.data != .spectrum {
            problems.append("a band is a stretch of a spectrum: it takes \(descriptor.inputs.data.said.several)")
        }
        if case .native(let basedOn) = descriptor.engine, basedOn.isEmpty {
            problems.append("a native analysis names the function it ports")
        }
        if case .canfar(_, .either(let above), _) = descriptor.engine, above < 2 {
            problems.append("a job above \(above) inputs is always a job: say .job")
        }
        if case .canfar(_, _, let calls) = descriptor.engine, calls.range(of: #"^[a-z_][a-z0-9_]*$"#, options: .regularExpression) == nil {
            problems.append("a CANFAR analysis names its recipe's function on arrays")
        }
        problems += parameterProblems(descriptor.parameters)
        // What the cautions read by name before a run.
        if let name = descriptor.inputs.errorsParameter, !isNumeric(descriptor.parameter(name)) {
            problems.append("it takes errors from \(name), which is not one of its numbers")
        }
        if let reach = descriptor.inputs.reach {
            if !isNumeric(descriptor.parameter(reach.zmax)) {
                problems.append("it reaches up to \(reach.zmax), which is not one of its numbers")
            }
            if !(reach.rest.lowerBound > 0 && reach.rest.upperBound.isFinite && reach.leastZ > -1 && reach.leastZ.isFinite) {
                problems.append("its reach is not of real wavelengths")
            }
        }
        problems += outputProblems(descriptor.outputs)
        // A caution it cannot say would reach the person as a code (plan 59 M2).
        for check in descriptor.cautions {
            if AnalysisWording.cautions["\(id).\(check.code)"] ?? AnalysisWording.cautions[check.code] == nil {
                problems.append("caution \(check.rawValue) has no wording")
            }
            if descriptor.inputs.data != .spectrum {
                problems.append("caution \(check.rawValue) is of spectra: it takes \(descriptor.inputs.data.said.several)")
            }
            if check == .bandLeftSelected, descriptor.inputs.band == .optional {
                problems.append("caution \(check.rawValue) is checked of every optional band: do not list it")
            }
            if check.comparesSpectra, descriptor.inputs.count.upperBound < 2 || !descriptor.inputs.observations {
                problems.append("caution \(check.rawValue) compares spectra and their observations: it takes neither")
            }
            if [.notInFrame, .mixedCorrections].contains(check), descriptor.inputs.correctsFrames == nil {
                problems.append("caution \(check.rawValue) needs to know which choice corrects frames (correctsFrames)")
            }
        }
        if Set(descriptor.cautions).count != descriptor.cautions.count { problems.append("a caution is listed twice") }
        if let telling = descriptor.telling, descriptor.tellingOutput.map({ if case .value = $0.kind { true } else { false } }) != true {
            problems.append("its telling value \(telling) is not one of its values")
        }
        if let overlay = descriptor.overlay, !descriptor.outputs.contains(where: { $0.name == overlay && $0.kind == .series }) {
            problems.append("its overlay \(overlay) is not one of its series")
        }
        if let choice = descriptor.inputs.correctsFrames {
            let options: [AnalysisParameter.Option] = if case .choice(let options, _)? = descriptor.parameter(choice.parameter)?.kind { options } else { [] }
            if !options.contains(where: { $0.id == choice.corrects }) {
                problems.append("it corrects frames by \(choice.parameter) \(choice.corrects), which is not one of its choices")
            }
        }
        return problems
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func isNumeric(_ parameter: AnalysisParameter?) -> Bool {
        switch parameter?.kind {
        case .number, .integer: true
        default: false
        }
    }

    private static func parameterProblems(_ parameters: [AnalysisParameter]) -> [String] {
        var problems: [String] = []
        var names: Set<String> = []
        for parameter in parameters {
            let name = parameter.name
            if !names.insert(name).inserted { problems.append("parameter \(name) is listed twice") }
            if name.range(of: #"^[a-z][a-zA-Z0-9]*$"#, options: .regularExpression) == nil {
                problems.append("parameter \(name) is not lower camel case")
            }
            if reservedNames.contains(name) { problems.append("parameter \(name) takes a name every analysis tool uses") }
            if isBlank(parameter.title) || isBlank(parameter.help) { problems.append("parameter \(name) has no title or help") }
            if let suggestion = parameter.suggested, !fits(suggestion, parameter) {
                problems.append("parameter \(name) is of a kind its suggestion cannot fill")
            }
            switch parameter.kind {
            case .number(_, let range, let value):
                if let range, let value, !range.contains(value) { problems.append("parameter \(name)'s default is out of its range") }
            case .integer(let range, let value):
                if let value, !range.contains(value) { problems.append("parameter \(name)'s default is out of its range") }
            case .choice(let options, let value):
                let ids = options.map(\.id)
                if Set(ids).count != ids.count || ids.count < 2 { problems.append("parameter \(name) needs two or more distinct options") }
                if !ids.contains(value) { problems.append("parameter \(name)'s default is not one of its options") }
            case .numbers(_, let max):
                if max < 1 { problems.append("parameter \(name) takes no numbers") }
                if case .bandPeaks(let countFrom?)? = parameter.suggested {
                    if case .integer? = parameters.first(where: { $0.name == countFrom })?.kind {} else {
                        problems.append("parameter \(name)'s suggestion counts by \(countFrom), which is not one of its whole numbers")
                    }
                }
            case .ranges(_, let max):
                if max < 1 { problems.append("parameter \(name) takes no ranges") }
            case .flag:
                break
            }
        }
        return problems
    }

    private static func fits(_ suggestion: AnalysisParameter.Suggestion, _ parameter: AnalysisParameter) -> Bool {
        switch (suggestion, parameter.kind) {
        case (.bandPeaks, .numbers), (.bandMarks, .ranges): true
        case (.fromRun, _): isNumeric(parameter)
        default: false
        }
    }

    private static func outputProblems(_ outputs: [AnalysisDescriptor.Output]) -> [String] {
        var problems: [String] = []
        var names: Set<String> = []
        if outputs.isEmpty { problems.append("it gives nothing") }
        for output in outputs {
            if !names.insert(output.name).inserted { problems.append("output \(output.name) is listed twice") }
            if isBlank(output.title) { problems.append("output \(output.name) has no title") }
            if output.name.range(of: #"^[a-z][a-zA-Z0-9]*$"#, options: .regularExpression) == nil {
                problems.append("output \(output.name) is not lower camel case")
            }
            if case .product(let fileExtension) = output.kind,
               fileExtension.range(of: #"^[a-z0-9]+$"#, options: .regularExpression) == nil {
                problems.append("product \(output.name)'s extension is not plain")
            }
        }
        return problems
    }
}
