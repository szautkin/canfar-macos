// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Charts
import SwiftUI
import VerbinalKit

/// A table HDU in the FITS viewer: its spectrum plotted — flux against
/// wavelength, an echelle order per line, the error as a band — with
/// Export Figure; or, when it holds no spectrum, what its columns are
/// (plan 17 U4, plan 19 F1).
struct FITSTableContentView: View {
    let content: FITSTableContent
    let caption: FITSFigureCaption
    /// Opens this table's spectrum in Spec Viewer (plan 55); nil hides the button.
    var openInSpecViewer: (() -> Void)?

    @State private var message: String?

    var body: some View {
        switch content {
        case .spectrum(let spectrum):
            VStack(alignment: .leading, spacing: 0) {
                FITSSpectrumPlot(spectrum: spectrum, title: caption.title, subtitle: caption.subtitle)
                HStack {
                    if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    if let openInSpecViewer {
                        Button("Open in Spec Viewer", action: openInSpecViewer)
                            .help(Text("Measure it: units, lines, bands — and the analyses"))
                            .pointable("fits.openInSpecViewer")
                    }
                    Menu("Export Figure") {
                        Button("PNG 2×") { save(spectrum, .png, scale: 2) }
                        Button("PNG 4×") { save(spectrum, .png, scale: 4) }
                        Button("PDF…") { save(spectrum, .pdf, scale: 1) }
                    }
                    .fixedSize()
                    .pointable("fits.spectrumExport")
                }
                .padding([.horizontal, .bottom], 16)
            }
        case .columns(let columns):
            ContentUnavailableView {
                Label("No spectrum in this table", systemImage: "tablecells")
            } description: {
                Text("It has no wavelength and flux columns. Its columns: \(columns.joined(separator: ", "))")
                    .textSelection(.enabled)
            }
        }
    }

    private func save(_ spectrum: FITSSpectrum, _ format: FigureFile.Format, scale: CGFloat) {
        let figure = FITSSpectrumFigure(spectrum: spectrum, caption: caption,
                                        dark: FigureStyle.stored(keys: .fits).theme == .dark)
        switch FigureFile.save(figure, as: format, scale: scale, name: caption.baseName) {
        case .success(let url)?: message = String(localized: "Saved \(url.lastPathComponent)")
        case .failure(let error)?: message = String(localized: "Could not save the figure: \(error.localizedDescription)")
        case nil: break
        }
    }
}

/// A spectrum as a publication figure: the plot the viewer draws, on the
/// plate every viewer's figure has, light or dark (plan 19 F1, QA N13;
/// the plate, 2026-11-04).
struct FITSSpectrumFigure: View {
    let spectrum: FITSSpectrum
    let caption: FITSFigureCaption
    let dark: Bool
    var made = FigureAttribution.made()

    static let size = CGSize(width: 900, height: 540)

    var body: some View {
        FigurePlate(title: caption.title, lines: caption.subtitle.isEmpty ? [] : [caption.subtitle], file: caption.fileName,
                    made: made, legend: legend, source: ObservationSource.of(caption.fileURL, program: caption.program)?.line,
                    ink: FigureStyle(theme: dark ? .dark : .light).ink, annotate: true,
                    width: Self.size.width) {
            FITSSpectrumPlot(spectrum: spectrum, title: caption.title, caption: false)
                .padding(14)
                .frame(width: Self.size.width, height: Self.size.height)
                .background(dark ? Color(white: 0.05) : .white)
                .environment(\.colorScheme, dark ? .dark : .light)
        }
    }

    private var legend: [(String, String)] {
        var entries = [(String(localized: "Flux"), "\(spectrum.fluxColumn) against \(spectrum.wavelengthColumn)"),
                       (String(localized: "Points"), spectrum.pointCount.formatted())]
        if spectrum.segments.count > 1 { entries.append((String(localized: "Orders"), "\(spectrum.segments.count)")) }
        if let column = spectrum.errorColumn, let size = spectrum.errorSize {
            entries.append((String(localized: "Uncertainty"), SpectrumAxis.errorNote(column: column, size: size)))
        }
        return entries
    }
}

