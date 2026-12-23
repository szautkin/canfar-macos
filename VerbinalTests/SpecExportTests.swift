// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import XCTest
import VerbinalKit
@testable import Verbinal

/// Spec Viewer's Export (plan 55 tier 1.4, the person's ask of 2026-11-04:
/// as the FITS and Cube viewers', whole or a selection): what each region
/// is, the table in either units, the figure, and `export_spectrum`.
@MainActor
final class SpecExportTests: XCTestCase {
    private func model() throws -> SpecViewerModel {
        let x = Array(stride(from: 6500.0, through: 6600, by: 0.5))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { _ in 2e-26 }, uncertainty: x.map { _ in 1e-27 }))
        var observation = Spectrum1D.Observation()
        observation.object = "HD 12345"
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: try XCTUnwrap(FluxUnit.parse("W m-2 Hz-1")),
                                                segments: [segment], observation: observation,
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let model = SpecViewerModel(identity: { "vos:spectra/" + $0.lastPathComponent })
        model.add(spectrum, id: "s", name: "s", from: URL(fileURLWithPath: "/tmp/hd12345.fits"))
        return model
    }

    func testEachRegionIsAStretchOfTheAxisShown() throws {
        let model = try model()
        model.setSpectralUnit(.nanometres)
        XCTAssertNil(try SpecExport.range(.whole, model: model, marks: []))
        XCTAssertNil(try SpecExport.range(.view, model: model, marks: []), "all in view")
        model.show(655...657)
        XCTAssertEqual(try SpecExport.range(.view, model: model, marks: []), 655...657)
        XCTAssertThrowsError(try SpecExport.range(.band, model: model, marks: []), "no band selected")
        model.display.band = 656.0...656.5
        XCTAssertEqual(try SpecExport.range(.band, model: model, marks: []), 656.0...656.5)

        let line = try XCTUnwrap(SpectralMarks.line(at: 6562.8, unit: .angstroms, text: "Hα", author: .user, id: "m1"))
        let around = try XCTUnwrap(try SpecExport.range(.mark("m1"), model: model, marks: [line]))
        XCTAssertEqual(around.lowerBound, 656.28 * 0.995, accuracy: 1e-9, "±0.5 %: ±1,500 km/s")
        XCTAssertEqual(around.upperBound, 656.28 * 1.005, accuracy: 1e-9)
        let band = try XCTUnwrap(SpectralMarks.band(6560...6565, unit: .angstroms, text: "", author: .user, id: "m2"))
        let wide = try XCTUnwrap(try SpecExport.range(.mark("m2"), model: model, marks: [band]))
        XCTAssertEqual(wide.lowerBound, 655.5, accuracy: 1e-9, "the band's width again on each side: 6555–6570 Å")
        XCTAssertEqual(wide.upperBound, 657.0, accuracy: 1e-9)
        XCTAssertThrowsError(try SpecExport.range(.mark("gone"), model: model, marks: [band]))
    }

    func testTheDataIsWrittenInTheUnitsShownOrTheFiles() throws {
        let model = try model()
        model.setSpectralUnit(.nanometres)
        model.setFluxUnit(.milliJansky)
        model.display.band = 656.0...656.1
        let shown = try SpecExport.table(.band, model: model, marks: [], format: .ecsv, asFile: false)
        XCTAssertEqual(shown.points, 3, "656.00, 656.05 and 656.10 nm")
        XCTAssertTrue(shown.text.contains("{name: wavelength, unit: nm, datatype: float64}"), shown.text)
        XCTAssertTrue(shown.text.contains("{name: flux, unit: mJy, datatype: float64}"))
        XCTAssertTrue(shown.text.contains("#   object: HD 12345"))
        XCTAssertTrue(shown.text.contains("#   source: \"vos:spectra/hd12345.fits\""), "quoted for YAML")
        XCTAssertEqual(shown.name, "HD_12345_656-656.1nm")
        let read = try XCTUnwrap(SpectrumFile.read(data: Data(shown.text.utf8), url: URL(fileURLWithPath: "/tmp/x.ecsv")).first?.spectrum)
        XCTAssertEqual(read.segments[0].flux.first ?? 0, 2000, accuracy: 1e-9, "2e-26 W m⁻² Hz⁻¹ is 2,000 mJy")

        let own = try SpecExport.table(.band, model: model, marks: [], format: .csv, asFile: true)
        XCTAssertEqual(own.points, 3)
        // The file's unit, written from what it is (plan 59 1.1), and read back as it.
        XCTAssertTrue(own.text.hasPrefix("wavelength [Angstrom],flux [W / (m2 Hz)],uncertainty [W / (m2 Hz)]\n"), own.text)
        let back = try XCTUnwrap(SpectrumFile.read(data: Data(own.text.utf8), url: URL(fileURLWithPath: "/tmp/x.csv")).first?.spectrum)
        XCTAssertEqual(back.fluxUnit, FluxUnit.parse("W m-2 Hz-1"))
        XCTAssertEqual(own.name, "HD_12345_6560-6561Angstrom")
        model.display.band = 1...2
        XCTAssertThrowsError(try SpecExport.table(.band, model: model, marks: [], format: .csv, asFile: false), "nothing there")
    }

    func testTheFigureIsDrawnOfTheStretch() async throws {
        let model = try model()
        try await model.waitForPlot()
        let line = try XCTUnwrap(SpectralMarks.line(at: 6562.8, unit: .angstroms, text: "Hα", author: .user, id: "m1"))
        var style = FigureStyle()
        style.annotate = true
        let figure = try SpecFigure.make(model: model, region: .range(6550...6575), marks: [line], style: style)
        XCTAssertEqual(figure.title, "HD 12345")
        XCTAssertEqual(figure.file, "hd12345.fits")
        XCTAssertNotNil(figure.source, "where the spectrum came from")
        XCTAssertFalse(figure.made.isEmpty, "when it was made")
        let legend = Dictionary(uniqueKeysWithValues: figure.legend)
        XCTAssertEqual(legend[String(localized: "Region")], String(localized: "A stretch chosen"), "what of the spectrum it is")
        XCTAssertEqual(legend[String(localized: "Range")], "\(6550.0.formatted(SpecWords.place))–\(6575.0.formatted(SpecWords.place)) Å")
        XCTAssertEqual(legend[String(localized: "Points")], 51.formatted())
        XCTAssertEqual(legend[String(localized: "Marks")], "1")
        XCTAssertEqual(figure.display.xRange, 6550...6575)
        XCTAssertEqual(figure.marks.count, 1)
        let around = try SpecFigure.make(model: model, region: .mark("m1"), marks: [line], style: style)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: around.legend)[String(localized: "Region")], String(localized: "Around Hα"))
        XCTAssertTrue(FigureAttribution.text.hasPrefix("Exported from Verbinal"), FigureAttribution.text)
        let renderer = ImageRenderer(content: figure)
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(CGFloat(image.width), SpecFigure.plotSize.width)
        style.marks = false
        XCTAssertTrue(try SpecFigure.make(model: model, region: .whole, marks: [line], style: style).marks.isEmpty)
    }

    /// Plan 61 T3 and T2, changed by the person on 2026-11-18 ("labels, and selected band are not
    /// visible in the export figure"): an export left the band selected out, as working state. It is
    /// drawn as the screen draws it and named in the legend, except when it is the region itself, which
    /// it would tint all over. A result drawn over the figure is named in its legend.
    func testTheFigureDrawsTheBandSelectedAndNamesTheResult() async throws {
        let model = try model()
        try await model.waitForPlot()
        model.display.band = 6560...6565
        let style = FigureStyle()
        let export = try SpecFigure.make(model: model, region: .whole, marks: [], style: style)
        XCTAssertEqual(export.display.band, 6560...6565, "drawn, as on screen")
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: export.legend)[String(localized: "Band")],
                       "\(6560.0.formatted(SpecWords.place))–\(6565.0.formatted(SpecWords.place)) Å", "and said")
        XCTAssertNil(Dictionary(uniqueKeysWithValues: export.legend)[String(localized: "Result")], "no result, no word of one")
        let ofTheBand = try SpecFigure.make(model: model, region: .band, marks: [], style: style)
        XCTAssertNil(ofTheBand.display.band, "the band is the region: not tinted all over")
        XCTAssertEqual(ofTheBand.display.xRange, 6560...6565)

        let overlay = SpecPlotOverlay(label: "Fit line profile: Model", x: [6550, 6560, 6570], y: [1, 2, 1], band: 6550...6570,
                                      said: "Fit line profile · hd12345.fits · run 20261113-010523-c95a")
        let shown = try SpecFigure.make(model: model, region: .whole, marks: [], style: style, overlay: overlay)
        XCTAssertEqual(shown.overlay, overlay)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: shown.legend)[String(localized: "Result")], overlay.said, "every trace on the plate is named")
    }

    /// The person, 2026-11-18: "export from Spec Viewer should be the visible viewport of the chart
    /// matching the zoom level". The sheet began on the band, or on the mark picked out; the sheet and
    /// `export_spectrum` begin on what the plot shows, its flux zoom kept.
    func testAnExportBeginsOnWhatThePlotShows() async throws {
        let model = try model()
        try await model.waitForPlot()
        XCTAssertEqual(SpecExport.shown(model), .whole, "not zoomed: all of it")
        model.show(6550...6575)
        model.display.band = 6560...6565
        model.display.yRange = 0...3e-26
        XCTAssertEqual(SpecExport.shown(model), .view, "zoomed, a band selected: still the view")
        XCTAssertEqual(try SpecExportRequest().exportRegion(), .view, "export_spectrum's default too")
        let line = try XCTUnwrap(SpectralMarks.line(at: 6562.8, unit: .angstroms, text: "Hα", author: .user, id: "m1"))
        let figure = try SpecFigure.make(model: model, region: SpecExport.shown(model), marks: [line], style: FigureStyle())
        XCTAssertEqual(figure.display.xRange, 6550...6575, "the zoom")
        XCTAssertEqual(figure.display.yRange, 0...3e-26, "and the flux's")
        XCTAssertEqual(figure.marks.map(\.id), ["m1"])
    }

    /// Plan 61 T1: an exported echelle figure showed two colours and no word
    /// of them — two spectra, a reader might think. It says they are orders,
    /// and how many are in it; a stretch of one order says nothing.
    func testAnEchelleFigureSaysWhatItsColoursAre() async throws {
        let orders = try [6500.0, 6540, 6580].map { start -> Spectrum1D.Segment in
            let x = Array(stride(from: start, through: start + 50, by: 0.5))
            return try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { _ in 1 }, uncertainty: nil))
        }
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .jansky, segments: orders,
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let model = SpecViewerModel(identity: { $0.lastPathComponent })
        model.add(spectrum, id: "e", name: "e", from: URL(fileURLWithPath: "/tmp/echelle.fits"))
        try await model.waitForPlot()
        let style = FigureStyle()
        let whole = Dictionary(uniqueKeysWithValues: try SpecFigure.make(model: model, region: .whole, marks: [], style: style).legend)
        XCTAssertEqual(whole[String(localized: "Orders")], String(localized: "\(3), in alternating colours"))
        let two = Dictionary(uniqueKeysWithValues: try SpecFigure.make(model: model, region: .range(6545...6560), marks: [], style: style).legend)
        XCTAssertEqual(two[String(localized: "Orders")], String(localized: "\(2), in alternating colours"), "the orders in the stretch shown")
        let one = Dictionary(uniqueKeysWithValues: try SpecFigure.make(model: model, region: .range(6500...6530), marks: [], style: style).legend)
        XCTAssertNil(one[String(localized: "Orders")], "one order: one colour, nothing to explain")
    }

    /// A radio spectrum's axis said "Relative flux" for its K (plan 61, the
    /// person: "what would a scientist want?"). The axis and the legend name
    /// the temperature the file is on, and its unit.
    func testARadioSpectrumIsOnItsTemperatureScale() async throws {
        let x = Array(stride(from: 230.53, through: 230.55, by: 0.001))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { _ in 1 }))
        var observation = Spectrum1D.Observation()
        observation.object = "16293-2422"
        observation.temperatureScale = "TA*"
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: try XCTUnwrap(FluxUnit.parse("K")), fluxUnitText: "K",
                                                medium: .vacuum, segments: [segment], observation: observation,
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let model = SpecViewerModel(identity: { $0.lastPathComponent })
        model.add(spectrum, id: "r", name: "r", from: URL(fileURLWithPath: "/tmp/co21.fits"))
        try await model.waitForPlot()
        let frame = try XCTUnwrap(SpecPlotFrame(data: try XCTUnwrap(model.plot), display: model.display, size: CGSize(width: 600, height: 400)))
        XCTAssertEqual(frame.yTitle, "Antenna temperature TA* (K)")

        let legend = Dictionary(uniqueKeysWithValues: try SpecFigure.make(model: model, region: .whole, marks: [], style: FigureStyle()).legend)
        XCTAssertEqual(legend[SpecPlotFrame.temperatureName("TA*")], "K")
        XCTAssertNil(legend[String(localized: "Flux")], "a temperature is no flux")

        XCTAssertEqual(SpecPlotFrame.temperatureName("TMB"), "Main-beam temperature Tmb")
        XCTAssertEqual(SpecPlotFrame.temperatureName("TR*"), "Radiation temperature TR*")
        XCTAssertEqual(SpecPlotFrame.temperatureName(nil), "Temperature", "a scale the file does not say is not guessed")
        // Its flux menu said it had "no physical unit": K is one, and no flux (seen on screen, 2026-11-13).
        let help = SpecPlotHelp.flux(try XCTUnwrap(FluxUnit.parse("K")), convertible: false)
        XCTAssertTrue(help.hasPrefix("A temperature in K") && !help.contains("no physical unit"), help)
    }

    func testAnAssistantsExportWaitsAndWritesWhatItSays() async throws {
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        let tool = ExportSpectrumTool()
        for bad in [#"{"what":"figure","format":"csv"}"#, #"{"region":"range"}"#, #"{"region":"mark"}"#, #"{"scale":9}"#, #"{"what":"table"}"#] {
            let result = await tool.invoke(arguments: Data(bad.utf8), context: context)
            if case .data = result { XCTFail("refused: \(bad)") }
        }
        let plan = try await tool.plan(.init(what: "data", region: "range", range: [6560, 6565], format: "csv", units: "file"), context: context)
        XCTAssertEqual(plan.kind, "export_spectrum")
        let request = try JSONDecoder().decode(SpecExportRequest.self, from: plan.payload)
        XCTAssertEqual(request.what, .data)
        XCTAssertTrue(request.asFile)

        let model = try model()
        try await model.waitForPlot()
        // Into a folder of the test's own, not the person's Downloads.
        let downloads = FileManager.default.temporaryDirectory.appendingPathComponent("spec-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let before = DownloadsFolder.chosen.withLock { $0 }
        DownloadsFolder.chosen.withLock { $0 = downloads }
        defer {
            DownloadsFolder.chosen.withLock { $0 = before }
            try? FileManager.default.removeItem(at: downloads)
        }
        for request in [request, SpecExportRequest(what: .figure, region: "whole", format: "pdf")] {
            let url = try exportSpectrumHeadless(model: model, request: request, marks: [])
            XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, downloads.lastPathComponent, url.path)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), url.path)
            XCTAssertEqual(url.pathExtension, request.format)
            if request.what == .data {
                let text = try String(contentsOf: url, encoding: .utf8)
                XCTAssertEqual(text.split(separator: "\n").count, 1 + 11, "6560–6565 Å every 0.5 Å")
            } else {
                XCTAssertTrue(try Data(contentsOf: url).starts(with: Data("%PDF".utf8)), "a PDF, not an empty file")
            }
        }
    }
}
