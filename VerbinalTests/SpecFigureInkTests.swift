// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import XCTest
import VerbinalKit
@testable import Verbinal

/// What an exported figure draws, read from its pixels (the person, 2026-11-18: "labels, and selected
/// band are not visible in the export figure"): a mark's label, the band selected, and labels close
/// together — a figure is narrower than the screen and cannot be zoomed to part them.
@MainActor
final class SpecFigureInkTests: XCTestCase {
    private func model() async throws -> SpecViewerModel {
        let x = Array(stride(from: 6500.0, through: 6600, by: 0.5))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { 1 + 0.5 * exp(-pow(($0 - 6562.8) / 2, 2)) },
                                                            uncertainty: nil))
        var observation = Spectrum1D.Observation()
        observation.object = "HD 12345"
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .relative, segments: [segment],
                                                observation: observation, provenance: .init(reader: "test", hdu: nil, detail: "")))
        let model = SpecViewerModel(identity: { "vos:spectra/" + $0.lastPathComponent })
        model.add(spectrum, id: "s", name: "s", from: URL(fileURLWithPath: "/tmp/hd12345.fits"))
        try await model.waitForPlot()
        return model
    }

    /// How many of the figure's pixels `matches` says are of an ink.
    private func pixels(_ figure: SpecFigure, _ matches: (Double, Double, Double) -> Bool) throws -> Int {
        let renderer = ImageRenderer(content: figure)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        let width = image.width, height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return stride(from: 0, to: bytes.count, by: 4).filter { i in
            matches(Double(bytes[i]) / 255, Double(bytes[i + 1]) / 255, Double(bytes[i + 2]) / 255)
        }.count
    }

    /// The person's marks' vermillion.
    private func vermillion(_ r: Double, _ g: Double, _ b: Double) -> Bool { r > 0.7 && g > 0.25 && g < 0.5 && b < 0.15 }

    func testAMarksLabelIsWrittenOnTheZoomedFigure() async throws {
        let model = try await model()
        model.show(6550...6575)
        let bare = try XCTUnwrap(SpectralMarks.line(at: 6562.8, unit: .angstroms, text: "", author: .user, id: "m1"))
        let named = try XCTUnwrap(SpectralMarks.line(at: 6562.8, unit: .angstroms, text: "Hα WWWWWW", author: .user, id: "m1"))
        let line = try pixels(SpecFigure.make(model: model, region: .view, marks: [bare], style: FigureStyle()), vermillion)
        let labelled = try pixels(SpecFigure.make(model: model, region: .view, marks: [named], style: FigureStyle()), vermillion)
        XCTAssertGreaterThan(line, 0, "the line is drawn")
        XCTAssertGreaterThan(labelled, line + 40, "and its label beside it")
    }

    func testTheBandSelectedIsDrawnOnTheFigure() async throws {
        let model = try await model()
        model.show(6550...6575)
        // The band's tint on white: a pale yellow, never white or the grid's grey.
        func tint(_ r: Double, _ g: Double, _ b: Double) -> Bool { r > 0.95 && g > 0.9 && b > 0.7 && b < 0.93 && r - b > 0.06 }
        let without = try pixels(SpecFigure.make(model: model, region: .view, marks: [], style: FigureStyle()), tint)
        model.display.band = 6560...6565
        let with = try pixels(SpecFigure.make(model: model, region: .view, marks: [], style: FigureStyle()), tint)
        XCTAssertGreaterThan(with, without + 10_000, "a fifth of the plot tinted: \(without) → \(with)")
    }

    /// Eight labels 12 points apart: three rows hold a few on screen, where the person zooms to part
    /// them; a figure's rows hold every one.
    func testLabelsCloseTogetherAreEachWrittenInAFigure() {
        let labels = (0..<8).map { MarkLabelLayout.Label(x: CGFloat($0) * 12, width: 40) }
        let plot = SpecFigure.plotSize.height - SpecPlotFrame.margins.top - SpecPlotFrame.margins.bottom
        let screen = MarkLabelLayout.rows(labels, rows: SpectrumPlotLayer.labelRows(plotHeight: plot, everyLabel: false))
        let figure = MarkLabelLayout.rows(labels, rows: SpectrumPlotLayer.labelRows(plotHeight: plot, everyLabel: true))
        XCTAssertTrue(screen.contains(nil), "on screen, some wait for a zoom")
        XCTAssertFalse(figure.contains(nil), "a figure writes each: \(figure)")
        XCTAssertTrue(SpectrumPlotLayer.Look.figure(FigureStyle()).everyLabel)
        XCTAssertFalse(SpectrumPlotLayer.Look.screen.everyLabel)
    }

    /// 75-FIX-12, the retest: in the figure itself, three text marks 1 Å apart in a 25 Å view
    /// leave as much word ink as three far apart. Piled, they share their pixels: "qa74qa74qa74 c",
    /// then two still touching on one line.
    func testCloseTextMarksAreWrittenApartInTheFigure() async throws {
        let model = try await model()
        model.show(6550...6575)
        func marks(_ step: Double) throws -> [Mark] {
            try ["a", "b", "c"].enumerated().map { index, word in
                try XCTUnwrap(SpectralMarks.label(at: 6555 + Double(index) * step, flux: 1.2, unit: .angstroms,
                                                  text: "qa74 \(word)", author: .user, id: "t\(index)", callout: false))
            }
        }
        let close = try pixels(SpecFigure.make(model: model, region: .view, marks: marks(1), style: FigureStyle()), vermillion)
        let far = try pixels(SpecFigure.make(model: model, region: .view, marks: marks(7), style: FigureStyle()), vermillion)
        XCTAssertGreaterThan(far, 100, "the words are drawn")
        XCTAssertGreaterThanOrEqual(Double(close), 0.95 * Double(far), "none written over another: \(close) close, \(far) far apart")
    }

    /// 75-FIX-12: three text marks 2 Å apart, in a 60 Å view, read "qa74qa74qa74" in a figure.
    /// Words written at a mark's place are moved apart, each clear of the others, inside the plot.
    func testWordsAtTheirMarksAreMovedApartInAFigure() {
        let plot = CGRect(x: 60, y: 20, width: 600, height: 300)
        let put = [0, 1, 2].map { CGRect(x: 300 + CGFloat($0) * 20, y: 150, width: 34, height: 13) }
        let apart = MarkLabelLayout.apart(put, within: plot)
        XCTAssertEqual(apart.count, 3)
        for i in apart.indices {
            XCTAssertTrue(plot.contains(apart[i]), "inside the plot: \(apart[i])")
            XCTAssertEqual(apart[i].minX, put[i].minX, "beside its own mark")
            for j in apart.indices where j > i { XCTAssertFalse(apart[i].intersects(apart[j]), "\(apart[i]) and \(apart[j])") }
        }
        XCTAssertEqual(apart[2], put[2], "the rightmost stays where it was put; the others move clear of its words")
        let alone = [CGRect(x: 100, y: 100, width: 30, height: 13), CGRect(x: 400, y: 100, width: 30, height: 13)]
        XCTAssertEqual(MarkLabelLayout.apart(alone, within: plot), alone, "words already apart stay put")
        // The retest's figure: "qa74 a" and "qa74 c" 6.5 points apart on one line, a space, read as
        // one string. Words on one line stand two characters apart, or move.
        let oneString = [CGRect(x: 100, y: 100, width: 36, height: 13), CGRect(x: 142.5, y: 100, width: 36, height: 13)]
        let parted = MarkLabelLayout.apart(oneString, within: plot)
        XCTAssertTrue(parted[0].minY != parted[1].minY, "a line apart: \(parted)")
        // Nor over a mark's dot: the retest's render wrote "qa74 b" across c's.
        let dots = [CGRect(x: 97.5, y: 115.5, width: 5, height: 5), CGRect(x: 118.5, y: 115.5, width: 5, height: 5),
                    CGRect(x: 139.5, y: 115.5, width: 5, height: 5)]
        let words = dots.map { CGRect(x: $0.midX + 5, y: $0.midY - 16, width: 36, height: 13) }
        let kept = MarkLabelLayout.apart(words, within: plot, avoiding: dots)
        for word in kept { XCTAssertFalse(dots.contains { $0.intersects(word) }, "\(word) over a dot") }
        // Nor across a leader, nor a leader across a word: on the third retest the leaders ran up
        // through the words below them, and read as strokes of them, not as leaders.
        var leaders = 0
        for i in kept.indices {
            guard let leader = MarkLabelLayout.leader(from: words[i], to: kept[i]) else { continue }
            leaders += 1
            for j in kept.indices where j != i {
                XCTAssertFalse(kept[j].intersects(leader), "the leader of \(i) crosses word \(j): \(leader) \(kept[j])")
            }
        }
        XCTAssertGreaterThan(leaders, 0, "a word moved has a leader: none was looked at")
        XCTAssertNil(MarkLabelLayout.leader(from: words[2], to: kept[2]), "the rightmost needs none")
        let spaced = [CGRect(x: 100, y: 100, width: 36, height: 13), CGRect(x: 150, y: 100, width: 36, height: 13)]
        XCTAssertEqual(MarkLabelLayout.apart(spaced, within: plot), spaced, "14 points apart is apart")
        let atTheTop = [CGRect(x: 100, y: 21, width: 40, height: 13), CGRect(x: 110, y: 21, width: 40, height: 13)]
        let moved = MarkLabelLayout.apart(atTheTop, within: plot)
        XCTAssertFalse(moved[0].intersects(moved[1]))
        XCTAssertEqual(moved[1], atTheTop[1], "the rightmost stays")
        XCTAssertGreaterThan(moved[0].minY, moved[1].minY, "the other below, when there is no room above")
    }
}
