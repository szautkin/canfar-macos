// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
#endif
import SwiftUI
import VerbinalKit

/// The whole spectrum in a strip under the plot (plan 55: the overview with
/// its brush), with the marks and the band on it and the window the plot
/// shows. Drag the window to move it, an edge to resize it, elsewhere to
/// draw a new one; a click centres the window there; a double-click shows
/// it all. The pointer says which (Norman: signifiers). VoiceOver adjusts
/// it a step at a time.
struct SpectrumOverview<Model: SpectrumChartModel>: View {
    @Bindable var model: Model
    let data: SpecPlotData
    /// The screen's prefix for the strip's id: "spec" makes `spec.overview` (plan 69 D4).
    @Environment(\.controlIDPrefix) private var idPrefix
    var marks: [Mark] = []
    var dimmed: Set<String> = []
    var selectedMark: String?
    @State private var grip: OverviewBrush.Grip?
    @State private var moved = false
    /// Where the drag under way began: one cancelled sends no end.
    @State private var start: CGPoint?
    /// The pointer's shape is this strip's while it is over it.
    @State private var hovering = false

    static var height: CGFloat { 48 }

    var body: some View {
        GeometryReader { geometry in
            let brush = OverviewBrush(full: data.fullRange, width: geometry.size.width)
            // In three layers, so a drag or a zoom redraws the marks and the window, not the spectrum.
            ZStack {
                Canvas { context, size in drawUnder(context, size, brush) }
                OverviewWave(data: data).equatable()
                Canvas { context, size in drawWindow(context, size, brush) }
            }
                // A Canvas draws past its frame: a cosmic ray's stroke would run up into the plot.
                .clipped()
                .contentShape(Rectangle())
                .gesture(drag(brush))
                .simultaneousGesture(TapGesture(count: 2).onEnded { model.fit() })
                #if os(macOS)
                .onContinuousHover { phase in hover(phase, brush) }
                .onDisappear { if hovering { NSCursor.arrow.set() } }
                #endif
        }
        // What was held on another axis holds nothing on this one.
        .onChange(of: data.token) { grip = nil; moved = false; start = nil }
        .frame(height: Self.height)
        .background(.quaternary.opacity(0.35))
        .help(Text("The whole spectrum: drag the window to move it, an edge to resize it, elsewhere to draw a new one"))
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
        .pointable("\(idPrefix).overview")
    }

