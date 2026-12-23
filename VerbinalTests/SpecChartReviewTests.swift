// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// What Spec's chart and panes must survive: a header's odd number, a view
/// with no height, a gesture's NaN, a choice that cannot be made.
@MainActor
final class SpecChartReviewTests: XCTestCase {
    private final class Chart: SpectrumChartModel {
        var display = SpecDisplay()
        var plotTool = SpecPlotTool.move
        var selectedSpectrum: Spectrum1D?
        var prepared = 0
        func refreshPlot() { prepared += 1 }
        init(_ spectrum: Spectrum1D) { selectedSpectrum = spectrum }
    }

    private func spectrum(unit: SpectralUnit = .nanometres) throws -> Spectrum1D {
        let x = Array(stride(from: 500.0, through: 600, by: 1))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { _ in 1 }))
        return try XCTUnwrap(Spectrum1D(spectralUnit: unit, fluxUnit: .relative, segments: [segment],
                                        observation: .init(), provenance: .init(reader: "test", hdu: nil, detail: "")))
    }

    func testAResolvingPowerThatIsNoNumberIsLeftOut() {
        for r in [Double.nan, .infinity, -.infinity, 1e300, -5, 0] {
            XCTAssertNil(SpecWords.resolvingPower(r), "\(r)")
        }
        XCTAssertEqual(SpecWords.resolvingPower(65_000.9), 65_000)
    }

    func testATelescopeAloneIsAnInstrument() {
        XCTAssertEqual(SpecWords.instrument("CFHT", nil), "CFHT")
        XCTAssertEqual(SpecWords.instrument("CFHT", "ESPaDOnS"), "CFHT · ESPaDOnS")
        XCTAssertNil(SpecWords.instrument(nil, ""))
    }

    func testAnOverlayCrossingTheViewKeepsItsKey() {
        let line = SpecPlotOverlay(label: "x", x: [400, 700], y: [1, 1], band: nil, said: "")
        XCTAssertTrue(line.isInView(520...530))
        XCTAssertFalse(line.isInView(710...720))
        XCTAssertFalse(SpecPlotOverlay(label: "x", x: [], y: [], band: nil, said: "").isInView(nil))
    }

    func testALogDomainAtTheEndsOfADoubleStaysARange() {
        for values in [[5e-324], [Double.greatestFiniteMagnitude], [5e-324, Double.greatestFiniteMagnitude]] {
            let domain = SpecPhotometryPlot.logDomain(values)
            XCTAssertGreaterThan(domain.lowerBound, 0)
            XCTAssertTrue(domain.upperBound.isFinite)
            XCTAssertGreaterThan(domain.upperBound, domain.lowerBound)
            XCTAssertFalse(SpecPhotometryPlot.logTicks(domain).isEmpty)
        }
    }

    func testAZoomThatIsNoNumberChangesNothing() throws {
        let chart = Chart(try spectrum())
        chart.display.xRange = 520...540
        chart.zoom(by: 0.5, around: .nan)
        chart.pan(by: .nan)
        XCTAssertEqual(chart.display.xRange, 520...540)
        chart.zoomFlux(by: 0.5, around: .nan, shown: 0...1)
        // A span lost in the last digit of the numbers around it.
        chart.zoomFlux(by: 1e-20, around: 1e6, shown: 1e6...(1e6 + 1))
        XCTAssertNil(chart.display.yRange)
    }

    func testAVelocityThatCannotBeChosenLeavesNoLine() throws {
        let rest = SpectralUnit.Velocity(rest: 5e-7, convention: .optical, offset: 0, frame: "observed")
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [-10, 0, 10], flux: [1, 1, 1], anyValue: true))
        let velocities = try XCTUnwrap(Spectrum1D(spectralUnit: .velocity(rest), fluxUnit: .relative, segments: [segment],
                                                  observation: .init(), provenance: .init(reader: "test", hdu: nil, detail: "")))
        let chart = Chart(velocities)
        let mark = try XCTUnwrap(SpectralMarks.line(at: 0, unit: .velocity(rest), text: "Hβ", author: .user, id: "m1"))
        XCTAssertFalse(chart.useVelocity(from: mark))
        XCTAssertNil(chart.display.velocityLine)
    }

    func testTheSameUnitAgainPreparesNothingAndKeepsTheFluxRange() throws {
        let chart = Chart(try spectrum())
        chart.display.yRange = 0...2
        chart.setSpectralUnit(nil)
        chart.setFluxUnit(nil)
        XCTAssertEqual(chart.prepared, 0)
        XCTAssertEqual(chart.display.yRange, 0...2)
    }

    func testAFluxRangeWithNoHeightIsNotDrawn() throws {
        let made = try XCTUnwrap(SpecPlotData.make(try spectrum(), sourceID: UUID(), choiceID: "a",
                                                   spectral: .nanometres, flux: .relative))
        var display = SpecDisplay()
        display.yRange = 3...3
        let frame = try XCTUnwrap(SpecPlotFrame(data: made, display: display, size: CGSize(width: 600, height: 400)))
        XCTAssertGreaterThan(frame.yRange.upperBound, frame.yRange.lowerBound)
        XCTAssertTrue(frame.py(1).isFinite)
    }

    func testALineInsideABandIsTheOneUnderThePointer() throws {
        let data = try XCTUnwrap(SpecPlotData.make(try spectrum(), sourceID: UUID(), choiceID: "a",
                                                   spectral: .nanometres, flux: .relative))
        let frame = try XCTUnwrap(SpecPlotFrame(data: data, display: SpecDisplay(), size: CGSize(width: 600, height: 400)))
        let band = try XCTUnwrap(SpectralMarks.band(520...580, unit: .nanometres, text: "", author: .user, id: "band"))
        let inner = try XCTUnwrap(SpectralMarks.band(540...560, unit: .nanometres, text: "", author: .user, id: "inner"))
        let line = try XCTUnwrap(SpectralMarks.line(at: 550, unit: .nanometres, text: "", author: .user, id: "line"))
        let label = try XCTUnwrap(SpectralMarks.label(at: 530, flux: 1, unit: .nanometres, text: "t", author: .user,
                                                      id: "label", callout: false))
        let marks = [band, inner, line, label]
        func at(_ x: Double, row: CGFloat) -> String? {
            SpectrumPlotLayer.mark(at: CGPoint(x: frame.px(x), y: row), among: marks, frame: frame, ownFluxUnit: .relative)?.id
        }
        XCTAssertEqual(at(550, row: 100), "line")
        XCTAssertEqual(at(545, row: 100), "inner", "the narrowest band")
        XCTAssertEqual(at(530, row: frame.py(1)), "label")
        XCTAssertEqual(at(530, row: frame.py(1) + 50), "band", "far above or below a dot is not on it")
        XCTAssertNil(at(590, row: 100))
    }
}
