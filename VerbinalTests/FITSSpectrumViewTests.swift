// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import XCTest
import VerbinalKit
@testable import Verbinal

/// A spectrum table opens as a spectrum in the FITS viewer, and an
/// assistant reads it as plotted (plan 17 U4, QA N1: `oezt010e0_x1d.fits`
/// opened as a blank 38946×1 image).
@MainActor
final class FITSSpectrumViewTests: XCTestCase {

    func testAnX1DOpensAsASpectrumNotAnImage() async throws {
        let url = try FITSTestFixtures.writeSpectrumTable()
        defer { try? FileManager.default.removeItem(at: url) }
        let model = FITSViewerModel()
        await model.open(url: url)
        XCTAssertNil(model.document.state.problem)
        XCTAssertTrue(model.isLoaded)
        XCTAssertNil(model.renderedImage, "no picture of the table's bytes")
        XCTAssertEqual(model.selectedHDUIndex, 1)
        let spectrum = try XCTUnwrap(model.table?.spectrum)
        XCTAssertEqual(spectrum.pointCount, 4)
        XCTAssertEqual(spectrum.wavelengthUnit, "Angstroms")
        XCTAssertEqual(model.viewableHDUs.map(\.label), ["HDU 1 [table SCI]"])
    }

    /// QA 76 F11: a JCMT pointing, 1 × 1 × N, opened in the FITS Viewer said
    /// only "The image could not be drawn". It is one spectrum: said so.
    func testASinglePointingSaysItIsOneSpectrum() async throws {
        let url = try FITSTestFixtures.writeCube(nx: 1, ny: 1, nz: 5)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = FITSViewerModel()
        await model.open(url: url)
        XCTAssertEqual(model.document.state.problem?.message,
                       "\(url.lastPathComponent) holds one spectrum (1×1×5), not an image: open it in Spec Viewer")
    }

    /// QA 79 F-B5b: a text file named .fits said "No image HDU found", and
    /// offered to try again.
    func testATextFileNamedFITSSaysItIsNone() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qa79-\(UUID().uuidString)-text.fits")
        try Data("qa79 one sentence".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = FITSViewerModel()
        await model.open(url: url)
        XCTAssertEqual(model.document.state.problem?.message,
                       "\(url.lastPathComponent) is not a FITS file: it does not begin with SIMPLE, as every FITS file does")
        XCTAssertEqual(model.document.state.problem?.retry, false)
    }

    /// A shape is written as FITS writes it: "1×1×7,742" read as a number (QA 76 F session 3).
    func testAPointingsShapeHasNoThousandsSeparator() async throws {
        let url = try FITSTestFixtures.writeCube(nx: 1, ny: 1, nz: 7742)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = FITSViewerModel()
        await model.open(url: url)
        XCTAssertEqual(model.document.state.problem?.message,
                       "\(url.lastPathComponent) holds one spectrum (1×1×7742), not an image: open it in Spec Viewer")
    }

