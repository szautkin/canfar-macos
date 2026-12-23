// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// One analysis, as one value (plan 55 "Analyses: one catalogue, two
/// engines"). The Inspector's form, the MCP tool's name, schema and
/// description, the dispatch, the run's provenance and the manual's table
/// all come from it, so a new analysis is one value plus its function or
/// its recipe, and no `switch` is edited.
///
/// Its texts are English: the tools and the English manual read them as
/// they are, and the app shows them in the person's language by looking
/// each one up as a key.
public struct AnalysisDescriptor: Sendable, Equatable, Identifiable {
    /// Also the MCP tool's name and, on CANFAR, the recipe's:
    /// `<area prefix>_<words>`, snake case.
    public let id: String
    /// The method's version. It joins the cache key and the provenance, so
    /// a change to what it computes makes a new one.
    public let version: String
    public let title: String
    /// One sentence: what it measures.
    public let summary: String
    /// How, said so that two numbers never pass for the same measurement.
    public let method: String
    public let area: Area
    public let engine: Engine
    public let inputs: Inputs
    public let parameters: [AnalysisParameter]
    public let outputs: [Output]
    /// What one run usually takes once it has started, in seconds; for a
    /// CANFAR analysis, on a session already up.
    public let usualSeconds: ClosedRange<Int>
    /// What it checks of its sources before a run, said with its remedies
    /// above Run and by `check_analysis` (plan 59 M2).
    public let cautions: [AnalysisCautions.Check]
    /// The value that tells one run from another in a list — a line's
    /// centre, a stack's S/N — by its envelope key (plan 59 2.9).
    public let telling: String?
    /// The series drawn over the spectrum while its result is on show — on
    /// the data's own axis and flux (plan 59 2.7, A8): a fit's model, a
    /// continuum; nil for one that is not (a correlation).
    public let overlay: String?

    public init(id: String, version: String, title: String, summary: String, method: String,
                area: Area, engine: Engine, inputs: Inputs, parameters: [AnalysisParameter] = [],
                outputs: [Output], usualSeconds: ClosedRange<Int>, cautions: [AnalysisCautions.Check] = [],
                telling: String? = nil, overlay: String? = nil) {
        self.id = id
        self.version = version
        self.title = title
        self.summary = summary
        self.method = method
        self.area = area
        self.engine = engine
        self.inputs = inputs
        self.parameters = parameters
        self.outputs = outputs
        self.usualSeconds = usualSeconds
        self.cautions = cautions
        self.telling = telling
        self.overlay = overlay
    }

    /// The output its telling value is of.
    public var tellingOutput: Output? {
        guard let telling else { return nil }
        return outputs.first { $0.keys.first == telling || $0.name == telling }
    }

    /// The parameter named `name`.
    public func parameter(_ name: String) -> AnalysisParameter? {
        parameters.first { $0.name == name }
    }

    /// Whether `values` gives one of its parameters on the spectral axis — a
    /// line's starting centres, a baseline's line windows — something, not
    /// nothing (`null`, an empty list): what needs its unit said (plan 68 T1).
    public func givesSpectralValues(_ values: [String: JSONValue]) -> Bool {
        !spectralParameters(givenIn: values).isEmpty
    }

    /// Those of its parameters on the spectral axis that `values` gives something.
    func spectralParameters(givenIn values: [String: JSONValue]) -> [AnalysisParameter] {
        parameters.filter { parameter in
            guard parameter.isSpectral, let value = values[parameter.name], value != .null, value != .array([]) else { return false }
            return true
        }
    }

    /// The first parameter on the spectral axis with a number that has no
    /// place in `unit` (0 nm as a frequency); nil when all convert.
    func unplacedSpectralParameter(_ values: [String: JSONValue], from: SpectralUnit, to unit: SpectralUnit) -> String? {
        func unplaced(_ value: JSONValue) -> Bool {
            if case .array(let items) = value { return items.contains(where: unplaced) }
            return value.number.map { SpectralUnit.convert($0, from: from, to: unit) == nil } ?? false
        }
        return spectralParameters(givenIn: values).first { unplaced(values[$0.name] ?? .null) }?.name
    }

