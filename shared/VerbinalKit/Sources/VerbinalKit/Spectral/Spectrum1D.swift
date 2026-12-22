// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A one-dimensional spectrum as Spec Viewer and its analyses see it,
/// whatever file it came from (plan 55 tier 0.3): its spectral axis and
/// flux with their units, its uncertainty when it has one, what else
/// travels along the axis (Stokes V, a mask, NET counts), what is known
/// of the observation, and how it was read — with every assumption said.
///
/// What is derived from a spectrum travels with it, as in grex's "one row,
/// one spectrum" (HTF7EV).
public struct Spectrum1D: Sendable, Equatable {
    /// A stretch of the spectrum in ascending spectral order: an echelle
    /// order, or the whole spectrum.
    public struct Segment: Sendable, Equatable {
        /// Ascending, finite and positive, in the spectrum's `spectralUnit`.
        public let spectral: [Double]
        /// In the spectrum's `fluxUnit`; NaN where the file has no value (a gap, not a zero).
        public let flux: [Double]
        /// 1σ, in the flux's unit; NaN where unknown.
        public let uncertainty: [Double]?
        /// Other values along the same axis, by name.
        public let extra: [String: [Double]]
        public let label: String?

        public var count: Int { spectral.count }

        /// The points with a place on the spectrum, in ascending order; nil
        /// when none has. Flux and the rest must be as long as `spectral`.
        /// `anyValue`: a velocity axis's (plan 64), where a place below zero is a place.
        public static func make(spectral: [Double], flux: [Double], uncertainty: [Double]? = nil,
                                extra: [String: [Double]] = [:], label: String? = nil, anyValue: Bool = false) -> Segment? {
            let n = spectral.count
            guard n > 0, flux.count == n, uncertainty?.count ?? n == n, extra.values.allSatisfy({ $0.count == n }) else {
                return nil
            }
            let kept = spectral.indices.filter { spectral[$0].isFinite && (anyValue || spectral[$0] > 0) }
            guard !kept.isEmpty else { return nil }
            let ascending = zip(kept, kept.dropFirst()).allSatisfy { spectral[$0] <= spectral[$1] }
            if ascending && kept.count == n {
                return Segment(spectral: spectral, flux: flux, uncertainty: uncertainty, extra: extra, label: label)
            }
            let order = ascending ? kept : kept.sorted { spectral[$0] < spectral[$1] }
            func pick(_ values: [Double]) -> [Double] { order.map { values[$0] } }
            return Segment(spectral: pick(spectral), flux: pick(flux), uncertainty: uncertainty.map(pick),
                           extra: extra.mapValues(pick), label: label)
        }
    }

    /// Whether the wavelengths are in air or in vacuum.
    public enum Medium: String, Sendable, Codable, Equatable { case vacuum, air, unknown }

    /// A velocity correction already applied to the axis: a heliocentric
    /// one in an ESPaDOnS (Upena) product. A radial velocity measured on it
    /// must not be corrected again.
    public struct FrameCorrection: Sendable, Equatable {
        public let frame: String
        /// m/s; nil when not known — a frame the person said, with no number.
        public let velocity: Double?
        public init(frame: String, velocity: Double?) { self.frame = frame; self.velocity = velocity }

        /// "heliocentric -24.324 km/s"; the frame alone when its velocity is not known.
        public func said(_ separator: String = " ") -> String {
            guard let velocity else { return frame }
            return "\(frame)\(separator)\((velocity / 1000).formatted(.number.precision(.fractionLength(3)))) km/s"
        }
    }

    /// What is known of the observation, from its header.
    public struct Observation: Sendable, Equatable {
        public var object: String?
        public var rightAscension: Double?
        public var declination: Double?
        public var dateObs: String?
        /// The program it was taken for (PROPOSID, PROGRAM, RUNID).
        public var program: String?
        public var mjd: Double?
        public var instrument: String?
        public var telescope: String?
        public var resolvingPower: Double?
        public var exposure: Double?
        /// The temperature scale a radio spectrum's K are on — "TA*", the
        /// corrected antenna temperature; "TMB", the main-beam one — as
        /// `TEMPSCAL` says (plan 61).
        public var temperatureScale: String?
        /// A velocity axis's reference, as the file says it (plan 64): the
        /// line's rest frequency (Hz, `RESTFRQ`) or rest wavelength (m,
        /// `RESTWAV`), the convention its observatory used (`DOPPLER`, or a
        /// velocity axis's own), the frame the source's velocity is quoted in
        /// (`SSYSSRC`), and the line (`MOLECULE` and `TRANSITI`).
        public var restFrequency: Double?
        public var restWavelength: Double?
        public var velocityConvention: VelocityConvention?
        public var sourceFrame: String?
        public var line: String?
        public var frameCorrection: FrameCorrection?
        /// Where it was observed: geodetic degrees, east positive, and
        /// metres, when the header says.
        public var siteLatitude: Double?
        public var siteLongitude: Double?
        public var siteElevation: Double?
        public init() {}

