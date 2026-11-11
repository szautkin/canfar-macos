// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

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

    public init(id: String, version: String, title: String, summary: String, method: String,
                area: Area, engine: Engine, inputs: Inputs, parameters: [AnalysisParameter] = [],
                outputs: [Output], usualSeconds: ClosedRange<Int>) {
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
    }

    /// The parameter named `name`.
    public func parameter(_ name: String) -> AnalysisParameter? {
        parameters.first { $0.name == name }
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

        public init(_ data: DataKind, count: ClosedRange<Int> = 1...1, band: Need = .none, observations: Bool = false,
                    absoluteAxis: Bool = false) {
            self.data = data
            self.count = count
            self.band = band
            self.observations = observations
            self.absoluteAxis = absoluteAxis
        }

        public static let oneSpectrum = Inputs(.spectrum)
    }

    /// What a source is (plan 55 2.10): Spec Viewer's three kinds.
    public enum DataKind: String, Sendable, Codable, CaseIterable {
        /// A spectrum, as the viewer reads it.
        case spectrum
        /// An image: a FITS file with its header and WCS.
        case image
        /// A table of flux points, an SED's: band, wavelength or frequency,
        /// flux density, σ.
        case photometry

        /// What one is called, and several, in a sentence.
        public var said: (one: String, several: String) {
            switch self {
            case .spectrum: ("spectrum", "spectra")
            case .image: ("image", "images")
            case .photometry: ("photometry table", "photometry tables")
            }
        }
    }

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

        public init(_ name: String, _ title: String, _ kind: OutputKind,
                    perComponent: Bool = false, optional: Bool = false) {
            self.name = name
            self.title = title
            self.kind = kind
            self.perComponent = perComponent
            self.optional = optional
        }

        /// The envelope keys it may be given under.
        public var keys: (first: String, pattern: String) {
            perComponent ? ("\(name)_1", "\(name)_<n>") : (name, name)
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
