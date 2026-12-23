// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the person says of a source that its file does not say, or says
/// otherwise (plan 59 M4): whether its wavelengths are in air or vacuum,
/// its spectral unit when the reader guessed it, whether its axis is
/// already in a frame, and a photometry table's magnitude system. Each is
/// nil until said. Kept with the project, sent with every run, and part of
/// a run's cache key, so a run on what the person said is never mistaken
/// for one on what the file said.
public struct SourceFacts: Codable, Sendable, Equatable, Hashable {
    /// Air or vacuum; never `.unknown`, which is what not saying is.
    public var medium: Spectrum1D.Medium? {
        didSet { if medium == .unknown { medium = nil } }
    }
    /// The spectral unit's stable id (`SpectralUnit.id`): the axis's numbers
    /// are in it, whatever the reader took.
    public var spectralUnit: String?
    public var frame: Frame?
    public var magnitudes: MagnitudeSystem?

    public init(medium: Spectrum1D.Medium? = nil, spectralUnit: String? = nil, frame: Frame? = nil,
                magnitudes: MagnitudeSystem? = nil) {
        self.medium = medium == .unknown ? nil : medium
        self.spectralUnit = spectralUnit
        self.frame = frame
        self.magnitudes = magnitudes
    }

    public init(from decoder: Decoder) throws {
        let kept = try decoder.container(keyedBy: CodingKeys.self)
        self.init(medium: try kept.decodeIfPresent(Spectrum1D.Medium.self, forKey: .medium),
                  spectralUnit: try kept.decodeIfPresent(String.self, forKey: .spectralUnit),
                  frame: try kept.decodeIfPresent(Frame.self, forKey: .frame),
                  magnitudes: try kept.decodeIfPresent(MagnitudeSystem.self, forKey: .magnitudes))
    }

    /// Whether the axis is already corrected to a frame: as observed (not
    /// corrected), or heliocentric or barycentric — a radial velocity is then
    /// never corrected again.
    public enum Frame: String, Codable, Sendable, CaseIterable {
        case observed, heliocentric, barycentric
    }

    /// A photometry table's magnitudes. Only AB is taken: Vega's zero points
    /// are per band, and would have to be guessed (plan 59 A3).
    public enum MagnitudeSystem: String, Codable, Sendable, CaseIterable {
        case ab = "AB"
    }

    public var isEmpty: Bool { medium == nil && spectralUnit == nil && frame == nil && magnitudes == nil }

    /// The value said of `name`, as a machine text; nil when none is said.
    public func value(of name: Name) -> String? {
        switch name {
        case .medium: medium?.rawValue
        case .spectralUnit: spectralUnit
        case .frame: frame?.rawValue
        case .magnitudes: magnitudes?.rawValue
        }
    }

    /// Who said each fact once `old` became `new`, said by `by`: a fact that
    /// changed is `by`'s, one given back to the file is no one's, and the
    /// rest are as `authors` had them — an assistant is the author of what it
    /// says (the person, 2026-11-12).
    public static func authors(_ authors: [Name: MadeBy], from old: SourceFacts, to new: SourceFacts,
                               by: MadeBy) -> [Name: MadeBy] {
        var made: [Name: MadeBy] = [:]
        for name in Name.allCases {
            guard let value = new.value(of: name) else { continue }
            made[name] = value == old.value(of: name) ? (authors[name] ?? by) : by
        }
        return made
    }

    /// These, with what `other` says laid over them.
    public func merging(_ other: SourceFacts) -> SourceFacts {
        SourceFacts(medium: other.medium ?? medium, spectralUnit: other.spectralUnit ?? spectralUnit,
                    frame: other.frame ?? frame, magnitudes: other.magnitudes ?? magnitudes)
    }

    // MARK: - Whose each fact is

    /// The facts a source has, by name, as the Source pane and the tools
    /// list them: what each one is and whose it is.
    public enum Name: String, Codable, Sendable, CaseIterable {
        case medium, spectralUnit, frame, magnitudes
    }

    /// Where a fact came from.
    public enum Origin: String, Codable, Sendable {
        /// The file says it.
        case read
        /// The file does not say it, and the reader took it.
        case taken
        /// The person said it; the file did not.
        case said
        /// The person said it, and the file says otherwise.
        case overridden
    }

    /// One fact as shown: its value as a machine text (`air`, `nm`,
    /// `heliocentric`, `AB`, or `unknown`), whose it is, and why the reader
    /// took it when it did.
    public struct Shown: Sendable, Equatable, Codable {
        public let name: Name
        public let value: String
        public let origin: Origin
        public let why: String?
        /// Who said it, when it was said: the person or an assistant.
        public let by: MadeBy?

        public init(name: Name, value: String, origin: Origin, why: String? = nil, by: MadeBy? = nil) {
            self.name = name
            self.value = value
            self.origin = origin
            self.why = why
            self.by = by
        }
    }