/// How a plot's axis writes very small or very large numbers: in units of
/// a power of ten, named once in the axis title (flux of 4 × 10⁻¹⁴).
enum SpectrumAxis {
    /// The power of ten to write values in, 0 when they read well as they are.
    static func exponent(for range: ClosedRange<Double>?) -> Int {
        guard let range else { return 0 }
        let largest = max(abs(range.lowerBound), abs(range.upperBound))
        guard largest.isFinite, largest > 0 else { return 0 }
        // Not below what 10 to it can still hold: a subnormal flux would divide by zero.
        let power = max(Int(log10(largest).rounded(.down)), -307)
        return (-2...4).contains(power) ? 0 : power
    }

    /// Roughly how tall a figure's plot is, in points.
    static let plotHeight = 400.0

    /// "±1σ band from ERROR — median 0.76% of the flux, narrower than the
    /// line": a high-S/N spectrum's band can be too thin to see, and was
    /// taken for missing (plan 21 D4).
    static func errorNote(column: String, size: (ofFlux: Double, ofRange: Double)) -> String {
        let percent = size.ofFlux.formatted(.percent.precision(.significantDigits(2)))
        return 2 * size.ofRange * plotHeight < 2.5
            ? String(localized: "±1σ band from \(column) — median \(percent) of the flux, narrower than the line")
            : String(localized: "±1σ band from \(column) — median \(percent) of the flux")
    }

    /// "Flux (10^-14 erg/s/cm**2/Angstrom)".
    static func title(_ name: String, unit: String?, exponent: Int) -> String {
        let scale = exponent == 0 ? nil : "10^\(exponent)"
        let inside = [scale, unit].compactMap { $0 }.joined(separator: " ")
        return inside.isEmpty ? name : "\(name) (\(inside))"
    }
}

/// The plot itself — on screen and in a figure alike.
struct FITSSpectrumPlot: View {
    let spectrum: FITSSpectrum
    let title: String
    var subtitle = ""
    /// The title and what was read, over the chart; a figure's plate says them instead.
    var caption = true

    /// Enough points for any screen, few enough to draw at once.
    private static let maxPoints = 4000

    private var exponent: Int { SpectrumAxis.exponent(for: spectrum.fluxRange) }

    var body: some View {
        let scale = pow(10, Double(exponent))
        let segments = spectrum.binned(maxPoints: Self.maxPoints)
        VStack(alignment: .leading, spacing: 8) {
            if caption {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.headline)
                    if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                HStack(spacing: 8) {
                    Text("\(spectrum.fluxColumn) against \(spectrum.wavelengthColumn) · \(spectrum.pointCount) points")
                    if spectrum.segments.count > 1 { Text("\(spectrum.segments.count) orders") }
                    if let column = spectrum.errorColumn, let size = spectrum.errorSize {
                        Text(SpectrumAxis.errorNote(column: column, size: size))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Chart {
                ForEach(segments.indices, id: \.self) { index in
                    ForEach(segments[index].indices, id: \.self) { point in
                        let p = segments[index][point]
                        if let error = p.error {
                            AreaMark(x: .value("Wavelength", p.wavelength),
                                     yStart: .value("Low", (p.flux - error) / scale),
                                     yEnd: .value("High", (p.flux + error) / scale),
                                     series: .value("Order", "e\(index)"))
                                .foregroundStyle(.tint.opacity(0.35))
                        }
                        LineMark(x: .value("Wavelength", p.wavelength), y: .value("Flux", p.flux / scale),
                                 series: .value("Order", "f\(index)"))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                            .foregroundStyle(.tint)
                    }
                }
            }
            .chartXScale(domain: spectrum.wavelengthRange ?? 0...1)
            .chartXAxisLabel(SpectrumAxis.title(String(localized: "Wavelength"), unit: spectrum.wavelengthUnit, exponent: 0))
            .chartYAxisLabel(SpectrumAxis.title(String(localized: "Flux"), unit: spectrum.fluxUnit, exponent: exponent))
            .accessibilityLabel(Text("Spectrum of \(title)"))
        }
        .padding(16)
    }
}