    /// `values` with those of its parameters on the spectral axis — a line's
    /// starting centres, a baseline's line windows — converted from `from`
    /// to `unit`, each window low first again (a frequency axis runs the other
    /// way); the others as they are. The one rule the form, the tools and the
    /// engine convert by: the unit shown to the unit runs are set up in, and
    /// that to the data's (plan 64, plan 68 T7).
    public func spectralValues(_ values: [String: JSONValue], from: SpectralUnit, to unit: SpectralUnit) -> [String: JSONValue] {
        guard from != unit else { return values }
        // One with no place in `unit` stays as typed, for the form; `refusals` stops its run.
        func converted(_ value: JSONValue) -> JSONValue {
            value.number.flatMap { SpectralUnit.convert($0, from: from, to: unit) }.map { .double($0) } ?? value
        }
        var converting = values
        for parameter in parameters {
            guard let value = converting[parameter.name] else { continue }
            switch parameter.kind {
            case .number(.spectral, _, _):
                converting[parameter.name] = converted(value)
            case .numbers(.spectral, _):
                if case .array(let items) = value { converting[parameter.name] = .array(items.map { converted($0) }) }
            case .ranges(.spectral, _):
                if case .array(let items) = value {
                    converting[parameter.name] = .array(items.map { item in
                        guard case .array(let ends) = item, ends.count == 2 else { return item }
                        let both = ends.map { converted($0) }
                        // Both or neither: a window is never half in each unit.
                        guard ends.allSatisfy({ $0.number.flatMap { SpectralUnit.convert($0, from: from, to: unit) } != nil }),
                              case .double(let a) = both[0], case .double(let b) = both[1] else { return item }
                        return .array([.double(Swift.min(a, b)), .double(Swift.max(a, b))])
                    })
                }
            default:
                break
            }
        }
        return converting
    }

    // MARK: - Area

    /// What it works on. The tool's name starts with the area's prefix.
    public enum Area: String, Sendable, Codable, CaseIterable {
        case spectrum, photometry, timeSeries, sed, cube

        public var prefix: String {
            switch self {
            case .spectrum: "spec_"
            case .photometry: "phot_"
            case .timeSeries: "ts_"
            case .sed: "sed_"
            case .cube: "cube_"
            }
        }
    }

    // MARK: - Engine

    /// Which engine runs it, with what that engine needs. One engine per
    /// analysis: a quick method and a full one are two analyses.
    public enum Engine: Sendable, Equatable {
        /// Swift in VerbinalKit, on this Mac, for everyone: a port of
        /// `basedOn` (e.g. `specutils.analysis.equivalent_width`), held to it
        /// by golden tests.
        case native(basedOn: String)
        /// A recipe of Verbinal's `verbinal_analysis` package on Remote
        /// Compute. `needs` names packages of its `requirements.json`, which
        /// alone says their minimum versions. `calls` is the recipe's
        /// function on arrays — the source's, then the parameters by name —
        /// which its code as Python calls (plan 55 2.9).
        case canfar(needs: [String], runs: Runs, calls: String)

        public var kind: Kind {
            switch self {
            case .native: .native
            case .canfar: .canfar
            }
        }

        /// The packages it needs on CANFAR; none on this Mac.
        public var needs: [String] {
            if case .canfar(let needs, _, _) = self { return needs }
            return []
        }
    }

    /// An engine's name, as runs record it and tools say it.
    public enum Kind: String, Sendable, Codable, CaseIterable {
        case native, canfar
    }

    /// Where a CANFAR recipe runs: on the person's compute session while
    /// they wait, as a headless job, or as a job above a number of inputs.
    public enum Runs: Sendable, Equatable {
        case session
        case job
        case either(jobAboveInputs: Int)
    }

    // MARK: - Inputs

    /// What a run is given besides its parameters.
    public struct Inputs: Sendable, Equatable {
        public let data: DataKind
        /// How many sources: `1...1` for one spectrum.
        public let count: ClosedRange<Int>
        /// Whether it takes a spectral band, `[from, to]`.
        public let band: Need
        /// Whether each source's time, position, observatory and frame go
        /// with it: a radial velocity needs them.
        public let observations: Bool
        /// Whether its function takes the axis in Å and the medium, as a
        /// redshift does; otherwise the spectrum's own unit will do.
        public let absoluteAxis: Bool
        /// Which of its choices puts spectra not yet in a frame in one, and
        /// by which option (plan 59 1.3): what the frame cautions read.
        public let correctsFrames: FrameChoice?
        /// The wavelengths it can find anything at, when a library bounds
        /// them (plan 65): a spectrum wholly outside is refused before it is sent.
        public let reach: Reach?
        /// The parameter that gives each point's σ when the file has none
        /// (plan 66: moments' `rms`): set, a missing error column is not said.
        public let errorsParameter: String?

        public init(_ data: DataKind, count: ClosedRange<Int> = 1...1, band: Need = .none, observations: Bool = false,
                    absoluteAxis: Bool = false, correctsFrames: FrameChoice? = nil, reach: Reach? = nil,
                    errorsParameter: String? = nil) {
            self.data = data
            self.count = count
            self.band = band
            self.observations = observations
            self.absoluteAxis = absoluteAxis
            self.correctsFrames = correctsFrames
            self.reach = reach
            self.errorsParameter = errorsParameter
        }

        public static let oneSpectrum = Inputs(.spectrum)
    }