        /// Whether a barycentric correction can be had for it: already in a
        /// frame, or its time (to the second, not only the day), position and
        /// observatory are known — as the recipes' `frames` asks.
        public var canBeInAFrame: Bool {
            if frameCorrection != nil { return true }
            let timed = mjd != nil || (dateObs?.contains("T") ?? false)
            return timed && rightAscension != nil && declination != nil && siteLatitude != nil && siteLongitude != nil
        }

        /// What it is, as a table's meta: the object, where and by what it
        /// was observed, when and from where — what puts it in a frame (plan
        /// 68 T6) — the frame its axis is already in, a radio line's rest:
        /// what a run's input carries, so its product carries it too (plan 66
        /// piece 0), and what the text reader reads back. Only what is known.
        public var described: [(String, String)] {
            var pairs: [(String, String)] = []
            func add(_ key: String, _ value: String?) { if let value, !value.isEmpty { pairs.append((key, value)) } }
            func add(_ key: String, number value: Double?) { if let value, value.isFinite { pairs.append((key, "\(value)")) } }
            add("object", object)
            // Where it is on the sky: what an LSRK axis needs.
            add("ra", number: rightAscension)
            add("dec", number: declination)
            add("telescope", telescope)
            add("instrument", instrument)
            add("program", program)
            add("date_obs", dateObs)
            add("mjd", number: mjd)
            add("exposure", number: exposure)
            add("latitude", number: siteLatitude)
            add("longitude", number: siteLongitude)
            add("elevation", number: siteElevation)
            add("resolving_power", number: resolvingPower)
            add("temperature_scale", temperatureScale)
            add("rest_frequency", number: restFrequency)
            add("rest_wavelength", number: restWavelength)
            add("velocity_convention", velocityConvention?.rawValue)
            add("source_frame", sourceFrame)
            add("line", line)
            if let frameCorrection {
                add("frame", frameCorrection.frame)
                add("frame_velocity", number: frameCorrection.velocity)
            }
            return pairs
        }

        /// What an analysis is told of it, as a table's meta: when, where,
        /// and the frame its axis is already in. Only what is known.
        public var meta: [(String, String)] {
            let known = Dictionary(described, uniquingKeysWith: { first, _ in first })
            return ["mjd", "exposure", "ra", "dec", "latitude", "longitude", "elevation", "date_obs", "telescope",
                    "frame", "frame_velocity"].compactMap { key in known[key].map { (key, $0) } }
        }
    }

    /// A run's product (plan 66 piece 0): which analysis made it, in which
    /// run, from which sources — as its file's meta says.
    public struct RunProduct: Sendable, Equatable {
        /// The analysis's id: "spec_stack_epochs".
        public let analysis: String
        /// What the person reads: the analysis's title, else its id.
        public let title: String
        public let run: String
        /// The sources' names, as the run had them.
        public let sources: [String]
        public init(analysis: String, title: String, run: String, sources: [String]) {
            self.analysis = analysis
            self.title = title
            self.run = run
            self.sources = sources
        }
    }

    /// How it was read, so a result can say where its numbers came from.
    public struct Provenance: Sendable, Equatable {
        /// The reader: "FITS table", "Image of rows", "1D image WCS", "Text".
        public let reader: String
        public let hdu: Int?
        /// What was read: "FLUX against WAVELENGTH, σ from ERROR".
        public let detail: String
        /// What was not in the file and was taken: "nm — ESPaDOnS (Upena) writes nm".
        public let assumptions: [String]
        /// The facts the file did not say and the reader took, each with why —
        /// each also among the assumptions (plan 59 M4): what the person may say otherwise.
        public let taken: [SourceFacts.Name: String]
        /// The run that made it, when it is a run's product (plan 66 piece 0).
        public var run: RunProduct?
        public init(reader: String, hdu: Int?, detail: String, assumptions: [String] = [],
                    taken: [SourceFacts.Name: String] = [:], run: RunProduct? = nil) {
            self.reader = reader
            self.hdu = hdu
            self.detail = detail
            self.assumptions = assumptions
            self.taken = taken
            self.run = run
        }

