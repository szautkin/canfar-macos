// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What of a spectrum is exported (plan 55 tier 1.4), as in the FITS and
/// Cube viewers' Export: all of it, the view on screen, the band selected,
/// the stretch around a mark, or — for the tools — a stretch given.
enum SpecExportRegion: Hashable, Sendable {
    case whole
    case view
    case band
    case mark(String)
    /// In the unit shown.
    case range(ClosedRange<Double>)
}

/// Why a region cannot be exported.
struct SpecExportProblem: Error, Equatable {
    let message: String
}

/// The figure or the table of a region, as the sheet and `export_spectrum`
/// make them: one place that says what a region is and what is written.
enum SpecExport {
    /// Around a line: ±0.5 % of its wavelength — ±1,500 km/s, a line's
    /// wings and its neighbours' — and around a band, its width again on
    /// each side.
    static let lineWindow = 0.005

    /// What an export starts on, in the sheet and for `export_spectrum`: what
    /// the plot shows — the view while zoomed in, else all of it. The person,
    /// 2026-11-18: it began on the band, or on the mark picked out, and a
    /// figure was not what they were looking at.
    @MainActor
    static func shown(_ model: SpecViewerModel) -> SpecExportRegion {
        model.display.xRange == nil ? .whole : .view
    }

    /// The stretch of the axis `region` is, in the unit shown; nil: all of it.
    @MainActor
    static func range(_ region: SpecExportRegion, model: SpecViewerModel, marks: [Mark]) throws(SpecExportProblem) -> ClosedRange<Double>? {
        switch region {
        case .whole:
            return nil
        case .view:
            return model.display.xRange
        case .band:
            guard let band = model.display.band else { throw SpecExportProblem(message: String(localized: "No band is selected")) }
            return band
        case .mark(let id):
            guard let mark = marks.first(where: { $0.id == id }), let unit = model.shownSpectralUnit else {
                throw SpecExportProblem(message: String(localized: "No mark “\(id)” on this spectrum"))
            }
            guard let around = around(mark, in: unit) else {
                throw SpecExportProblem(message: String(localized: "The stretch around mark “\(id)” cannot be shown in \(unit.label)"))
            }
            return around
        case .range(let range):
            guard range.upperBound > range.lowerBound else { throw SpecExportProblem(message: String(localized: "The stretch has no width")) }
            return range
        }
    }

    /// What `region` is, as a figure's legend says it.
    static func said(_ region: SpecExportRegion, marks: [Mark]) -> String {
        switch region {
        case .whole: String(localized: "Whole spectrum")
        case .view: String(localized: "View on screen")
        case .band: String(localized: "Selected band")
        case .mark(let id): String(localized: "Around \(marks.first { $0.id == id }.map(MarkSummary.title) ?? id)")
        case .range: String(localized: "A stretch chosen")
        }
    }

    /// The stretch around `mark`, in `unit`.
    static func around(_ mark: Mark, in unit: SpectralUnit) -> ClosedRange<Double>? {
        let x = mark.anchor.x
        let half = mark.kind == .band ? (mark.extent?.halfWidth ?? 0) * 3 : x * lineWindow
        // A wide band's window would reach zero, which is no wavelength.
        guard let a = unit.value(fromMetres: max(x - half, x * 0.1)), let b = unit.value(fromMetres: x + half), a != b else { return nil }
        return min(a, b)...max(a, b)
    }

