// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import CoreGraphics
import Accelerate

/// CPU-based FITS rendering engine.
/// Uses vDSP and vForce for the vectorized stretch.
public enum FITSRenderEngine {

    /// Render pixel data to a CGImage with the given parameters.
    public static func render(
        pixels: [Float],
        width: Int,
        height: Int,
        params: FITSRenderParams
    ) -> CGImage? {
        let (count, countOverflow) = width.multipliedReportingOverflow(by: height)
        // vForce counts in 32 bits.
        guard width > 0, height > 0, !countOverflow, count <= Int(Int32.max), pixels.count >= count else { return nil }

        let minCut = params.minCut
        let maxCut = params.maxCut
        let range = maxCut - minCut
        guard range > 0, range.isFinite else { return nil }

        // Step 1: NaN/Inf (masked regions, as in HST drizzled images) to the
        // floor, then normalize + clamp to [0,1]
        var normalized = [Float](repeating: 0, count: count)
        var bitmap = Data(count: count * 4)
        let colormap = buildColormap(params.colormap)

        normalized.withUnsafeMutableBufferPointer { buffer in
            guard let data = buffer.baseAddress else { return }
            for i in 0..<count {
                data[i] = pixels[i].isFinite ? pixels[i] : minCut
            }
            // In place through one pointer: an array passed as input and
            // inout at once is copied on each call.
            var negMin = -minCut
            vDSP_vsadd(data, 1, &negMin, data, 1, vDSP_Length(count))
            var invRange = 1.0 / range
            vDSP_vsmul(data, 1, &invRange, data, 1, vDSP_Length(count))
            var lo: Float = 0, hi: Float = 1
            vDSP_vclip(data, 1, &lo, &hi, data, 1, vDSP_Length(count))

            // Step 2: Apply stretch (vectorized)
            applyStretchInPlace(data, count: count, mode: params.stretch)

            // Step 3: Apply the colormap, bottom row first
            bitmap.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) in
                for y in 0..<height {
                    let srcRow = height - 1 - y
                    for x in 0..<width {
                        let val = data[srcRow * width + x]
                        let lutIdx = val.isFinite ? min(Int(val * 255), 255) : 0
                        let color = colormap[max(lutIdx, 0)]
                        let dstIdx = (y * width + x) * 4
                        out[dstIdx + 0] = color.r
                        out[dstIdx + 1] = color.g
                        out[dstIdx + 2] = color.b
                        out[dstIdx + 3] = 255
                    }
                }
            }
        }

        guard let provider = CGDataProvider(data: bitmap as CFData) else { return nil }
        return CGImage(
            width: width, height: height,
            bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent
        )
    }

    // MARK: - Vectorized Stretch Functions

    private static func applyStretchInPlace(_ data: UnsafeMutablePointer<Float>, count: Int, mode: FITSRenderParams.StretchMode) {
        var n = Int32(count)
        switch mode {
        case .linear:
            break // already normalized
        case .log:
            // log10(1 + 9*x) / log10(10) = log10(1 + 9*x)
            var nine: Float = 9
            var one: Float = 1
            vDSP_vsmsa(data, 1, &nine, &one, data, 1, vDSP_Length(count)) // data = 9*data + 1
            vvlog10f(data, data, &n) // data = log10(data)
        case .sqrt:
            vvsqrtf(data, data, &n)
        case .squared:
            vDSP_vsq(data, 1, data, 1, vDSP_Length(count))
        case .asinh:
            // asinh(10*x) / asinh(10)
            var ten: Float = 10
            vDSP_vsmul(data, 1, &ten, data, 1, vDSP_Length(count)) // data = 10*data
            vvasinhf(data, data, &n)
            var divisor = asinhf(10)
            vDSP_vsdiv(data, 1, &divisor, data, 1, vDSP_Length(count))
        }
    }

    // MARK: - Colormaps (256-entry LUTs)

    private struct RGB {
        let r: UInt8
        let g: UInt8
        let b: UInt8
    }

    private static func buildColormap(_ type: FITSRenderParams.ColormapType) -> [RGB] {
        (0..<256).map { i in
            let c = colormapColor(Float(i) / 255.0, type)
            return RGB(r: c.0, g: c.1, b: c.2)
        }
    }

    /// 256-entry RGBA colormap LUT (4 bytes/entry, alpha = 255). Public so the
    /// cube viewer's Metal volume renderer can build its colormap texture from
    /// the *same* ramps the 2D/slice renderer uses — one source of truth, so
    /// slice and volume modes always agree on color.
    public static func colormapRGBA(_ type: FITSRenderParams.ColormapType) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 256 * 4)
        for i in 0..<256 {
            let c = colormapColor(Float(i) / 255.0, type)
            out[i * 4 + 0] = c.0
            out[i * 4 + 1] = c.1
            out[i * 4 + 2] = c.2
            out[i * 4 + 3] = 255
        }
        return out
    }

    /// Single source of truth for the colormap ramps, shared by `buildColormap`
    /// (CPU slice render) and `colormapRGBA` (GPU volume texture).
    private static func colormapColor(_ t: Float, _ type: FITSRenderParams.ColormapType) -> (UInt8, UInt8, UInt8) {
        switch type {
        case .grayscale:
            let v = UInt8(t * 255)
            return (v, v, v)
        case .inverted:
            let v = UInt8((1 - t) * 255)
            return (v, v, v)
        case .heat:
            let r = UInt8(min(t * 3, 1) * 255)
            let g = UInt8(max(min(t * 3 - 1, 1), 0) * 255)
            let b = UInt8(max(min(t * 3 - 2, 1), 0) * 255)
            return (r, g, b)
        case .cool:
            return (UInt8(t * 255), UInt8((1 - t) * 255), 255)
        case .viridis: return perceptual(PerceptualColormaps.viridis, t)
        case .inferno: return perceptual(PerceptualColormaps.inferno, t)
        case .magma:   return perceptual(PerceptualColormaps.magma, t)
        case .plasma:  return perceptual(PerceptualColormaps.plasma, t)
        }
    }

    /// Entry of an exact 256-entry matplotlib table nearest to `t` in [0, 1].
    private static func perceptual(_ table: [UInt8], _ t: Float) -> (UInt8, UInt8, UInt8) {
        PerceptualColormaps.rgb(table, Int((max(0, min(1, t)) * 255).rounded()))
    }
}
