// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Spec Viewer's plot (plan 55 tier 1.2): the spectrum prepared in the
/// display's units, the view moved and zoomed within it, units changed
/// without losing the view, and what a frame and the cursor read.
@MainActor
final class SpecViewerPlotTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-plot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    /// A Jy spectrum from 5000 to 6000 Å, with σ and a spike at 5500.
    private func opened() async throws -> SpecViewerModel {
        var text = "wavelength [Angstrom],flux (Jy),err\n"
        for i in 0...1000 {
            let w = 5000.0 + Double(i)
            text += "\(w),\(i == 500 ? 50.0 : 1.0 + 0.001 * Double(i % 7)),0.05\n"
        }
        let url = folder.appendingPathComponent("jy.csv")
        try Data(text.utf8).write(to: url)
        let model = SpecViewerModel(recentFiles: RecentFiles(key: "test.plot.\(UUID().uuidString)"), identity: { $0.path })
        _ = await model.open(url)
        try await waitForPlot(model)
        return model
    }

    private func waitForPlot(_ model: SpecViewerModel, unit: SpectralUnit? = nil) async throws {
        for _ in 0..<200 {
            if let plot = model.plot, unit == nil || plot.spectrum.spectralUnit == unit { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("the plot was not prepared")
    }

    func testTheSpectrumIsPreparedInItsOwnUnits() async throws {
        let model = try await opened()
        let plot = try XCTUnwrap(model.plot)
        XCTAssertEqual(plot.spectrum.spectralUnit, .angstroms)
        XCTAssertEqual(plot.spectrum.fluxUnit, .jansky)
        XCTAssertEqual(plot.fullRange, 5000...6000)
        XCTAssertNotNil(plot.segments.first?.low, "σ makes a band")
    }

    func testZoomAndPanStayWithinTheSpectrum() async throws {
        let model = try await opened()
        model.zoom(by: 0.5, around: 5500)
        XCTAssertEqual(model.display.xRange, 5250...5750)
        model.pan(by: 10)
        XCTAssertEqual(model.display.xRange, 5500...6000, "no further than the end")
        model.pan(by: -10)
        XCTAssertEqual(model.display.xRange, 5000...5500)
        model.zoom(by: 4, around: 5250)
        XCTAssertNil(model.display.xRange, "out past the whole is the whole")
        model.zoom(by: 0.1, around: 5100)
        model.fit()
        XCTAssertNil(model.display.xRange)
    }

    func testTheFluxZoomsAroundThePointerAndFitResetsIt() async throws {
        let model = try await opened()
        model.zoomFlux(by: 0.5, around: 1, shown: 0...2)
        XCTAssertEqual(model.display.yRange, 0.5...1.5)
        model.fit()
        XCTAssertNil(model.display.yRange, "Fit chooses the flux afresh")
    }

    func testChangingUnitsKeepsTheView() async throws {
        let model = try await opened()
        model.zoom(by: 0.5, around: 5500)
        model.display.band = 5400...5600
        model.setSpectralUnit(.nanometres)
        XCTAssertEqual(model.display.xRange?.lowerBound ?? 0, 525, accuracy: 1e-9)
        XCTAssertEqual(model.display.band?.upperBound ?? 0, 560, accuracy: 1e-9)
        try await waitForPlot(model, unit: .nanometres)
        model.setSpectralUnit(.gigahertz)
        let range = try XCTUnwrap(model.display.xRange)
        XCTAssertLessThan(range.lowerBound, range.upperBound, "a frequency range still ascends")
        XCTAssertEqual(range.upperBound, 299_792_458 / 5250e-10 / 1e9, accuracy: 1e-6)
    }

    /// Seen on screen: mJy chosen for an HST spectrum, then a normalized
    /// ESPaDOnS one selected — its plot stayed "Preparing" with the menu
    /// greyed out. A unit the spectrum cannot take falls back to its own.
    func testAUnitChosenForOneSourceDoesNotStrandAnother() async throws {
        let model = try await opened()
        model.setFluxUnit(.milliJansky)
        try await waitForPlot(model)
        let relative = folder.appendingPathComponent("normalized.csv")
        try Data("wave,flux\n5000,1\n5001,0.9\n5002,1\n".utf8).write(to: relative)
        _ = await model.open(relative)
        XCTAssertEqual(model.shownFluxUnit?.kind, .relative, "its own unit, not mJy")
        for _ in 0..<200 where model.plot?.sourceID != model.selected?.id { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.plot?.sourceID, model.selected?.id, "the plot is prepared, not stuck")
        model.selectedID = model.sources.first?.id
        XCTAssertEqual(model.shownFluxUnit, .milliJansky, "the first keeps its mJy")
    }

    func testFluxUnitsOfferedAreTheOnesItConvertsTo() async throws {
        let model = try await opened()
        XCTAssertEqual(model.fluxUnitChoices.first, .jansky)
        XCTAssertTrue(model.fluxUnitChoices.contains(.fLambdaCGS))
        XCTAssertTrue(model.fluxUnitChoices.contains(.abMagnitude))
    }

    func testAFrameReadsTheRangeWithoutTheSpike() async throws {
        let model = try await opened()
        let plot = try XCTUnwrap(model.plot)
        let frame = try XCTUnwrap(SpecPlotFrame(data: plot, display: model.display, size: CGSize(width: 800, height: 400)))
        XCTAssertLessThan(frame.yRange.upperBound, 5, "the 50 Jy spike does not flatten the spectrum")
        XCTAssertTrue(frame.xAxis.ticks.allSatisfy { (5000...6000).contains($0) })
        XCTAssertEqual(frame.x(atColumn: frame.px(5300) - frame.plot.minX), 5300, accuracy: 1e-9)
        XCTAssertEqual(frame.xTitle, "Wavelength (Å)")
        XCTAssertNil(SpecPlotFrame(data: plot, display: model.display, size: CGSize(width: 50, height: 40)), "no room, no frame")
    }

    func testTheCursorReadsTheNearestPoint() async throws {
        let model = try await opened()
        let point = try XCTUnwrap(model.plot?.nearest(to: 5500.3))
        XCTAssertEqual(point.x, 5500)
        XCTAssertEqual(point.flux, 50)
        XCTAssertEqual(point.sigma, 0.05)
    }
}
