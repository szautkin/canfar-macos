// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - The cube's facts as the panel and the figure word them

extension CubeViewerModel {
    /// The object the headers name; nil when they name none.
    var objectName: String? { object.isEmpty || object == "—" ? nil : object }

    /// "Telescope · Instrument", whichever the headers give.
    var instrumentLine: String { [telescope, instrument].filter { !$0.isEmpty }.joined(separator: " · ") }

    var dimensionsText: String { "\(nx) × \(ny) × \(nz)" }

    /// The share of blank voxels; nil before the statistics.
    var nanText: String? { stats.map { String(format: "%.1f%%", $0.nanFrac * 100) } }

    var residencyText: String { isStreamed ? "Streamed" : "Resident" }

    static func valueText(_ value: Float) -> String { String(format: "%.3g", value) }

    // MARK: - Figure metadata (publication legend; deterministic + testable)

    /// All the numbers/labels a publication figure plate needs, computed from the
    /// cube's WCS and statistics. Deterministic (no timestamp) so it can be
    /// unit-tested against a known cube.
    func figureMetadata() -> CubeFigureMetadata {
        let raw = rawWindow
        let cel = wcs?.celestial
        let lonLabel = cel?.frame == .galactic ? "GLON" : "RA"
        let latLabel = cel?.frame == .galactic ? "GLAT" : "DEC"

        func sky(_ x: Int, _ y: Int) -> CelestialWCS.SkyReadout? {
            guard let cel, let s = cel.pixelToSky(x: Double(x), y: Double(y)) else { return nil }
            return cel.formatSky(lon: s.lon, lat: s.lat)
        }
        let raRange: String? = (nx > 1 ? zip2(sky(0, ny / 2)?.lon, sky(nx - 1, ny / 2)?.lon) : nil)
        let decRange: String? = (ny > 1 ? zip2(sky(nx / 2, 0)?.lat, sky(nx / 2, ny - 1)?.lat) : nil)

        let spec = wcs?.spectral
        let now = spec?.format(channel: channel)
        var spectralRange = ""
        if let spec, nz > 1 {
            spectralRange = "\(spec.format(channel: 0).primary) … \(spec.format(channel: nz - 1).primary)"
        }

        return CubeFigureMetadata(
            title: objectName ?? (fileName.isEmpty ? "Cube" : fileName),
            instrument: instrumentLine,
            fileName: fileName,
            dimensions: dimensionsText,
            valueLo: Self.valueText(raw.lo),
            valueHi: Self.valueText(raw.hi),
            unit: bunit,
            nan: nanText ?? "—",
            mode: residencyText,
            stretch: stretch.rawValue,
            colormap: colormap.rawValue,
            lonLabel: lonLabel,
            latLabel: latLabel,
            raRange: raRange,
            decRange: decRange,
            channelLabel: "CH \(channel + 1)/\(nz)",
            spectral: now.map { readout in readout.secondary.map { "\(readout.primary) · \($0)" } ?? readout.primary } ?? "",
            spectralRange: spectralRange,
            source: ObservationSource.of(fileURL, program: cube?.program)?.line
        )
    }

    private func zip2(_ a: String?, _ b: String?) -> String? {
        guard let a, let b else { return nil }
        return "\(a) … \(b)"
    }
}

/// The numbers + labels for a publication figure plate (legend, header, colorbar).
struct CubeFigureMetadata: Equatable {
    let title: String
    let instrument: String
    let fileName: String
    let dimensions: String
    let valueLo: String
    let valueHi: String
    let unit: String
    let nan: String
    let mode: String
    let stretch: String
    let colormap: String
    let lonLabel: String
    let latLabel: String
    let raRange: String?
    let decRange: String?
    let channelLabel: String
    let spectral: String
    let spectralRange: String
    /// Where the cube came from, in one line (plan 56).
    var source: String?
}

/// Background for the cube viewer display and figure export. `rgba` (kept
/// SwiftUI-free so it lives in the model) feeds both the Metal clear color and
/// a SwiftUI Color (see the `color` extension).
enum CubeBackground: String, CaseIterable, Identifiable {
    case dark, black, light
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var rgba: SIMD4<Float> {
        switch self {
        case .dark: return SIMD4(0.02, 0.03, 0.06, 1)
        case .black: return SIMD4(0, 0, 0, 1)
        case .light: return SIMD4(0.96, 0.96, 0.96, 1)
        }
    }
}
