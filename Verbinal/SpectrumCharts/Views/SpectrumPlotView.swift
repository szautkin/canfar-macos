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

/// Where the pointer is over the plot, and a band being dragged out. Its
/// own object, so a hover redraws the cursor and nothing else.
@Observable
@MainActor
final class SpecPlotPointer {
    /// In the plot view's points.
    var location: CGPoint?
    /// A band being dragged out, in the data area's columns.
    var dragging: ClosedRange<CGFloat>?
}

/// The spectrum plot (plan 55 tier 1.2): the data drawn from its envelopes
/// on a Canvas, a cursor that reads what is under it, and the gestures of
/// the FITS viewer's canvas — ⌘-scroll or pinch zooms, a swipe or a drag
/// moves along the axis, scrolling zooms around the pointer, ⌥-scroll
/// zooms the flux, ⌘-drag selects a band, a double-click shows it all —
/// and the toolbar's tools: Select Band makes a plain drag select, Mark
/// Line makes a click mark a line.
struct SpectrumPlotView<Model: SpectrumChartModel>: View {
    @Bindable var model: Model
    let data: SpecPlotData
    /// The screen's prefix for the plot's id: "spec" makes `spec.plot` (plan 69 D4).
    @Environment(\.controlIDPrefix) private var idPrefix
    /// What the plot is of when the file names no object: the source's title.
    var title: String = ""
    /// The source's marks on its spectral axis (plan 55 tier 1.4).
    var marks: [Mark] = []
    /// The marks the filter leaves out, drawn faint.
    var dimmed: Set<String> = []
    var selectedMark: String?
    /// A line mark at a place in the shown unit, and its words — the plot's
    /// menu, and a listed line accepted ("Hα").
    var markLine: ((Double, String) -> Void)?
    var removeMark: ((String) -> Void)?
    /// Drawn over the spectrum: a result on show (plan 59 2.7).
    var overlay: SpecPlotOverlay?
    /// A single tap on the plot, by touch: iOS hides its bars with it, as FITS does (plan 90).
    var onTap: (() -> Void)?
    @State private var pointer = SpecPlotPointer()
    #if os(iOS)
    /// A pinch's and a drag's last step: each change is applied as the step from it.
    @State private var lastMagnification: CGFloat = 1
    @State private var lastTranslation: CGFloat = 0
    #endif