    private var shownDescription: String {
        let range = model.display.xRange ?? data.fullRange
        let unit = data.spectrum.spectralUnit.label
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(6))
        let shown = "\(range.lowerBound.formatted(f))–\(range.upperBound.formatted(f)) \(unit)"
        return marks.isEmpty ? shown : String(localized: "\(shown), \(marks.count) marks")
    }

    // MARK: - The brush

    private func drag(_ brush: OverviewBrush) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if value.startLocation != start { start = value.startLocation; grip = nil; moved = false }
                let held = grip ?? brush.grip(at: value.startLocation.x, shown: model.display.xRange)
                grip = held
                if abs(value.translation.width) >= OverviewBrush.least { moved = true }
                guard moved, let range = brush.range(held, to: value.location.x, shown: model.display.xRange) else { return }
                model.show(range)
            }
            .onEnded { value in
                if !moved, case .new = grip, let range = brush.click(at: value.location.x, shown: model.display.xRange) {
                    model.show(range)
                }
                grip = nil
                moved = false
                start = nil
            }
    }

    #if os(macOS)
    /// The pointer's shape says what a drag does there; a touch has none.
    private func hover(_ phase: HoverPhase, _ brush: OverviewBrush) {
        guard case .active(let point) = phase else { hovering = false; NSCursor.arrow.set(); return }
        hovering = true
        switch brush.grip(at: point.x, shown: model.display.xRange) {
        case .low, .high: NSCursor.resizeLeftRight.set()
        case .window: (grip == nil ? NSCursor.openHand : NSCursor.closedHand).set()
        case .new: NSCursor.crosshair.set()
        }
    }
    #endif

    // MARK: - Drawing

    /// The band and the marks, under the spectrum.
    private func drawUnder(_ context: GraphicsContext, _ size: CGSize, _ brush: OverviewBrush) {
        guard brush.span > 0, size.width > 2 else { return }
        if let band = model.display.band {
            let a = brush.px(band.lowerBound), b = brush.px(band.upperBound)
            context.fill(Path(CGRect(x: a, y: 0, width: max(2, b - a), height: size.height)), with: .color(.yellow.opacity(0.35)))
        }
        drawMarks(context, size, brush)
    }

    /// The window the plot shows, over it all.
    private func drawWindow(_ context: GraphicsContext, _ size: CGSize, _ brush: OverviewBrush) {
        guard brush.span > 0, size.width > 2, let shown = model.display.xRange else { return }
        // At least 2 points wide, and inside the strip at either end.
        let a = min(max(brush.px(shown.lowerBound), 0), size.width - 2), b = min(max(brush.px(shown.upperBound), a + 2), size.width)
        let dim = Color.primary.opacity(0.12)
        context.fill(Path(CGRect(x: 0, y: 0, width: a, height: size.height)), with: .color(dim))
        context.fill(Path(CGRect(x: b, y: 0, width: size.width - b, height: size.height)), with: .color(dim))
        context.stroke(Path(CGRect(x: a, y: 0.75, width: b - a, height: size.height - 1.5)), with: .color(.accentColor), lineWidth: 1.5)
        // The edges' grips, where they can be held.
        if b - a > 3 * OverviewBrush.edge {
            for x in [a, b] {
                let grip = CGRect(x: x - 2, y: size.height / 2 - 8, width: 4, height: 16)
                context.fill(Path(roundedRect: grip, cornerRadius: 2), with: .color(.accentColor))
            }
        }
    }

    /// Bands shaded, lines as ticks the strip's height, labels as ticks at
    /// the top — in each mark's ink; the ones not looked for faint.
    private func drawMarks(_ context: GraphicsContext, _ size: CGSize, _ brush: OverviewBrush) {
        let unit = data.spectrum.spectralUnit
        for mark in marks {
            guard let span = SpectralMarks.span(of: mark, in: unit) else { continue }
            let faint = dimmed.contains(mark.id)
            let selected = mark.id == selectedMark
            let ink = SpectrumPlotLayer.ink(mark).opacity(faint ? 0.25 : 1)
            let a = brush.px(span.lowerBound), b = brush.px(span.upperBound)
            switch mark.kind {
            case .band:
                context.fill(Path(CGRect(x: a, y: 0, width: max(2, b - a), height: size.height)), with: .color(ink.opacity(selected ? 0.45 : 0.25)))
            case .line:
                context.fill(Path(CGRect(x: a - (selected ? 1 : 0.5), y: 0, width: selected ? 2 : 1, height: size.height)), with: .color(ink))
            default:
                context.fill(Path(CGRect(x: a - 0.5, y: 0, width: 1, height: size.height * 0.3)), with: .color(ink))
            }
        }
    }
}

/// The overview's spectrum: drawn again only for another preparation of the
/// data or another size (`Equatable`), as it sorts every column's ends.
private struct OverviewWave: View, Equatable {
    let data: SpecPlotData

    static func == (a: Self, b: Self) -> Bool { a.data.token == b.data.token }

    var body: some View {
        Canvas { context, size in
            let brush = OverviewBrush(full: data.fullRange, width: size.width)
            guard brush.span > 0, size.width > 2 else { return }
            context.stroke(spectrumPath(size, brush), with: .color(.secondary), lineWidth: 1)
        }
    }

    private func spectrumPath(_ size: CGSize, _ brush: OverviewBrush) -> Path {
        var lows: [Double] = [], highs: [Double] = []
        var renderings: [(CGFloat, SeriesEnvelope.Rendering)] = []
        for segment in data.segments {
            guard let range = segment.range else { continue }
            let start = brush.px(range.lowerBound), end = brush.px(range.upperBound)
            let rendering = segment.flux.rendering(over: range, columns: max(1, Int((end - start).rounded(.up))))
            if case .columns(let columns) = rendering {
                for c in columns.compactMap({ $0 }) { lows.append(c.low); highs.append(c.high) }
            } else if case .points(let points) = rendering {
                for p in points where p.y.isFinite { lows.append(p.y); highs.append(p.y) }
            }
            renderings.append((start.rounded(.down), rendering))
        }
        var path = Path()
        guard let y = PlotRange.robust(lows: lows, highs: highs, margin: 0.1) else { return path }
        let inset: CGFloat = 4
        func py(_ value: Double) -> CGFloat {
            size.height - inset - CGFloat((value - y.lowerBound) / (y.upperBound - y.lowerBound)) * (size.height - 2 * inset)
        }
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
                    let point = CGPoint(x: brush.px(p.x), y: py(p.y))
                    if down { path.addLine(to: point) } else { path.move(to: point); down = true }
                }
            }
        }
        return path
    }
}