    /// Each fact of a spectrum, as read and as said: its medium, its spectral
    /// unit when guessed or said, and the frame of its axis. A fact said over
    /// one the file says is `overridden`; over one taken, `said`.
    public static func shown(_ asRead: Spectrum1D, said: SourceFacts, by: [Name: MadeBy] = [:]) -> [Shown] {
        let taken = asRead.provenance.taken
        func shown(_ name: Name, file: String?, said: String?) -> Shown {
            // The file says it when it has a value the reader did not take.
            let fileSays = file != nil && taken[name] == nil
            if let said {
                return Shown(name: name, value: said, origin: fileSays ? .overridden : .said, by: by[name] ?? .person)
            }
            return Shown(name: name, value: file ?? "unknown", origin: fileSays ? .read : .taken, why: taken[name])
        }
        let medium = asRead.medium == .unknown ? nil : asRead.medium.rawValue
        var facts = [shown(.medium, file: medium, said: said.medium?.rawValue)]
        if asRead.provenance.guessedSpectralUnit || said.spectralUnit != nil {
            facts.append(shown(.spectralUnit, file: asRead.spectralUnit.id, said: said.spectralUnit))
        }
        // A file's frame may be one a person cannot say (LSRK): it is shown as the file names it.
        let frame = asRead.observation.frameCorrection?.frame
        let frameShown = shown(.frame, file: frame, said: said.frame?.rawValue)
        // A file that names no frame is taken to be as observed.
        facts.append(frame == nil && said.frame == nil
                     ? Shown(name: .frame, value: Frame.observed.rawValue, origin: .taken, why: taken[.frame]) : frameShown)
        return facts
    }

    // MARK: - Parsing what a tool or the project says

    /// What a tool says of one fact: a value, or `file` — the file's again.
    public enum Change: Equatable, Sendable {
        case set(String)
        case file
    }

    /// Why a fact a tool gave cannot be taken.
    public enum Problem: Error, Equatable, Sendable {
        case notAValue(Name, [String])

        public var english: String {
            switch self {
            case .notAValue(let name, let values): "\(name.rawValue) is one of \(values.joined(separator: ", ")), or \"file\""
            }
        }
    }

    /// These facts with `changes` applied: a value said, or `file`, which
    /// gives the file's back. A value that is none of the fact's is refused.
    public func changing(_ changes: [Name: Change]) throws(Problem) -> SourceFacts {
        var made = self
        for (name, change) in changes.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            switch (name, change) {
            case (.medium, .file): made.medium = nil
            case (.spectralUnit, .file): made.spectralUnit = nil
            case (.frame, .file): made.frame = nil
            case (.magnitudes, .file): made.magnitudes = nil
            case (.medium, .set(let text)):
                guard let medium = Spectrum1D.Medium(rawValue: text.lowercased()), medium != .unknown else {
                    throw .notAValue(.medium, ["air", "vacuum"])
                }
                made.medium = medium
            case (.spectralUnit, .set(let text)):
                guard let unit = SpectralUnit.kept(text) else {
                    throw .notAValue(.spectralUnit, SpectralUnit.all.map(\.id))
                }
                made.spectralUnit = unit.id
            case (.frame, .set(let text)):
                guard let frame = Frame(rawValue: text.lowercased()) else { throw .notAValue(.frame, Frame.allCases.map(\.rawValue)) }
                made.frame = frame
            case (.magnitudes, .set(let text)):
                guard let system = MagnitudeSystem(rawValue: text.uppercased()) else {
                    throw .notAValue(.magnitudes, MagnitudeSystem.allCases.map(\.rawValue))
                }
                made.magnitudes = system
            }
        }
        return made
    }
}

extension Spectrum1D {
    /// This spectrum with what the person said laid over what was read
    /// (plan 59 M4): its medium, its axis's unit — the same numbers, in the
    /// unit said, never converted — and the frame its axis is in. What a
    /// fact said replaces is no longer listed among the assumptions.
    public func saying(_ facts: SourceFacts) -> Spectrum1D {
        guard !facts.isEmpty else { return self }
        var observation = observation
        if let frame = facts.frame {
            switch frame {
            case .observed:
                observation.frameCorrection = nil
            case .heliocentric, .barycentric:
                let known = observation.frameCorrection.flatMap { $0.frame == frame.rawValue ? $0.velocity : nil }
                observation.frameCorrection = FrameCorrection(frame: frame.rawValue, velocity: known)
            }
        }
        let saidUnit = facts.spectralUnit.flatMap(SpectralUnit.unit(withID:))
        // What the person said is no longer taken: neither among the
        // assumptions, nor the facts the reader took.
        var said: Set<SourceFacts.Name> = []
        // A unit that cannot be read back was not applied: the guess stands.
        if saidUnit != nil { said.insert(.spectralUnit) }
        if facts.medium != nil { said.insert(.medium) }
        if facts.frame != nil { said.insert(.frame) }
        let replaced = Set(said.compactMap { provenance.taken[$0] })
        let made = Provenance(reader: provenance.reader, hdu: provenance.hdu, detail: provenance.detail,
                              assumptions: provenance.assumptions.filter { !replaced.contains($0) },
                              taken: provenance.taken.filter { !said.contains($0.key) })
        return Spectrum1D(spectralUnit: saidUnit ?? spectralUnit, fluxUnit: fluxUnit, fluxUnitText: fluxUnitText,
                          medium: facts.medium ?? medium, segments: segments, observation: observation,
                          provenance: made) ?? self
    }
}
