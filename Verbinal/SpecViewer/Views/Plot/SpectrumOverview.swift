// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// The whole spectrum in a strip under the plot, with what the plot shows
/// marked on it: drag or click to move the view along the spectrum (plan
/// 55: the overview with its brush). VoiceOver adjusts it a step at a time.
struct SpectrumOverview: View {
    @Bindable var model: SpecViewerModel
    let data: SpecPlotData

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in draw(context, size) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { move(to: $0.location.x, width: geometry.size.width) })
        }
        .frame(height: 40)
        .background(.quaternary.opacity(0.35))
        .accessibilityElement()
        .accessibilityLabel(Text("Overview"))
        .accessibilityValue(Text(shownDescription))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.pan(by: 0.5)
            case .decrement: model.pan(by: -0.5)
            @unknown default: break
            }
        }
        .pointable("spec.overview")
    }

    private var shownDescription: String {
        let range = model.display.xRange ?? data.fullRange
        let unit = data.spectrum.spectralUnit.label
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(6))
        return "\(range.lowerBound.formatted(f))–\(range.upperBound.formatted(f)) \(unit)"
    }

    private func move(to x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let full = data.fullRange
        let shown = model.display.xRange ?? full
        let span = shown.upperBound - shown.lowerBound
        guard span < full.upperBound - full.lowerBound else { return }
        let centre = full.lowerBound + Double(x / width) * (full.upperBound - full.lowerBound)
        model.show((centre - span / 2)...(centre + span / 2))
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let full = data.fullRange
        let span = full.upperBound - full.lowerBound
        guard span > 0, size.width > 2 else { return }
        var lows: [Double] = [], highs: [Double] = []
        var renderings: [(CGFloat, SeriesEnvelope.Rendering)] = []
        for segment in data.segments {
            guard let range = segment.range else { continue }
            let start = CGFloat((range.lowerBound - full.lowerBound) / span) * size.width
            let end = CGFloat((range.upperBound - full.lowerBound) / span) * size.width
            let rendering = segment.flux.rendering(over: range, columns: max(1, Int((end - start).rounded(.up))))
            if case .columns(let columns) = rendering {
                for c in columns.compactMap({ $0 }) { lows.append(c.low); highs.append(c.high) }
            } else if case .points(let points) = rendering {
                for p in points where p.y.isFinite { lows.append(p.y); highs.append(p.y) }
            }
            renderings.append((start.rounded(.down), rendering))
        }
        guard let y = PlotRange.robust(lows: lows, highs: highs, margin: 0.1) else { return }
        func py(_ value: Double) -> CGFloat { size.height - CGFloat((value - y.lowerBound) / (y.upperBound - y.lowerBound)) * size.height }
        var path = Path()
        for (start, rendering) in renderings {
            switch rendering {
            case .columns(let columns):
                for (i, column) in columns.enumerated() {
                    guard let column else { continue }
                    let x = start + CGFloat(i) + 0.5
                    path.move(to: CGPoint(x: x, y: py(column.high)))
                    path.addLine(to: CGPoint(x: x, y: max(py(column.low), py(column.high) + 0.5)))
                }
            case .points(let points):
                var down = false
                for p in points {
                    guard p.y.isFinite else { down = false; continue }
                    let point = CGPoint(x: CGFloat((p.x - full.lowerBound) / span) * size.width, y: py(p.y))
                    if down { path.addLine(to: point) } else { path.move(to: point); down = true }
                }
            }
        }
        context.stroke(path, with: .color(.secondary), lineWidth: 1)
        if let shown = model.display.xRange {
            let a = CGFloat((shown.lowerBound - full.lowerBound) / span) * size.width
            let b = CGFloat((shown.upperBound - full.lowerBound) / span) * size.width
            let window = CGRect(x: a, y: 0, width: max(2, b - a), height: size.height)
            context.fill(Path(CGRect(x: 0, y: 0, width: a, height: size.height)), with: .color(.black.opacity(0.18)))
            context.fill(Path(CGRect(x: b, y: 0, width: size.width - b, height: size.height)), with: .color(.black.opacity(0.18)))
            context.stroke(Path(window), with: .color(.accentColor), lineWidth: 1.5)
        }
    }
}
