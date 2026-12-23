// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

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
