// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Charts
import SwiftUI
import VerbinalKit

/// Photometry, drawn as an SED (plan 55 2.10): each band's flux density
/// with its σ, on log axes, the band named beside its point. A point at or
/// below zero has no place on a log axis: it is counted, not drawn.
struct SpecPhotometryPlot: View {
    @Environment(\.controlIDPrefix) private var idPrefix
    let photometry: SpecPhotometry

    private var drawn: [PhotometryTable.Point] { photometry.table.points.filter { $0.flux > 0 && $0.spectral > 0 } }

    var body: some View {
        let table = photometry.table
        let drawn = drawn
        let left = table.points.count - drawn.count
        // Both domains are given: on log axes of its own domains, Swift
        // Charts traps (EXC_BREAKPOINT) laying out the bands' annotations —
        // the app stopped on opening an SED (2026-11-10).
        let xDomain = Self.logDomain(drawn.map(\.spectral))
        let yDomain = Self.logDomain(drawn.flatMap { point in
            [point.flux, point.flux + (point.sigma ?? 0), point.flux - (point.sigma ?? 0)]
        })
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { space in
                chart(drawn, table: table, x: xDomain, y: yDomain,
                      below: Self.namedBelow(drawn.map { ($0.spectral, $0.flux, $0.band) }, x: xDomain, y: yDomain,
                                             plot: Self.plotArea(space.size)))
            }
            .padding(12)
            if left > 0 {
                Text(String(localized: "\(left) points at or below zero are not drawn on log axes."))
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 12)
            }
        }
        .padding(.bottom, 8)
        .pointableArea("\(idPrefix).sed", label: String(localized: "SED"))
    }

    /// The SED on its log axes, each band named above its point or, where
    /// that is crowded, below.
    private func chart(_ drawn: [PhotometryTable.Point], table: PhotometryTable, x xDomain: ClosedRange<Double>,
                       y yDomain: ClosedRange<Double>, below: Set<Int>) -> some View {
        Chart {
            ForEach(Array(drawn.enumerated()), id: \.offset) { index, point in
                if let sigma = point.sigma, point.flux - sigma > 0, (point.flux + sigma).isFinite {
                    RuleMark(x: .value("x", point.spectral),
                             yStart: .value("low", point.flux - sigma), yEnd: .value("high", point.flux + sigma))
                        .foregroundStyle(.secondary)
                }
                PointMark(x: .value("x", point.spectral), y: .value("flux", point.flux))
                    .symbolSize(40)
                    .foregroundStyle(Color.accentColor)
                    .annotation(position: below.contains(index) ? .bottom : .top, spacing: 4) {
                        if let band = point.band { Text(band).font(.caption2).foregroundStyle(.secondary) }
                    }
            }
        }
        .chartXScale(domain: xDomain, type: .log)
        .chartYScale(domain: yDomain, type: .log)
        .chartXAxis { AxisMarks(values: Self.logTicks(xDomain)) }
        .chartYAxis { AxisMarks(position: .leading, values: Self.logTicks(yDomain)) }
        .chartXAxisLabel(position: .bottom, alignment: .center) { Text(SpecAxisNames.title(table.spectralUnit)) }
        .chartYAxisLabel(position: .leading) { Text(String(localized: "Flux density (\(table.fluxUnit.label))")) }
        .accessibilityLabel(Text(String(localized: "The SED: \(drawn.count) bands")))
    }

    /// A log axis's domain: the positive values' least to greatest, widened
    /// by a tenth of a decade — or 8 % of the span when wider — each way, so
    /// a point and its band's name are never on the edge. With none
    /// positive, a decade: never zero. Held to finite positive numbers at
    /// the ends of what a `Double` holds, where the widening runs off.
    static func logDomain(_ values: [Double]) -> ClosedRange<Double> {
        let positive = values.filter { $0 > 0 && $0.isFinite }
        guard let least = positive.min(), let greatest = positive.max() else { return 1...10 }
        let low = log10(least), high = log10(greatest)
        let pad = max(0.1, (high - low) * 0.08)
        let most = Double.greatestFiniteMagnitude
        let bottom = min(max(pow(10, low - pad), Double.leastNormalMagnitude), most / 10)
        return bottom...min(max(pow(10, high + pad), bottom * 10), most)
    }

    /// Where a log axis is read: 1, 2 and 5 of each decade in the domain —
    /// only the decades' 1 when it spans more than four, and every digit
    /// when the domain holds fewer than three of those.
    static func logTicks(_ domain: ClosedRange<Double>) -> [Double] {
        guard domain.lowerBound > 0, domain.upperBound > domain.lowerBound, domain.upperBound.isFinite else { return [] }
        let first = Int(floor(log10(domain.lowerBound))), last = Int(ceil(log10(domain.upperBound)))
        func ticks(_ digits: [Double]) -> [Double] {
            (first...last).flatMap { decade in digits.map { $0 * pow(10, Double(decade)) } }.filter(domain.contains)
        }
        if last - first > 4 { return ticks([1]) }
        let read = ticks([1, 2, 5])
        return read.count >= 3 ? read : ticks([1, 2, 3, 4, 5, 6, 7, 8, 9])
    }

    /// A band's name as drawn: caption2, its spacing from its point, and
    /// the point's symbol — in points.
    static let nameHeight: CGFloat = 12
    static let nameGap: CGFloat = 8
    static let symbol: CGFloat = 8
    static func nameWidth(_ words: String) -> CGFloat { CGFloat(words.count) * 5.6 + 4 }

    /// The plot inside the chart: its size less the axes' values and titles.
    static func plotArea(_ chart: CGSize) -> CGSize {
        CGSize(width: max(1, chart.width - 64), height: max(1, chart.height - 48))
    }

    /// Where `value` lies along a log axis of `length` points.
    private static func along(_ value: Double, _ domain: ClosedRange<Double>, _ length: CGFloat) -> CGFloat {
        // Differences of logs: the quotients overflow on a domain hundreds of decades wide.
        CGFloat((log10(value) - log10(domain.lowerBound)) / (log10(domain.upperBound) - log10(domain.lowerBound))) * length
    }

    /// The frame of a point's name, above or below it, in the plot's points
    /// (y up).
    static func nameFrame(_ point: (spectral: Double, flux: Double, band: String?), below: Bool,
                          x: ClosedRange<Double>, y: ClosedRange<Double>, plot: CGSize) -> CGRect? {
        guard let band = point.band, point.spectral > 0, point.flux > 0 else { return nil }
        let at = CGPoint(x: along(point.spectral, x, plot.width), y: along(point.flux, y, plot.height))
        let width = nameWidth(band)
        let bottom = below ? at.y - nameGap - nameHeight : at.y + nameGap
        return CGRect(x: at.x - width / 2, y: bottom, width: width, height: nameHeight)
    }

    /// Which points' band names go below them, by index (seen live,
    /// 2026-11-10: 2MASS J and H overlapping, then H below over Ks above).
    /// Along the axis, each name goes above its point unless that covers a
    /// name already placed, on either side, or another point; then below;
    /// with neither clear, the side covering less.
    static func namedBelow(_ points: [(spectral: Double, flux: Double, band: String?)],
                           x: ClosedRange<Double>, y: ClosedRange<Double>, plot: CGSize) -> Set<Int> {
        guard x.lowerBound > 0, y.lowerBound > 0 else { return [] }
        let symbols = points.indices.compactMap { index -> (Int, CGRect)? in
            let point = points[index]
            guard point.spectral > 0, point.flux > 0 else { return nil }
            let at = CGPoint(x: along(point.spectral, x, plot.width), y: along(point.flux, y, plot.height))
            return (index, CGRect(x: at.x - symbol / 2, y: at.y - symbol / 2, width: symbol, height: symbol))
        }
        var placed: [CGRect] = []
        var below: Set<Int> = []
        func covered(_ frame: CGRect, by index: Int) -> CGFloat {
            var sum: CGFloat = 0
            func add(_ other: CGRect) {
                let common = frame.intersection(other)
                if !common.isNull { sum += common.width * common.height }
            }
            for other in placed { add(other) }
            for symbol in symbols where symbol.0 != index { add(symbol.1) }
            return sum
        }
        let order = points.indices.sorted { points[$0].spectral < points[$1].spectral }
        for index in order {
            guard let above = nameFrame(points[index], below: false, x: x, y: y, plot: plot),
                  let under = nameFrame(points[index], below: true, x: x, y: y, plot: plot) else { continue }
            let (overAbove, overUnder) = (covered(above, by: index), covered(under, by: index))
            if overAbove > 0, overUnder < overAbove {
                below.insert(index)
                placed.append(under)
            } else {
                placed.append(above)
            }
        }
        return below
    }
}