    var body: some View {
        GeometryReader { geometry in
            if let frame = SpecPlotFrame(data: data, display: model.display, size: geometry.size) {
                let lines = model.lineOverlay(in: data.spectrum.spectralUnit)
                ZStack(alignment: .topLeading) {
                    SpectrumPlotLayer(frame: frame, token: data.token, display: model.display, marks: marks,
                                      dimmed: dimmed, selectedMark: selectedMark, ownFluxUnit: data.ownFluxUnit,
                                      lines: lines.lines, overlay: overlay)
                        .equatable()
                        .accessibilityChartDescriptor(SpectrumChartDescriptor(frame: frame, title: named))
                    capture(frame, lines: lines)
                        .frame(width: frame.plot.width, height: frame.plot.height)
                        .offset(x: frame.plot.minX, y: frame.plot.minY)
                    SpectrumCursorLayer(frame: frame, data: data, pointer: pointer, lines: lines)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .pointableCanvas("\(idPrefix).plot", label: String(localized: "Spectrum of \(named)"))
    }

    private var named: String { data.spectrum.observation.object ?? title }

    #if os(macOS)
    /// The plot's menu at `point` (the data area's own): a listed line under
    /// the pointer kept as a mark of the person's, a line mark here, and the
    /// mark under the pointer removed.
    private func menu(at point: CGPoint, _ frame: SpecPlotFrame, lines: SpecLineOverlay) -> NSMenu? {
        let menu = NSMenu()
        if let markLine {
            let x = frame.x(atColumn: point.x)
            let reach = 6 * (frame.xRange.upperBound - frame.xRange.lowerBound) / Double(max(frame.plot.width, 1))
            if let listed = lines.nearest(to: x, within: reach) {
                menu.addItem(ClosureMenuItem(title: String(localized: "Mark \(listed.name) Here")) { markLine(listed.x, listed.name) })
            }
            menu.addItem(ClosureMenuItem(title: String(localized: "Mark a Line Here")) { markLine(x, "") })
        }
        if let removeMark, let near = mark(near: point.x + frame.plot.minX, frame) {
            menu.addItem(ClosureMenuItem(title: String(localized: "Remove “\(MarkSummary.title(near))”")) { removeMark(near.id) })
        }
        return menu.items.isEmpty ? nil : menu
    }

    /// The mark under a column of the view: a band it falls in, or a line within 5 points.
    private func mark(near x: CGFloat, _ frame: SpecPlotFrame) -> Mark? {
        let unit = data.spectrum.spectralUnit
        return marks.min { a, b in distance(a) < distance(b) }.flatMap { distance($0) <= 5 ? $0 : nil }
        func distance(_ mark: Mark) -> CGFloat {
            guard let span = SpectralMarks.span(of: mark, in: unit) else { return .infinity }
            let a = frame.px(span.lowerBound), b = frame.px(span.upperBound)
            return x >= a && x <= b ? 0 : min(abs(x - a), abs(x - b))
        }
    }

    private func capture(_ frame: SpecPlotFrame, lines: SpecLineOverlay) -> some View {
        let width = Double(frame.plot.width)
        func value(_ point: CGPoint) -> Double { frame.x(atColumn: point.x) }
        func hovered() -> Double {
            pointer.location.map { frame.x(atColumn: $0.x - frame.plot.minX) }
                ?? (frame.xRange.lowerBound + frame.xRange.upperBound) / 2
        }
        return ScrollCaptureView(
            onScroll: { delta, location in model.zoom(by: exp(-Double(delta) * 0.03), around: value(location)) },
            onPan: { dx, dy in
                if dx != 0 { model.pan(by: -Double(dx) / width) }
                if dy != 0 { model.zoom(by: exp(Double(dy) * 0.01), around: hovered()) }
            },
            onDrag: { dx, _ in model.pan(by: -Double(dx) / width) },
            onHover: { pointer.location = CGPoint(x: $0.x + frame.plot.minX, y: $0.y + frame.plot.minY) },
            onMagnify: { model.zoom(by: max(0.2, 1 - Double($0)), around: hovered()) },
            onOptionScroll: { delta, location in
                model.zoomFlux(by: exp(-Double(delta) * 0.03), around: frame.y(atRow: location.y), shown: frame.yRange)
            },
            onHoverEnd: { pointer.location = nil },
            pointer: .init(press: { point in
                               guard model.plotTool == .line, let markLine else { return false }
                               markLine(value(point), "")
                               return true
                           }, drag: { _ in }, release: {},
                           doubleClick: { _ in model.fit(); return true }, menu: { menu(at: $0, frame, lines: lines) },
                           key: { key in
                               guard key == .escape else { return false }
                               if model.display.band != nil { model.display.band = nil; return true }
                               guard model.plotTool != .move else { return false }
                               model.plotTool = .move
                               return true
                           }, drawing: model.plotTool == .line),
            area: .init(armed: model.plotTool == .band,
                        changed: { rect in pointer.dragging = rect.map { $0.minX...$0.maxX } },
                        ended: { start, end in
                            pointer.dragging = nil
                            let a = value(start), b = value(end)
                            model.display.band = min(a, b)...max(a, b)
                        },
                        disarm: { pointer.dragging = nil }))
    }

    #else
    /// The plot by touch (plan 90): pinch to zoom around the pinch, drag to
    /// move along the spectrum, double-tap to see it whole, touch and hold to
    /// read what is under the finger, as long as it stays down, and a tap for
    /// the screen (`onTap`), once a double-tap is ruled out.
    private func capture(_ frame: SpecPlotFrame, lines: SpecLineOverlay) -> some View {
        let width = Double(max(frame.plot.width, 1))
        func value(_ point: CGPoint) -> Double { frame.x(atColumn: point.x) }
        func read(_ point: CGPoint) {
            let x = min(max(point.x, 0), frame.plot.width), y = min(max(point.y, 0), frame.plot.height)
            pointer.location = CGPoint(x: x + frame.plot.minX, y: y + frame.plot.minY)
        }
        let pan = DragGesture(minimumDistance: 8)
            .onChanged { change in
                let step = change.translation.width - lastTranslation
                lastTranslation = change.translation.width
                model.pan(by: -Double(step) / width)
            }
            .onEnded { _ in lastTranslation = 0 }
        let pinch = MagnifyGesture()
            .onChanged { change in
                let step = lastMagnification / max(change.magnification, 0.01)
                lastMagnification = change.magnification
                model.zoom(by: Double(step), around: value(change.startLocation))
            }
            .onEnded { _ in lastMagnification = 1 }
        let hold = LongPressGesture(minimumDuration: 0.3)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { change in
                if case .second(true, let drag?) = change { read(drag.location) }
            }
            .onEnded { _ in pointer.location = nil }
        return Color.clear
            .contentShape(Rectangle())
            .gesture(pan)
            .simultaneousGesture(pinch)
            .highPriorityGesture(hold)
            .onTapGesture(count: 2) { model.fit() }
            .onTapGesture(count: 1) { onTap?() }
    }
    #endif
}

/// The data: grid, axes, the ±1σ band, the flux, the selected band. Drawn
/// again only when the data, the view or the size change (`Equatable`).
struct SpectrumPlotLayer: View, Equatable {
    let frame: SpecPlotFrame
    let token: UUID
    let display: SpecDisplay
    var marks: [Mark] = []
    var dimmed: Set<String> = []
    var selectedMark: String?
    /// The unit a callout's flux is kept in.
    var ownFluxUnit: FluxUnit = .relative
    /// The lines of the lists shown (plan 55 tier 1.2).
    var lines: [SpecLineOverlay.Placed] = []
    /// Drawn over the spectrum: a result on show (plan 59 2.7).
    var overlay: SpecPlotOverlay?
    var look = Look.screen

    /// Okabe–Ito reddish purple: a listed line is a reference, apart from
    /// the person's marks and an assistant's.
    static let listInk = Color(red: 0.8, green: 0.475, blue: 0.655)

    /// The axes' ink and type: the window's own on screen; a figure's set
    /// from its style — drawn for a file, the window's "secondary" came out
    /// near white and the axes vanished (the person's exports, 2026-11-04).
    struct Look: Equatable {
        let text: Color
        let frame: Color
        let grid: Color
        let tick: Font
        let title: Font
        let mark: Font
        /// Every label written that a third of the plot has rows for, not three: a figure
        /// cannot be zoomed to part labels close together (the person, 2026-11-18).
        var everyLabel = false

        static let screen = Look(text: .secondary, frame: .secondary.opacity(0.6), grid: .secondary.opacity(0.18),
                                 tick: .caption2.monospacedDigit(), title: .caption, mark: .caption2)

        /// The plot is scaled up with the text, so its type is set at one size.
        static func figure(_ style: FigureStyle) -> Look {
            let face = FigureFace(rawValue: style.font.rawValue) ?? .sans
            return Look(text: style.theme.foreground.opacity(0.85), frame: style.theme.foreground.opacity(0.7),
                        grid: style.theme.line.opacity(0.6), tick: face.font(10).monospacedDigit(),
                        title: face.font(11), mark: face.font(10), everyLabel: true)
        }
    }

    static func == (a: Self, b: Self) -> Bool {
        a.token == b.token && a.display == b.display && a.frame.size == b.frame.size
            && a.marks == b.marks && a.dimmed == b.dimmed && a.selectedMark == b.selectedMark && a.look == b.look && a.lines == b.lines
            && a.overlay == b.overlay
    }

    /// A row of labels, in points.
    static let labelRow: CGFloat = 13

    /// How many rows the marks' labels have at the top, and the listed lines' at the bottom:
    /// three on screen, where zooming parts them; in a figure, as many as a third of the plot holds.
    static func labelRows(plotHeight: CGFloat, everyLabel: Bool) -> Int {
        everyLabel ? max(3, Int(plotHeight / 3 / labelRow)) : 3
    }

    private var labelRows: Int { Self.labelRows(plotHeight: frame.plot.height, everyLabel: look.everyLabel) }

    /// The overlay's ink: Okabe–Ito's sky blue, the one the plot does not use yet.
    static let overlayInk = Color(red: 0.337, green: 0.706, blue: 0.914)

    /// On a white plot the image marks' pale inks vanish: a spectrum's own
    /// marks are Okabe–Ito vermillion, an assistant's bluish green; a mark
    /// given its own colour keeps it.
    static func ink(_ mark: Mark) -> Color {
        if let style = mark.style { return Color(hex: style.colour) }
        return mark.author == .agent ? Color(red: 0, green: 0.62, blue: 0.451) : Color(red: 0.835, green: 0.369, blue: 0)
    }

    /// Okabe–Ito blue and orange: echelle orders alternate, and stay apart for every eye.
    static let segmentColours = [Color(red: 0, green: 0.447, blue: 0.698), Color(red: 0.902, green: 0.624, blue: 0)]

    var body: some View {
        Canvas { context, _ in
            drawGrid(context)
            var clipped = context
            clipped.clip(to: Path(frame.plot))
            if let band = display.band { drawBand(band, in: clipped) }
            if let band = overlay?.band { drawOverlayBand(band, in: clipped) }
            for (index, drawing) in frame.drawings.enumerated() {
                let colour = Self.segmentColours[index % Self.segmentColours.count]
                if let low = drawing.low, let high = drawing.high {
                    clipped.fill(errorBand(low: low, high: high, start: drawing.startColumn), with: .color(colour.opacity(0.22)))
                }
                clipped.stroke(line(drawing.flux, start: drawing.startColumn), with: .color(colour), lineWidth: 1)
            }
            if let overlay { drawOverlay(overlay, in: clipped) }
            drawLines(in: clipped)
            drawMarks(in: clipped)
            drawAxes(context)
            // Its key only while some of it is in sight (plan 61 T2).
            if let overlay, overlay.isInView(frame.xRange) { drawOverlayKey(overlay, in: context) }
        }
    }

    /// The overlay's band: tinted, its edges dashed.
    private func drawOverlayBand(_ band: ClosedRange<Double>, in context: GraphicsContext) {
        let a = frame.px(band.lowerBound), b = frame.px(band.upperBound)
        context.fill(Path(CGRect(x: a, y: frame.plot.minY, width: max(1, b - a), height: frame.plot.height)),
                     with: .color(Self.overlayInk.opacity(0.10)))
        for edge in [a, b] {
            var line = Path()
            line.move(to: CGPoint(x: edge, y: frame.plot.minY))
            line.addLine(to: CGPoint(x: edge, y: frame.plot.maxY))
            context.stroke(line, with: .color(Self.overlayInk.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        }
    }

    /// The overlay's series over the data, a point per value, in order along the axis.
    private func drawOverlay(_ overlay: SpecPlotOverlay, in context: GraphicsContext) {
        guard overlay.x.count > 1 else { return }
        var path = Path()
        for (index, (x, y)) in zip(overlay.x, overlay.y).enumerated() {
            let point = CGPoint(x: frame.px(x), y: frame.py(y))
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        context.stroke(path, with: .color(Self.overlayInk), lineWidth: 1.6)
    }

    /// The key: what the blue line and the tint are.
    private func drawOverlayKey(_ overlay: SpecPlotOverlay, in context: GraphicsContext) {
        let origin = CGPoint(x: frame.plot.minX + 8, y: frame.plot.minY + 8)
        var sample = Path()
        sample.move(to: CGPoint(x: origin.x, y: origin.y + 6))
        sample.addLine(to: CGPoint(x: origin.x + 18, y: origin.y + 6))
        if overlay.x.count > 1 { context.stroke(sample, with: .color(Self.overlayInk), lineWidth: 1.6) } else {
            context.fill(Path(CGRect(x: origin.x, y: origin.y, width: 18, height: 12)), with: .color(Self.overlayInk.opacity(0.25)))
        }
        context.draw(Text(overlay.band == nil ? overlay.label : String(localized: "\(overlay.label), its band tinted"))
                        .font(look.mark).foregroundColor(look.text),
                     at: CGPoint(x: origin.x + 24, y: origin.y + 6), anchor: .leading)
    }

    /// Bands shaded full height, lines dashed, with their labels in rows at
    /// the top so none is written over another; labels where they were put;
    /// the one picked out drawn heavier, the ones not looked for faint.
    private func drawMarks(in context: GraphicsContext) {
        let unit = frame.spectralUnit
        let placed = marks.compactMap { mark in SpectralMarks.span(of: mark, in: unit).map { (mark: mark, span: $0) } }
        var headed: [(mark: Mark, x: CGFloat, text: GraphicsContext.ResolvedText)] = []
        /// Labels written at their mark's place: a figure moves them apart (`MarkLabelLayout.apart`).
        var pointed: [(point: CGPoint, ink: Color, text: GraphicsContext.ResolvedText)] = []
        for (mark, span) in placed {
            let faint = dimmed.contains(mark.id)
            let ink = Self.ink(mark).opacity(faint ? 0.25 : 1)
            let selected = mark.id == selectedMark
            let a = frame.px(span.lowerBound), b = frame.px(span.upperBound)
            let label = Text(mark.text).font(look.mark.weight(selected ? .bold : .regular)).foregroundColor(ink)
            switch mark.kind {
            case .band:
                let rect = CGRect(x: a, y: frame.plot.minY, width: max(1, b - a), height: frame.plot.height)
                context.fill(Path(rect), with: .color(ink.opacity(selected ? 0.26 : 0.14)))
                context.stroke(Path(rect), with: .color(ink.opacity(0.7)), lineWidth: selected ? 1.5 : 0.75)
                if !faint, !mark.text.isEmpty { headed.append((mark, a + 3, context.resolve(label))) }
            case .line:
                var path = Path()
                path.move(to: CGPoint(x: a, y: frame.plot.minY))
                path.addLine(to: CGPoint(x: a, y: frame.plot.maxY))
                context.stroke(path, with: .color(ink), style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: [4, 3]))
                if !faint, !mark.text.isEmpty { headed.append((mark, a + 3, context.resolve(label))) }
            default:
                let metres = mark.anchor.x
                let flux = FluxUnit.convert(mark.anchor.y, from: ownFluxUnit, to: frame.fluxUnit, atWavelength: metres) ?? mark.anchor.y
                let point = CGPoint(x: a, y: frame.py(flux))
                context.fill(Path(ellipseIn: CGRect(x: point.x - 2.5, y: point.y - 2.5, width: 5, height: 5)), with: .color(ink))
                if !faint, !mark.text.isEmpty { pointed.append((point, ink, context.resolve(label))) }
            }
        }
        let size = CGSize(width: 400, height: 40)
        drawPointLabels(pointed, in: context, size: size)
        let rows = MarkLabelLayout.rows(headed.map { .init(x: $0.x, width: $0.text.measure(in: size).width,
                                                          first: $0.mark.id == selectedMark) }, rows: labelRows)
        for (label, row) in zip(headed, rows) {
            guard let row else { continue }
            context.draw(label.text, at: CGPoint(x: label.x, y: frame.plot.minY + 3 + CGFloat(row) * Self.labelRow), anchor: .topLeading)
        }
    }

    /// Text and callout marks' words, beside their dot. On screen, where they were put —
    /// zooming parts them; in a figure, which cannot be zoomed, moved apart where they
    /// would be written over one another, a leader back to the dot (75-FIX-12).
    private func drawPointLabels(_ pointed: [(point: CGPoint, ink: Color, text: GraphicsContext.ResolvedText)],
                                 in context: GraphicsContext, size: CGSize) {
        let put = pointed.map { label -> CGRect in
            let measured = label.text.measure(in: size)
            return CGRect(x: label.point.x + 5, y: label.point.y - 3 - measured.height, width: measured.width, height: measured.height)
        }
        let dots = pointed.map { CGRect(x: $0.point.x - 2.5, y: $0.point.y - 2.5, width: 5, height: 5) }
        let boxes = look.everyLabel ? MarkLabelLayout.apart(put, within: frame.plot, avoiding: dots) : put
        for (label, (box, was)) in zip(pointed, zip(boxes, put)) {
            if box != was {
                // To the word's nearer bottom or top corner, so it is seen on a figure (the retest saw none).
                var leader = Path()
                leader.move(to: label.point)
                leader.addLine(to: CGPoint(x: box.minX - 1, y: box.midY < label.point.y ? box.maxY : box.minY))
                context.stroke(leader, with: .color(label.ink.opacity(0.85)), lineWidth: 0.9)
            }
            context.draw(label.text, at: CGPoint(x: box.minX, y: box.maxY), anchor: .bottomLeading)
        }
    }

    /// The listed lines, dotted, their names in rows from the bottom of the
    /// plot so the marks' names keep the top.
    private func drawLines(in context: GraphicsContext) {
        var named: [(x: CGFloat, text: GraphicsContext.ResolvedText)] = []
        for line in lines where frame.xRange.contains(line.x) {
            let x = frame.px(line.x)
            var path = Path()
            path.move(to: CGPoint(x: x, y: frame.plot.minY))
            path.addLine(to: CGPoint(x: x, y: frame.plot.maxY))
            context.stroke(path, with: .color(Self.listInk.opacity(0.85)), style: StrokeStyle(lineWidth: 0.9, dash: [1.5, 2.5]))
            named.append((x + 3, context.resolve(Text(line.name).font(look.mark).foregroundColor(Self.listInk))))
        }
        let size = CGSize(width: 400, height: 40)
        let rows = MarkLabelLayout.rows(named.map { .init(x: $0.x, width: $0.text.measure(in: size).width) }, rows: labelRows)
        for (label, row) in zip(named, rows) {
            guard let row else { continue }
            context.draw(label.text, at: CGPoint(x: label.x, y: frame.plot.maxY - 3 - CGFloat(row) * Self.labelRow), anchor: .bottomLeading)
        }
    }

    private func drawGrid(_ context: GraphicsContext) {
        var grid = Path()
        for tick in frame.xAxis.ticks { let x = frame.px(tick); grid.move(to: CGPoint(x: x, y: frame.plot.minY)); grid.addLine(to: CGPoint(x: x, y: frame.plot.maxY)) }
        for tick in frame.yAxis.ticks { let y = frame.py(tick); grid.move(to: CGPoint(x: frame.plot.minX, y: y)); grid.addLine(to: CGPoint(x: frame.plot.maxX, y: y)) }
        context.stroke(grid, with: .color(look.grid), lineWidth: 0.5)
    }

    private func drawBand(_ band: ClosedRange<Double>, in context: GraphicsContext) {
        let a = frame.px(band.lowerBound), b = frame.px(band.upperBound)
        context.fill(Path(CGRect(x: a, y: frame.plot.minY, width: max(1, b - a), height: frame.plot.height)),
                     with: .color(.yellow.opacity(0.16)))
    }

    private func drawAxes(_ context: GraphicsContext) {
        var box = Path()
        box.addRect(frame.plot)
        context.stroke(box, with: .color(look.frame), lineWidth: 0.75)
        for tick in frame.xAxis.ticks {
            context.draw(Text(frame.xAxis.label(tick)).font(look.tick).foregroundColor(look.text),
                         at: CGPoint(x: frame.px(tick), y: frame.plot.maxY + 3), anchor: .top)
        }
        for tick in frame.yAxis.ticks {
            context.draw(Text(frame.yAxis.label(tick)).font(look.tick).foregroundColor(look.text),
                         at: CGPoint(x: frame.plot.minX - 4, y: frame.py(tick)), anchor: .trailing)
        }
        context.draw(Text(frame.xTitle).font(look.title).foregroundColor(look.text),
                     at: CGPoint(x: frame.plot.midX, y: frame.size.height - 2), anchor: .bottom)
        var vertical = context
        vertical.translateBy(x: 10, y: frame.plot.midY)
        vertical.rotate(by: .degrees(-90))
        vertical.draw(Text(frame.yTitle).font(look.title).foregroundColor(look.text), at: .zero, anchor: .center)
    }

    /// The flux: every point when few, else a stroke per column from its
    /// lowest to its highest value, joined column to column. NaN breaks it.
    private func line(_ rendering: SeriesEnvelope.Rendering, start: CGFloat) -> Path {
        var path = Path()
        switch rendering {
        case .points(let points):
            var down = false
            for p in points {
                guard p.y.isFinite else { down = false; continue }
                let point = CGPoint(x: frame.px(p.x), y: frame.py(p.y))
                if down { path.addLine(to: point) } else { path.move(to: point); down = true }
            }
        case .columns(let columns):
            var previous: CGPoint?
            for (i, column) in columns.enumerated() {
                guard let column else { previous = nil; continue }
                let x = frame.plot.minX + start + CGFloat(i) + 0.5
                if let previous { path.move(to: previous); path.addLine(to: CGPoint(x: x, y: frame.py(column.first))) }
                let top = frame.py(column.high), bottom = frame.py(column.low)
                path.move(to: CGPoint(x: x, y: top))
                path.addLine(to: CGPoint(x: x, y: max(bottom, top + 0.5)))
                previous = CGPoint(x: x, y: frame.py(column.last))
            }
        }
        return path
    }

    /// The ±1σ band: per column from the lowest flux − σ to the highest flux
    /// + σ; between points, a shape along both edges, broken at gaps.
    private func errorBand(low: SeriesEnvelope.Rendering, high: SeriesEnvelope.Rendering, start: CGFloat) -> Path {
        var path = Path()
        switch (low, high) {
        case (.columns(let lows), .columns(let highs)):
            for (i, (l, h)) in zip(lows, highs).enumerated() {
                guard let l, let h else { continue }
                let x = frame.plot.minX + start + CGFloat(i)
                let top = frame.py(h.high), bottom = frame.py(l.low)
                path.addRect(CGRect(x: x, y: top, width: 1, height: max(0.5, bottom - top)))
            }
        case (.points(let lows), .points(let highs)):
            var run: [(CGFloat, CGFloat, CGFloat)] = []
            func close() {
                guard run.count > 1 else { run = []; return }
                path.move(to: CGPoint(x: run[0].0, y: run[0].1))
                for p in run.dropFirst() { path.addLine(to: CGPoint(x: p.0, y: p.1)) }
                for p in run.reversed() { path.addLine(to: CGPoint(x: p.0, y: p.2)) }
                path.closeSubpath()
                run = []
            }
            for (l, h) in zip(lows, highs) {
                guard l.y.isFinite, h.y.isFinite else { close(); continue }
                run.append((frame.px(h.x), frame.py(h.y), frame.py(l.y)))
            }
            close()
        default: break
        }
        return path
    }
}

/// The pointer's line and what the spectrum is there; a band being dragged.
private struct SpectrumCursorLayer: View {
    let frame: SpecPlotFrame
    let data: SpecPlotData
    let pointer: SpecPlotPointer
    /// The listed lines: the readout says how far the pointer is from the nearest.
    var lines = SpecLineOverlay.none

    var body: some View {
        Canvas { context, _ in
            if let dragging = pointer.dragging {
                context.fill(Path(CGRect(x: frame.plot.minX + dragging.lowerBound, y: frame.plot.minY,
                                         width: dragging.upperBound - dragging.lowerBound, height: frame.plot.height)),
                             with: .color(.yellow.opacity(0.25)))
            }
            guard let location = pointer.location, frame.plot.contains(location),
                  let point = data.nearest(to: frame.x(atColumn: location.x - frame.plot.minX)) else { return }
            var line = Path()
            let x = frame.px(point.x)
            line.move(to: CGPoint(x: x, y: frame.plot.minY))
            line.addLine(to: CGPoint(x: x, y: frame.plot.maxY))
            context.stroke(line, with: .color(.primary.opacity(0.45)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
            let dot = CGRect(x: x - 3, y: frame.py(point.flux) - 3, width: 6, height: 6)
            context.fill(Path(ellipseIn: dot), with: .color(.primary.opacity(0.8)))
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

/// The plot as VoiceOver and the audio graph read it: its axes, and the
/// spectrum sampled across the view.
struct SpectrumChartDescriptor: AXChartDescriptorRepresentable {
    let frame: SpecPlotFrame
    let title: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let x = AXNumericDataAxisDescriptor(title: frame.xTitle, range: frame.xRange.lowerBound...frame.xRange.upperBound,
                                            gridlinePositions: frame.xAxis.ticks) { $0.formatted(.number.precision(.significantDigits(6))) }
        let y = AXNumericDataAxisDescriptor(title: frame.yTitle, range: frame.yRange.lowerBound...frame.yRange.upperBound,
                                            gridlinePositions: frame.yAxis.ticks) { frame.yAxis.label($0) }
        var points: [AXDataPoint] = []
        for drawing in frame.drawings {
            switch drawing.flux {
            case .points(let values):
                points += values.filter { $0.y.isFinite }.map { AXDataPoint(x: $0.x, y: $0.y) }
            case .columns(let columns):
                let step = max(1, columns.count / 200)
                for i in stride(from: 0, to: columns.count, by: step) {
                    guard let column = columns[i] else { continue }
                    points.append(AXDataPoint(x: frame.x(atColumn: drawing.startColumn + CGFloat(i)), y: (column.low + column.high) / 2))
                }
            }
        }
        let series = AXDataSeriesDescriptor(name: title, isContinuous: true, dataPoints: Array(points.prefix(400)))
        return AXChartDescriptor(title: title, summary: nil, xAxis: x, yAxis: y, additionalAxes: [], series: [series])
    }
}
