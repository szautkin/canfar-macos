// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Editable opacity transfer function: control points (value ∈ [0,1] →
/// alpha ∈ [0,1]) the volume renderer samples. Drag points to reshape the curve;
/// the two endpoints are pinned in value and move only in alpha.
struct TransferFunctionEditor: View {
    @Binding var points: [SIMD2<Float>]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let sorted = points.indices.sorted { points[$0].x < points[$1].x }

            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(.quaternary)

                // Filled area under the curve, level past the ends as the renderer samples it.
                Path { path in
                    guard let first = sorted.first, let last = sorted.last else { return }
                    path.move(to: CGPoint(x: 0, y: h))
                    path.addLine(to: CGPoint(x: 0, y: viewPoint(points[first], w: w, h: h).y))
                    for i in sorted {
                        path.addLine(to: viewPoint(points[i], w: w, h: h))
                    }
                    path.addLine(to: CGPoint(x: w, y: viewPoint(points[last], w: w, h: h).y))
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(Color.accentColor.opacity(0.25))

                // Curve line.
                Path { path in
                    guard let first = sorted.first else { return }
                    path.move(to: viewPoint(points[first], w: w, h: h))
                    for i in sorted.dropFirst() {
                        path.addLine(to: viewPoint(points[i], w: w, h: h))
                    }
                }
                .stroke(Color.accentColor, lineWidth: 1.5)

                // Draggable handles.
                ForEach(points.indices, id: \.self) { index in
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 10, height: 10)
                        .position(viewPoint(points[index], w: w, h: h))
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    points = Self.dragged(points, index, to: value.location, w: w, h: h)
                                }
                        )
                }
            }
        }
        .frame(height: 110)
    }

    private func viewPoint(_ p: SIMD2<Float>, w: CGFloat, h: CGFloat) -> CGPoint {
        CGPoint(x: CGFloat(p.x) * w, y: h * (1 - CGFloat(p.y)))
    }

    /// `points` with the one at `index` dragged to `location` in a w×h plot.
    /// The first and last keep their value, and the others stay between them.
    static func dragged(_ points: [SIMD2<Float>], _ index: Int, to location: CGPoint,
                        w: CGFloat, h: CGFloat) -> [SIMD2<Float>] {
        // The curve may have been replaced, by an assistant, during the drag.
        guard w > 0, h > 0, points.indices.contains(index) else { return points }
        var moved = points
        moved[index].y = Float(max(0, min(1, 1 - location.y / h)))
        if index != 0, index != points.count - 1 {
            moved[index].x = max(points[0].x, min(points[points.count - 1].x, Float(location.x / w)))
        }
        return moved
    }
}