#if os(macOS)
/// An image, until photometry mode's image pane draws it (5.1): what it is,
/// and FITS Viewer to look at it — never a dead end.
struct SpecImagePane: View {
    @Environment(\.controlIDPrefix) private var idPrefix
    @Environment(AppState.self) private var appState
    let image: SpecImage

    var body: some View {
        ContentUnavailableView {
            Label(image.title, systemImage: "photo")
        } description: {
            Text("An image, a source for photometry. Images are drawn here in photometry mode, to come; FITS Viewer shows it now.")
        } actions: {
            Button("Open in FITS Viewer") { appState.open(image.url, in: .astronomy(.fits)) }
                .pointable("\(idPrefix).image.openInFITS")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
#endif

/// The side pane's facts of an image or photometry, as a spectrum's.
struct SpecItemFacts: View {
    let rows: [(String, String)]
    let title: String
    let file: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold)).lineLimit(2)
                    Text(file).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
                    // By place: a table's several assumptions share one label.
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            Text(row.0).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                            Text(row.1).textSelection(.enabled)
                        }
                    }
                }
                .font(.callout)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func image(_ image: SpecImage) -> SpecItemFacts {
        let facts = image.facts
        var rows: [(String, String)] = [
            (String(localized: "Size"), "\(facts.width) × \(facts.height)"),
            (String(localized: "HDU"), facts.hduName.map { "\(facts.hdu) (\($0))" } ?? "\(facts.hdu)"),
        ]
        if let filter = facts.filter { rows.append((String(localized: "Filter"), filter)) }
        if let observed = facts.observed { rows.append((String(localized: "Observed"), observed)) }
        if let exposure = facts.exposureSeconds { rows.append((String(localized: "Exposure"), "\(NumberText.said(exposure)) s")) }
        if let instrument = SpecWords.instrument(facts.telescope, facts.instrument) {
            rows.append((String(localized: "Instrument"), instrument))
        }
        if let ra = facts.centreRA, let dec = facts.centreDec {
            rows.append((String(localized: "Centre"), "\(NumberText.said(ra))°, \(NumberText.said(dec))°"))
        } else {
            rows.append((String(localized: "Sky position"), String(localized: "None: it has no celestial WCS")))
        }
        if let scale = facts.pixelScale { rows.append((String(localized: "Pixel"), "\(NumberText.said(scale))″")) }
        return SpecItemFacts(rows: rows, title: image.title, file: image.url.lastPathComponent)
    }

    static func photometry(_ photometry: SpecPhotometry) -> SpecItemFacts {
        let table = photometry.table
        var rows: [(String, String)] = [
            (String(localized: "Points"), "\(table.points.count)"),
            (String(localized: "Read as"), table.detail),
            (String(localized: "Units"), "\(table.spectralUnit.label), \(table.fluxUnit.label)"),
        ]
        let bands = table.points.compactMap(\.band)
        if !bands.isEmpty { rows.append((String(localized: "Bands"), bands.joined(separator: ", "))) }
        switch table.magnitudes {
        case .said?, .overridden?: rows.append((String(localized: "Magnitudes"), String(localized: "AB — you said")))
        case .read?, .taken?: rows.append((String(localized: "Magnitudes"), String(localized: "AB — the table says")))
        case nil: break
        }
        for assumption in table.assumptions { rows.append((String(localized: "Assumed"), assumption)) }
        return SpecItemFacts(rows: rows, title: photometry.title, file: photometry.url.lastPathComponent)
    }
}