    func testTheToolGivesTheSpectrumAsPlotted() async throws {
        let url = try FITSTestFixtures.writeSpectrumTable()
        defer { try? FileManager.default.removeItem(at: url) }
        let table = try AppState.table(in: url, hduIndex: nil)
        let tool = GetFITSSpectrumTool(read: { _, _, _ in table })
        let ctx = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                budget: ProposalBudget(limit: 9))
        let out = try await tool.handle(.init(maxPoints: 2), context: ctx)
        XCTAssertTrue(out.isSpectrum)
        XCTAssertEqual(out.hduIndex, 1)
        XCTAssertEqual(out.pointCount, 4)
        XCTAssertEqual(out.wavelengthRange, [5000, 5030])
        XCTAssertEqual(out.segments?.first?.count, 2, "binned to maxPoints")
        XCTAssertEqual(try XCTUnwrap(out.segments?.first?.first?.first), 5005, accuracy: 1e-9)
        XCTAssertThrowsError(try AppState.table(in: url, hduIndex: 0), "the primary HDU is no table")
    }

    /// Plan 19 F1 (QA N13): a spectrum exports as a figure — "No rendered
    /// FITS image is open" before — and what only an image has is refused.
    func testASpectrumExportsAsAFigure() async throws {
        let url = try FITSTestFixtures.writeSpectrumTable()
        defer { try? FileManager.default.removeItem(at: url) }
        let model = FITSViewerModel()
        await model.open(url: url)
        let spectrum = try XCTUnwrap(model.table?.spectrum)

        let out = FileManager.default.temporaryDirectory.appendingPathComponent("spectrum-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: out.appendingPathExtension("png")) }
        defer { try? FileManager.default.removeItem(at: out.appendingPathExtension("pdf")) }
        let figure = FITSSpectrumFigure(spectrum: spectrum, caption: model.figureCaption, dark: false)
        try FigureFile.write(figure, as: .png, scale: 2, to: out.appendingPathExtension("png"))
        let image = try XCTUnwrap(NSImage(contentsOf: out.appendingPathExtension("png")))
        let pixels = try XCTUnwrap(image.representations.first)
        XCTAssertEqual(pixels.pixelsWide, Int(FITSSpectrumFigure.size.width) * 2)
        try FigureFile.write(figure, as: .pdf, scale: 1, to: out.appendingPathExtension("pdf"))
        XCTAssertGreaterThan((try Data(contentsOf: out.appendingPathExtension("pdf"))).count, 1000)

        XCTAssertThrowsError(try exportFITSFigureHeadless(
            model: model, request: FITSFigureRequest(region: .box(x: 0, y: 0, width: 5, height: 5)), marks: [])) { error in
            XCTAssertEqual((error as? FITSFigureProblem)?.kind, .spectrum)
        }
        XCTAssertThrowsError(try exportFITSFigureHeadless(model: model, request: FITSFigureRequest(marks: true), marks: [])) { error in
            XCTAssertEqual((error as? FITSFigureProblem)?.kind, .spectrum)
        }
    }

    /// An `_x1d`'s OBJECT is in the primary HDU, its spectrum in a table.
    func testAFiguresCaptionReadsTheHDUShownThenThePrimary() {
        var primary = FITSHeader()
        for (k, v) in [("OBJECT", "SN2023IXF"), ("TELESCOP", "HST"), ("INSTRUME", "STIS")] {
            primary.add(FITSCard(keyword: k, value: v, comment: ""))
        }
        var table = FITSHeader()
        table.add(FITSCard(keyword: "DATE-OBS", value: "2023-05-25", comment: ""))
        let caption = FITSFigureCaption(headers: [table, primary], fileURL: URL(fileURLWithPath: "/tmp/oezt010e0_x1d.fits"))
        XCTAssertEqual(caption.title, "SN2023IXF")
        XCTAssertEqual(caption.subtitle, "HST · STIS · 2023-05-25")
        XCTAssertEqual(caption.baseName, "SN2023IXF")
        XCTAssertEqual(FITSFigureCaption(headers: [], fileURL: URL(fileURLWithPath: "/tmp/a b.fits")).baseName, "a b")
    }

    /// Plan 21 D4 (QA 3.1): an HST `_x1d` names its target TARGNAME and has
    /// no OBJECT, so the figure was titled by the file; and its error, 0.76%
    /// of the flux, drew a band thinner than the line, which read as none.
    func testAnHSTSpectrumIsTitledByItsTargetAndSaysItsError() {
        var primary = FITSHeader()
        for (k, v) in [("TARGNAME", "SN2023IXF"), ("TELESCOP", "HST"), ("INSTRUME", "STIS")] {
            primary.add(FITSCard(keyword: k, value: v, comment: ""))
        }
        let caption = FITSFigureCaption(headers: [FITSHeader(), primary], fileURL: URL(fileURLWithPath: "/tmp/oezt010e0_x1d.fits"))
        XCTAssertEqual(caption.title, "SN2023IXF")
        XCTAssertEqual(caption.baseName, "SN2023IXF")

        XCTAssertEqual(SpectrumAxis.errorNote(column: "ERROR", size: (0.0076, 0.0023)),
                       "±1σ band from ERROR — median 0.76% of the flux, narrower than the line")
        XCTAssertEqual(SpectrumAxis.errorNote(column: "ERROR", size: (0.05, 0.02)),
                       "±1σ band from ERROR — median 5.0% of the flux")
    }

    func testAnAxisWritesTinyFluxesInAPowerOfTen() {
        XCTAssertEqual(SpectrumAxis.exponent(for: 3.3e-15...3.98e-14), -14)
        XCTAssertEqual(SpectrumAxis.exponent(for: 0.5...120), 0)
        XCTAssertEqual(SpectrumAxis.exponent(for: nil), 0)
        XCTAssertEqual(SpectrumAxis.title("Flux", unit: "erg/s/cm**2/Angstrom", exponent: -14),
                       "Flux (10^-14 erg/s/cm**2/Angstrom)")
        XCTAssertEqual(SpectrumAxis.title("Wavelength", unit: nil, exponent: 0), "Wavelength")
    }
}