    /// An end of a stretch, as a file's name and the sheet write it.
    static let stretchNumber = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)).grouping(.never)

    /// A file's name: the object, then the stretch when it is one.
    static func baseName(_ source: SpecSource, range: ClosedRange<Double>?, unit: SpectralUnit) -> String {
        let stem = source.spectrum?.observation.object ?? source.url.deletingPathExtension().lastPathComponent
        let safe = stem.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }
        guard let range else { return String(safe) }
        let f = stretchNumber
        // The unit's letters only: "km / s" held a slash a path takes for a folder (plan 65).
        let unitPart = unit.machine.filter { $0.isLetter || $0.isNumber }
        return "\(String(safe))_\(range.lowerBound.formatted(f))-\(range.upperBound.formatted(f))\(unitPart)"
    }

    /// What an ECSV says of where its spectrum came from.
    @MainActor
    static func meta(_ source: SpecSource, spectrum: Spectrum1D, range: ClosedRange<Double>?) -> [(String, String)] {
        let o = spectrum.observation
        var meta: [(String, String)] = []
        if let object = o.object { meta.append(("object", object)) }
        if let telescope = o.telescope { meta.append(("telescope", telescope)) }
        if let instrument = o.instrument { meta.append(("instrument", instrument)) }
        if let date = o.dateObs { meta.append(("date_obs", date)) }
        if let r = SpecWords.resolvingPower(o.resolvingPower) { meta.append(("resolving_power", "\(r)")) }
        meta.append(("source_file", source.url.lastPathComponent))
        meta.append(("source", source.identity))
        meta += ObservationSource.of(source.url, program: o.program)?.meta ?? []
        meta.append(("spectrum", source.choice?.name ?? ""))
        meta.append(("wavelengths", spectrum.medium.rawValue))
        if let frame = o.frameCorrection {
            meta.append(("already_corrected", frame.said()))
            // As a table is read back, whatever the language it was written in (plan 65): the
            // keys an analysis's input carries.
            meta.append(("frame", frame.frame))
            if let velocity = frame.velocity { meta.append(("frame_velocity", String(velocity))) }
        }
        if let range {
            meta.append(("stretch", "\(range.lowerBound)-\(range.upperBound) \(spectrum.spectralUnit.machine)"))
        }
        if !spectrum.provenance.assumptions.isEmpty { meta.append(("assumptions", spectrum.provenance.assumptions.joined(separator: "; "))) }
        meta.append(("written_by", "Verbinal Spec Viewer"))
        return meta
    }

    /// The table of `region` of the selected source: in the units shown, or
    /// the file's own (`asFile`).
    @MainActor
    static func table(_ region: SpecExportRegion, model: SpecViewerModel, marks: [Mark], format: SpectrumTable.Format,
                      asFile: Bool) throws(SpecExportProblem) -> (text: String, name: String, points: Int) {
        let work = try tableWork(region, model: model, marks: marks, format: format, asFile: asFile)
        return (work.text(nil), work.name, work.points)
    }

    /// `table` with its text still to be made, which may be made off the main actor.
    @MainActor
    static func tableWork(_ region: SpecExportRegion, model: SpecViewerModel, marks: [Mark], format: SpectrumTable.Format,
                          asFile: Bool) throws(SpecExportProblem) -> (text: @Sendable (_ maxRows: Int?) -> String, name: String, points: Int) {
        guard let source = model.selected, let own = source.spectrum, let shownUnit = model.shownSpectralUnit else {
            throw SpecExportProblem(message: String(localized: "No spectrum is selected"))
        }
        let shownRange = try range(region, model: model, marks: marks)
        var spectrum = own
        if !asFile {
            guard let flux = model.shownFluxUnit, let converted = own.converted(spectral: shownUnit, flux: flux) else {
                throw SpecExportProblem(message: String(localized: "This spectrum cannot be written in the units shown: write it as the file"))
            }
            spectrum = converted
        }
        var written = shownRange
        if asFile, let shownRange {
            // Not converted, it must not read as no stretch: that is all of it.
            guard let own = SpectralUnit.convert(shownRange, from: shownUnit, to: own.spectralUnit) else {
                throw SpecExportProblem(message: String(localized: "This stretch cannot be written in the file's units: write it in the units shown"))
            }
            written = own
        }
        let points = SpectrumTable.count(spectrum, over: written)
        guard points > 0 else { throw SpecExportProblem(message: String(localized: "No point of the spectrum is in that stretch")) }
        let header = meta(source, spectrum: spectrum, range: written)
        let text: @Sendable (Int?) -> String = { [spectrum, written] rows in
            SpectrumTable.text(spectrum, over: written, format: format, meta: header, maxRows: rows)
        }
        return (text, baseName(source, range: written, unit: spectrum.spectralUnit), points)
    }
}

/// What `export_spectrum` asks for: a figure or a table of a region of the
/// selected source. Style left out is what the person last chose.
struct SpecExportRequest: Codable, Sendable, Equatable {
    enum What: String, Codable, Sendable { case figure, data }
    var what: What = .figure
    /// view (what the plot shows), whole, band, mark or range.
    var region = "view"
    var mark: String?
    var range: [Double]?
    /// png or pdf for a figure; csv or ecsv for data.
    var format: String?
    var scale: Double = 2
    /// Data in the file's own units, not the ones shown.
    var asFile = false
    var marks: Bool?
    var dark: Bool?
    var annotate: Bool?

    /// The region it names, or why it names none.
    func exportRegion() throws(SpecExportProblem) -> SpecExportRegion {
        switch region {
        case "whole": return .whole
        case "view": return .view
        case "band": return .band
        case "mark":
            guard let mark else { throw SpecExportProblem(message: "region \"mark\" needs `mark`, a mark's id") }
            return .mark(mark)
        case "range":
            guard let range, range.count == 2, range.allSatisfy(\.isFinite), range[0] < range[1] else {
                throw SpecExportProblem(message: "region \"range\" needs `range` [low, high] in the unit shown")
            }
            return .range(range[0]...range[1])
        default:
            throw SpecExportProblem(message: "region is whole, view, band, mark or range")
        }
    }
}
