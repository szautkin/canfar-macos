// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// The spectrum a FITS table holds: its wavelength and flux columns, and
/// its error when it has one, found by name. A column of arrays gives one
/// segment per row — an echelle order, as in an HST `_x1d` — a column of
/// numbers one segment of all the rows (a JWST `x1d`, an SDSS coadd).
///
/// An `_x1d` opened as an image was a blank 38946×1 picture of its row's
/// bytes (QA N1).
public struct FITSSpectrum: Sendable, Equatable {
    public struct Segment: Sendable, Equatable {
        public let wavelength: [Double]
        public let flux: [Double]
        public let error: [Double]?
    }

    public let wavelengthColumn: String
    public let wavelengthUnit: String?
    public let fluxColumn: String
    public let fluxUnit: String?
    public let errorColumn: String?
    public let segments: [Segment]

    public var pointCount: Int { segments.reduce(0) { $0 + $1.wavelength.count } }

    public var wavelengthRange: ClosedRange<Double>? { range(\.wavelength) }
    public var fluxRange: ClosedRange<Double>? { range(\.flux) }

    /// How large the error is, when the spectrum has one: the median of
    /// |error ÷ flux|, and the median error as a fraction of the flux's
    /// range — how tall a plot's error band is. A high-S/N spectrum's band
    /// can be thinner than its line, and was taken for missing (plan 21 D4).
    public var errorSize: (ofFlux: Double, ofRange: Double)? {
        var relative: [Double] = [], absolute: [Double] = []
        for segment in segments {
            guard let error = segment.error else { continue }
            for (flux, sigma) in zip(segment.flux, error) where sigma.isFinite && sigma >= 0 {
                absolute.append(sigma)
                if flux != 0 { relative.append(abs(sigma / flux)) }
            }
        }
        guard let range = fluxRange, range.upperBound > range.lowerBound,
              let ofFlux = Self.median(relative), let error = Self.median(absolute) else { return nil }
        return (ofFlux, error / (range.upperBound - range.lowerBound))
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    // MARK: - Finding it

    /// Names a spectrum's columns go by, most telling first.
    static let wavelengthNames = ["WAVELENGTH", "WAVE", "LAMBDA", "WAVELEN", "WAVE_VAC", "WAVE_AIR", "LOGLAM"]
    static let fluxNames = ["FLUX", "FLUX_DENSITY", "FLAM", "FNU", "SURF_BRIGHT", "NET"]
    static let errorNames = ["ERROR", "FLUX_ERROR", "FLUX_ERR", "ERR", "SIGMA", "IVAR"]

    /// The wavelength and flux columns of `table`, of one shape; nil when it
    /// has none — what a header says, before any row is read.
    public static func columns(of table: FITSBinaryTable) -> (wavelength: FITSBinaryTable.Column, flux: FITSBinaryTable.Column)? {
        guard let wave = numeric(wavelengthNames, in: table), let flux = numeric(fluxNames, in: table),
              wave.count == flux.count else { return nil }
        return (wave, flux)
    }

    /// The first numeric column of `table` by one of `names`, most telling first.
    static func numeric(_ names: [String], in table: FITSBinaryTable) -> FITSBinaryTable.Column? {
        names.lazy.compactMap { table.column(named: $0) }.first { $0.isNumeric }
    }

    /// The spectrum in `table`, whose rows `data` starts with; nil when it
    /// has no wavelength and flux columns of the same shape.
    public static func read(_ table: FITSBinaryTable, rows data: Data) -> FITSSpectrum? {
        guard let (waveColumn, fluxColumn) = columns(of: table),
              var waves = table.values(of: waveColumn, in: data),
              let fluxes = table.values(of: fluxColumn, in: data) else { return nil }
        var waveUnit = waveColumn.unit
        if waveColumn.name.uppercased() == "LOGLAM" {
            waves = waves.map { $0.map { pow(10, $0) } }
            waveUnit = "Angstrom"
        }
        let errorColumn = numeric(errorNames, in: table).flatMap { $0.count == fluxColumn.count ? $0 : nil }
        var errors = errorColumn.flatMap { table.values(of: $0, in: data) }
        if errorColumn?.name.uppercased() == "IVAR" {
            errors = errors?.map { $0.map { $0 > 0 ? 1 / $0.squareRoot() : .nan } }
        }

        // An array per row is a segment per row; a number per row, one of all.
        let rowsAsSegments = waveColumn.count > 1
        let rowWaves = rowsAsSegments ? waves : [waves.flatMap { $0 }]
        let rowFluxes = rowsAsSegments ? fluxes : [fluxes.flatMap { $0 }]
        let rowErrors = errors.map { rowsAsSegments ? $0 : [$0.flatMap { $0 }] }
        let segments = rowWaves.indices.compactMap { row in
            segment(rowWaves[row], rowFluxes[row], rowErrors?[row])
        }
        guard !segments.isEmpty else { return nil }
        return FITSSpectrum(wavelengthColumn: waveColumn.name, wavelengthUnit: waveUnit, fluxColumn: fluxColumn.name,
                            fluxUnit: fluxColumn.unit, errorColumn: errorColumn?.name, segments: segments)
    }

    /// The points with a real wavelength and flux, in wavelength order; nil when none.
    private static func segment(_ waves: [Double], _ fluxes: [Double], _ errors: [Double]?) -> Segment? {
        let kept = waves.indices.filter { waves[$0].isFinite && waves[$0] > 0 && fluxes[$0].isFinite }
            .sorted { waves[$0] < waves[$1] }
        guard !kept.isEmpty else { return nil }
        return Segment(wavelength: kept.map { waves[$0] }, flux: kept.map { fluxes[$0] },
                       error: errors.map { e in kept.map { e[$0] } })
    }

    // MARK: - Reading it

    public struct Point: Sendable, Equatable {
        public let wavelength: Double
        public let flux: Double
        public let error: Double?
    }

    /// At most `maxPoints` points, always (plan 61 T5), each the mean of its
    /// stretch of the spectrum, its error the mean's, √Σσ²/n (plan 59 S8):
    /// segment by segment while there is a point for each, else one list
    /// across them by place on the axis (`binsMerge`) — `BinLayout`. For a
    /// plot or an answer.
    public func binned(maxPoints: Int) -> [[Point]] {
        switch layout(maxPoints) {
        case .perSegment(let shares):
            return zip(segments, shares).map { segment, share in
                BinLayout.runs(0..<segment.wavelength.count, bins: share).map { run in Self.point(run.map { (segment, $0) }) }
            }
        case .merged(let count):
            let points = segments.flatMap { segment in segment.wavelength.indices.map { (segment, $0) } }
            guard let range = wavelengthRange else { return [] }
            var stretches = Array(repeating: [(Segment, Int)](), count: count)
            for point in points {
                let at = BinLayout.stretch(of: point.0.wavelength[point.1], low: range.lowerBound, high: range.upperBound, bins: count)
                stretches[at].append(point)
            }
            return [stretches.filter { !$0.isEmpty }.map(Self.point)]
        }
    }

    /// Whether `binned(maxPoints:)` bins across the segments: fewer points
    /// were asked for than there are segments.
    public func binsMerge(maxPoints: Int) -> Bool { layout(maxPoints).isMerged }

    private func layout(_ maxPoints: Int) -> BinLayout {
        BinLayout(counts: segments.map(\.wavelength.count), maxPoints: maxPoints)
    }

    /// The mean of these points, and its error from theirs.
    private static func point(_ points: [(Segment, Int)]) -> Point {
        let n = Double(points.count)
        let errors = points.compactMap { segment, index in segment.error?[index] }.filter(\.isFinite)
        return Point(wavelength: points.reduce(0) { $0 + $1.0.wavelength[$1.1] } / n,
                     flux: points.reduce(0) { $0 + $1.0.flux[$1.1] } / n,
                     error: !errors.isEmpty ? errors.reduce(0) { $0 + $1 * $1 }.squareRoot() / Double(errors.count) : nil)
    }

    private func range(_ values: KeyPath<Segment, [Double]>) -> ClosedRange<Double>? {
        var low = Double.infinity, high = -Double.infinity
        for segment in segments {
            for value in segment[keyPath: values] where value.isFinite {
                low = min(low, value)
                high = max(high, value)
            }
        }
        return low <= high ? low...high : nil
    }
}

/// What a table HDU shows: its spectrum, or — when it holds none — its
/// columns, so the file says what it is rather than nothing (QA N1).
public enum FITSTableContent: Sendable, Equatable {
    case spectrum(FITSSpectrum)
    /// The columns, each "NAME [unit]".
    case columns([String])

