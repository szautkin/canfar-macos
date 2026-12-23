// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Where the pointer is over the plot, and a band being dragged out. Its
/// own object, so a hover redraws the cursor and nothing else.
@Observable
@MainActor
final class SpecPlotPointer {
    /// In the plot view's points.
    var location: CGPoint?
    /// A band being dragged out, in the data area's columns.
    var dragging: ClosedRange<CGFloat>?
    /// The box just taken back was being dragged: Esc let go of the drag, no more.
    @ObservationIgnored var droppedDrag = false
}

/// The frame last made, kept while what it is made of stays: a tool, a mark
/// or a filter changed redraws the view without reading the spectrum again.
@MainActor
final class SpecPlotFrameCache {
    private struct Key: Equatable {
        let token: UUID
        let xRange, yRange: ClosedRange<Double>?
        let showUncertainty: Bool
        let size: CGSize
    }

    private var made: (key: Key, frame: SpecPlotFrame?)?

    func frame(data: SpecPlotData, display: SpecDisplay, size: CGSize) -> SpecPlotFrame? {
        let key = Key(token: data.token, xRange: display.xRange, yRange: display.yRange,
                      showUncertainty: display.showUncertainty, size: size)
        if let made, made.key == key { return made.frame }
        let frame = SpecPlotFrame(data: data, display: display, size: size)
        made = (key, frame)
        return frame
    }
}

/// The pointer's line and what the spectrum is there; a band being dragged.
struct SpectrumCursorLayer: View {
    let frame: SpecPlotFrame
    let data: SpecPlotData
    let pointer: SpecPlotPointer
    /// The listed lines: the readout says how far the pointer is from the nearest.
    var lines = SpecLineOverlay.none

    var body: some View {
        Canvas { context, _ in
            // The box, the line and the dot stay in the plot; an outlier's dot would sit on the axes.
            var clipped = context
            clipped.clip(to: Path(frame.plot))
            if let dragging = pointer.dragging {
                clipped.fill(Path(CGRect(x: frame.plot.minX + dragging.lowerBound, y: frame.plot.minY,
                                         width: dragging.upperBound - dragging.lowerBound, height: frame.plot.height)),
                             with: .color(.yellow.opacity(0.25)))
            }
            guard let location = pointer.location, frame.plot.contains(location),
                  let point = data.nearest(to: frame.x(atColumn: location.x - frame.plot.minX)) else { return }
            var line = Path()
            let x = frame.px(point.x)
            line.move(to: CGPoint(x: x, y: frame.plot.minY))
            line.addLine(to: CGPoint(x: x, y: frame.plot.maxY))
            clipped.stroke(line, with: .color(.primary.opacity(0.45)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            let dot = CGRect(x: x - 3, y: frame.py(point.flux) - 3, width: 6, height: 6)
            clipped.fill(Path(ellipseIn: dot), with: .color(.primary.opacity(0.8)))
            let text = Text(readout(point)).font(.caption.monospacedDigit())
            let resolved = context.resolve(text)
            let size = resolved.measure(in: CGSize(width: 600, height: 40))
            let box = CGRect(x: frame.plot.minX + 6, y: frame.plot.minY + 6, width: size.width + 12, height: size.height + 6)
            context.fill(Path(roundedRect: box, cornerRadius: 5), with: .color(Color.windowBackground.opacity(0.88)))
            context.draw(resolved, at: CGPoint(x: box.minX + 6, y: box.midY), anchor: .leading)
        }
    }

    private func readout(_ point: (x: Double, flux: Double, sigma: Double?)) -> String {
        let unit = data.spectrum.spectralUnit.label
        let flux = frame.yAxis.exponent == 0
            ? point.flux.formatted(.number.precision(.significantDigits(4)))
            : (point.flux / pow(10, Double(frame.yAxis.exponent))).formatted(.number.precision(.significantDigits(4)))
        var parts = ["\(point.x.formatted(.number.precision(.significantDigits(8)))) \(unit)", flux]
        if let sigma = point.sigma, sigma > 0 {
            let scaled = sigma / pow(10, Double(frame.yAxis.exponent))
            parts.append("σ \(scaled.formatted(.number.precision(.significantDigits(2))))")
            parts.append("S/N \((point.flux / sigma).formatted(.number.precision(.fractionLength(1))))")
        }
        // How far from the nearest listed line in view, as a velocity (plan 55).
        let reach = (frame.xRange.upperBound - frame.xRange.lowerBound) * 0.05
        if let line = lines.nearest(to: point.x, within: reach), let metres = data.spectrum.spectralUnit.metres(point.x) {
            let kms = SpecLineOverlay.velocity(of: metres, from: line) / 1000
            parts.append("\(line.name) \(kms >= 0 ? "+" : "")\(kms.formatted(.number.precision(.fractionLength(0)))) km/s")
        }
        return parts.joined(separator: "  ·  ")
    }
}