    /// What a library-bound analysis can reach: the library's wavelengths at
    /// rest, in vacuum, stretched by the redshifts it tries — from `leastZ`
    /// to the value of its parameter `zmax`. Only what can never be compared
    /// is refused; whether enough is shared stays the recipe's to say.
    public struct Reach: Sendable, Equatable {
        /// At rest, vacuum metres.
        public let rest: ClosedRange<Double>
        public let leastZ: Double
        /// The parameter that says the largest redshift tried.
        public let zmax: String

        public init(rest: ClosedRange<Double>, leastZ: Double, zmax: String) {
            self.rest = rest
            self.leastZ = leastZ
            self.zmax = zmax
        }

        /// What it reaches, observed, in metres, up to redshift `z`.
        public func observed(upTo z: Double) -> ClosedRange<Double> {
            (rest.lowerBound * (1 + leastZ))...(rest.upperBound * (1 + max(z, leastZ)))
        }
    }

    /// The parameter, and its option, by which an analysis corrects each
    /// spectrum not in a frame; its other options leave them as observed.
    public struct FrameChoice: Sendable, Equatable {
        public let parameter: String
        public let corrects: String
        public init(parameter: String, corrects: String) {
            self.parameter = parameter
            self.corrects = corrects
        }
    }

    /// What a source is: the kit's `SourceKind`, a viewer's word the analyses take (plan 69).
    public typealias DataKind = SourceKind

    public enum Need: String, Sendable, Codable {
        case none, optional, required
    }

    // MARK: - Outputs

    /// What a run gives back, named as the result envelope names it.
    public struct Output: Sendable, Equatable {
        public let name: String
        public let title: String
        public let kind: OutputKind
        /// One per component, `<name>_1`, `<name>_2`…, rather than one.
        public let perComponent: Bool
        /// Given only in some runs (e.g. when the spectrum has errors).
        public let optional: Bool
        /// It is itself a σ — the errors' own, the scatter between stretches —
        /// and is said as a σ is: at two figures.
        public let isUncertainty: Bool
        /// It is a width on the spectral axis — a FWHM — not a place on it.
        public let isWidth: Bool
        /// It comes with a σ. Not so a channel's place, a stretch's ends, or
        /// an rms, which the tools had said were "± σ" (QA 79, 79-P-4).
        public let hasSigma: Bool
        /// The spectra a product's table holds, the one the run was for
        /// first: what opens it in Spec Viewer (plan 66 piece 0). None for a
        /// table of values.
        public let spectra: [ProductSpectrum]

        public init(_ name: String, _ title: String, _ kind: OutputKind,
                    perComponent: Bool = false, optional: Bool = false, uncertainty: Bool = false, width: Bool = false,
                    sigma: Bool = true, spectra: [ProductSpectrum] = []) {
            self.name = name
            self.title = title
            self.kind = kind
            self.perComponent = perComponent
            self.optional = optional
            self.isUncertainty = uncertainty
            self.isWidth = width
            self.hasSigma = sigma && !uncertainty
            self.spectra = spectra
        }

        /// An interval of the axis — a width or a σ — which a velocity axis
        /// gives as a velocity width at its place, not as a velocity (plan 65).
        public var isInterval: Bool { isWidth || isUncertainty }

        /// The envelope keys it may be given under.
        public var keys: (first: String, pattern: String) {
            perComponent ? ("\(name)_1", "\(name)_<n>") : (name, name)
        }
    }

    /// A spectrum a product's table holds, by its columns.
    public struct ProductSpectrum: Sendable, Equatable {
        /// What the person reads: "Normalized"; "Epoch" for numbered ones, "Epoch 1".
        public let name: String
        /// Its flux column — or, numbered, the start of each one's: `epoch_` for `epoch_1`, `epoch_2`…
        public let column: String
        public let uncertainty: String?
        /// Its flux's unit when the column has none: "normalized".
        public let unit: String?
        public let numbered: Bool

        public init(_ name: String, column: String, uncertainty: String? = nil, unit: String? = nil, numbered: Bool = false) {
            self.name = name
            self.column = column
            self.uncertainty = uncertainty
            self.unit = unit
            self.numbered = numbered
        }
    }

    public enum OutputKind: Sendable, Equatable {
        /// A number with its σ and unit.
        case value(ValueUnit)
        /// A result in words.
        case text
        /// x and y, binned when long.
        case series
        /// A file written into the project's `products/`.
        case product(fileExtension: String)
    }

    /// A value's unit, said in terms of the input: the run gives the actual
    /// unit with the value.
    public enum ValueUnit: String, Sendable, Codable {
        case none, spectral, flux, lineFlux, velocity, redshift

        public var description: String {
            switch self {
            case .none: "no unit"
            case .spectral: "the spectrum's spectral unit"
            case .flux: "the spectrum's flux unit"
            case .lineFlux: "its flux unit times its spectral unit"
            case .velocity: "km/s"
            case .redshift: "no unit (z)"
            }
        }

        /// Whether the envelope must say a unit with the value.
        public var hasUnit: Bool { self != .none && self != .redshift }
    }
}