    /// The content of `hdu`, read from the file's bytes; nil when it is not a binary table.
    public static func read(_ hdu: FITSHDUnit, in file: Data) -> FITSTableContent? {
        guard let table = FITSBinaryTable(header: hdu.header) else { return nil }
        // The rows where they are in the file, not copied; a header that
        // claims more than the file holds gets what there is.
        let start = min(max(0, hdu.dataOffset), file.count)
        let (bytes, overflow) = table.rows.multipliedReportingOverflow(by: table.rowBytes)
        let length = overflow ? file.count - start : min(max(0, bytes), file.count - start)
        let rows = file[(file.startIndex + start)..<(file.startIndex + start + length)]
        if let spectrum = FITSSpectrum.read(table, rows: rows) { return .spectrum(spectrum) }
        return .columns(table.columns.map(\.description))
    }

    /// The file's first table, the first holding a spectrum preferred; nil
    /// when it has no binary table.
    public static func first(of file: FITSFile, in data: Data) -> (hdu: FITSHDUnit, content: FITSTableContent)? {
        var table: (hdu: FITSHDUnit, content: FITSTableContent)?
        for hdu in file.hdus {
            guard let content = read(hdu, in: data) else { continue }
            if content.spectrum != nil { return (hdu, content) }
            table = table ?? (hdu, content)
        }
        return table
    }

    public var spectrum: FITSSpectrum? {
        if case .spectrum(let spectrum) = self { return spectrum }
        return nil
    }
}