        /// The file named no spectral unit: the one it is in was guessed.
        public var guessedSpectralUnit: Bool { taken[.spectralUnit] != nil }
    }

    public let spectralUnit: SpectralUnit
    public let fluxUnit: FluxUnit
    /// The flux unit as the file wrote it, when it wrote one.
    public let fluxUnitText: String?
    public let medium: Medium
    public let segments: [Segment]
    public let observation: Observation
    public let provenance: Provenance

    public init?(spectralUnit: SpectralUnit, fluxUnit: FluxUnit, fluxUnitText: String? = nil, medium: Medium = .unknown,
                 segments: [Segment], observation: Observation = Observation(), provenance: Provenance) {
        guard !segments.isEmpty else { return nil }
        self.spectralUnit = spectralUnit
        self.fluxUnit = fluxUnit
        self.fluxUnitText = fluxUnitText
        self.medium = medium
        self.segments = segments
        self.observation = observation
        self.provenance = provenance
    }

    // MARK: - What it holds

    public var pointCount: Int { segments.reduce(0) { $0 + $1.count } }
    public var hasUncertainty: Bool { segments.contains { $0.uncertainty != nil } }

    /// Lowest and highest spectral values.
    public var spectralRange: ClosedRange<Double>? {
        let lows = segments.compactMap(\.spectral.first), highs = segments.compactMap(\.spectral.last)
        guard let low = lows.min(), let high = highs.max() else { return nil }
        return low...high
    }

    /// Lowest and highest finite flux.
    public var fluxRange: ClosedRange<Double>? {
        var low = Double.infinity, high = -Double.infinity
        for segment in segments {
            for value in segment.flux where value.isFinite {
                low = min(low, value)
                high = max(high, value)
            }
        }
        return low <= high ? low...high : nil
    }

    // MARK: - Shown in other units

    /// The same spectrum in other units — a display change only, never of
    /// the data. Each segment stays in ascending order (a frequency axis
    /// runs the other way). Nil when the flux does not convert (a relative
    /// flux to Jy), or a value has no place in the new units.
    public func converted(spectral newSpectral: SpectralUnit, flux newFlux: FluxUnit) -> Spectrum1D? {
        guard fluxUnit.converts(to: newFlux) else { return nil }
        if newSpectral == spectralUnit && newFlux == fluxUnit { return self }
        var converted: [Segment] = []
        for segment in segments {
            var spectral: [Double] = [], flux: [Double] = [], sigma: [Double]? = segment.uncertainty == nil ? nil : []
            spectral.reserveCapacity(segment.count)
            flux.reserveCapacity(segment.count)
            sigma?.reserveCapacity(segment.count)
            for i in 0..<segment.count {
                guard let metres = spectralUnit.metres(segment.spectral[i]),
                      let value = newSpectral == spectralUnit ? segment.spectral[i]
                        : newSpectral.value(fromMetres: metres) else { return nil }
                spectral.append(value)
                let f = segment.flux[i]
                let newF = f.isFinite ? FluxUnit.convert(f, from: fluxUnit, to: newFlux, atWavelength: metres) ?? .nan : .nan
                flux.append(newF)
                if let error = segment.uncertainty?[i] {
                    sigma?.append(FluxUnit.convertUncertainty(error, of: f, from: fluxUnit, to: newFlux,
                                                              atWavelength: metres) ?? .nan)
                }
            }
            guard let made = Segment.make(spectral: spectral, flux: flux, uncertainty: sigma, extra: segment.extra,
                                          label: segment.label, anyValue: newSpectral.dimension == .velocity) else { return nil }
            converted.append(made)
        }
        // The file's own word for the flux's unit stays while the flux does.
        return Spectrum1D(spectralUnit: newSpectral, fluxUnit: newFlux,
                          fluxUnitText: newFlux == fluxUnit ? fluxUnitText : nil, medium: medium,
                          segments: converted, observation: observation, provenance: provenance)
    }
}
