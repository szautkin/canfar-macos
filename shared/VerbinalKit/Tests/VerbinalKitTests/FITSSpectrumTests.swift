// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// A table that holds a spectrum is read as one, not drawn as an image of
/// its rows' bytes (plan 17 U4, QA N1: `oezt010e0_x1d.fits` was a blank
/// 38946×1 picture). Fixtures by `fixture-tools/make_spectrum_fixtures.py`.
final class FITSSpectrumTests: XCTestCase {

    private func fixture(_ name: String) throws -> (FITSFile, Data) {
        let data = try SpectrumReaderTests.fixture(name.replacingOccurrences(of: ".fits", with: ""))
        return (try FITSParser.parse(from: data), data)
    }

    func testATableIsNotAnImage() throws {
        let (file, _) = try fixture("x1d-echelle.fits")
        XCTAssertTrue(file.hdus[1].isTable)
        XCTAssertFalse(file.hdus[1].isImage)
        XCTAssertNil(file.firstImageHDU, "an _x1d has no image to draw")
    }

    func testTheTablesColumnsAreItsOwn() throws {
        let (file, data) = try fixture("x1d-echelle.fits")
        let table = try XCTUnwrap(FITSBinaryTable(header: file.hdus[1].header))
        XCTAssertEqual(table.columns.map(\.name), ["SPORDER", "WAVELENGTH", "FLUX", "ERROR", "DQ"])
        XCTAssertEqual(table.columns.map(\.count), [1, 8, 8, 8, 8])
        XCTAssertEqual(table.columns.map(\.offset), [0, 2, 66, 98, 130])
        XCTAssertEqual(table.rows, 2)
        let rows = data.subdata(in: file.hdus[1].dataOffset..<(file.hdus[1].dataOffset + table.rows * table.rowBytes))
        let orders = try XCTUnwrap(table.values(of: try XCTUnwrap(table.column(named: "sporder")), in: rows))
        XCTAssertEqual(orders, [[301], [300]])
        XCTAssertNil(FITSBinaryTable(header: file.hdus[0].header), "the primary HDU is no table")
    }

    /// An `_x1d`: an echelle order per row, each its own segment, in
    /// wavelength order, the NaN flux left out, with its errors and units.
    func testAnEchelleSpectrumIsASegmentPerOrder() throws {
        let (file, data) = try fixture("x1d-echelle.fits")
        guard case .spectrum(let spectrum) = FITSTableContent.read(file.hdus[1], in: data) else {
            return XCTFail("expected a spectrum")
        }
        XCTAssertEqual(spectrum.wavelengthColumn, "WAVELENGTH")
        XCTAssertEqual(spectrum.wavelengthUnit, "Angstroms")
        XCTAssertEqual(spectrum.fluxUnit, "erg/s/cm**2/Angstrom")
        XCTAssertEqual(spectrum.errorColumn, "ERROR")
        XCTAssertEqual(spectrum.segments.count, 2)
        XCTAssertEqual(spectrum.segments[0].wavelength.first, 1200.0)
        XCTAssertEqual(spectrum.segments[1].wavelength.count, 7, "the NaN flux is not a point")
        XCTAssertEqual(spectrum.pointCount, 15)
        XCTAssertEqual(spectrum.segments[0].flux[0], 1e-14, accuracy: 1e-20)
        XCTAssertEqual(try XCTUnwrap(spectrum.segments[0].error)[0], 5e-16, accuracy: 1e-21)
        XCTAssertEqual(try XCTUnwrap(spectrum.wavelengthRange).lowerBound, 1190.0)
    }

    /// A JWST `x1d`: a number per row, one segment; an integer column is
    /// read through its TSCAL and TZERO.
    func testARowPerPointSpectrumIsOneSegment() throws {
        let (file, data) = try fixture("x1d-rows.fits")
        guard case .spectrum(let spectrum) = FITSTableContent.read(file.hdus[1], in: data) else {
            return XCTFail("expected a spectrum")
        }
        XCTAssertEqual(spectrum.segments.count, 1)
        XCTAssertEqual(spectrum.pointCount, 20)
        XCTAssertEqual(spectrum.wavelengthUnit, "um")
        XCTAssertEqual(spectrum.errorColumn, "FLUX_ERROR")
        XCTAssertEqual(spectrum.segments[0].flux[0], 2e-3, accuracy: 1e-12)

        let table = try XCTUnwrap(FITSBinaryTable(header: file.hdus[1].header))
        let rows = data.subdata(in: file.hdus[1].dataOffset..<(file.hdus[1].dataOffset + table.rows * table.rowBytes))
        let scaled = try XCTUnwrap(table.values(of: try XCTUnwrap(table.column(named: "FLUXSCALED")), in: rows))
        XCTAssertEqual(scaled[0][0], 2e-3, accuracy: 1e-6)
    }

    func testATableWithNoSpectrumListsItsColumns() throws {
        let (file, data) = try fixture("table-no-spectrum.fits")
        XCTAssertEqual(FITSTableContent.read(file.hdus[1], in: data), .columns(["RA [deg]", "DEC [deg]", "MAG", "NAME"]))
        XCTAssertNil(FITSTableContent.read(file.hdus[0], in: data))
    }

    /// Plan 21 D4: how large the error is — 5% of the flux in the echelle
    /// fixture — so a plot can say so when its band is too thin to see.
    func testTheErrorsSizeIsMeasured() throws {
        let (file, data) = try fixture("x1d-echelle.fits")
        guard case .spectrum(let spectrum) = FITSTableContent.read(file.hdus[1], in: data) else {
            return XCTFail("expected a spectrum")
        }
        let size = try XCTUnwrap(spectrum.errorSize)
        XCTAssertEqual(size.ofFlux, 0.05, accuracy: 1e-6)
        XCTAssertGreaterThan(size.ofRange, 0)
        let (rowsFile, rowsData) = try fixture("x1d-rows.fits")
        guard case .spectrum(let rows) = FITSTableContent.read(rowsFile.hdus[1], in: rowsData) else {
            return XCTFail("expected a spectrum")
        }
        XCTAssertEqual(try XCTUnwrap(rows.errorSize).ofFlux, 0.01, accuracy: 1e-9)
        let bare = FITSSpectrum(wavelengthColumn: "WAVELENGTH", wavelengthUnit: nil, fluxColumn: "FLUX", fluxUnit: nil,
                                errorColumn: nil, segments: [.init(wavelength: [1, 2], flux: [1, 2], error: nil)])
        XCTAssertNil(bare.errorSize, "no error column, no size of one")
    }

    func testBinningKeepsTheShapeInFewerPoints() throws {
        let (file, data) = try fixture("x1d-rows.fits")
        guard case .spectrum(let spectrum) = FITSTableContent.read(file.hdus[1], in: data) else {
            return XCTFail("expected a spectrum")
        }
        let binned = spectrum.binned(maxPoints: 5)
        XCTAssertEqual(binned.count, 1)
        XCTAssertEqual(binned[0].count, 5)
        XCTAssertEqual(binned[0][0].wavelength, (1.0 + 1.1 + 1.2 + 1.3) / 4, accuracy: 1e-9)
        XCTAssertNotNil(binned[0][0].error)
        XCTAssertEqual(spectrum.binned(maxPoints: 1000)[0].count, 20, "never more points than there are")
    }

    /// Plan 61 T5, the FITS table's twin: at most `maxPoints`, always —
    /// three orders asked for two are binned across them — and a bin's error
    /// the mean's, √Σσ²/n, as plan 59 S8 made Spec Viewer's.
    func testTheCapHoldsAcrossOrdersAndAnErrorIsTheMeans() throws {
        let order = { (start: Double) in FITSSpectrum.Segment(wavelength: (0..<4).map { start + Double($0) },
                                                               flux: [1, 1, 1, 1], error: [1, 3, 1, 3]) }
        let spectrum = FITSSpectrum(wavelengthColumn: "WAVELENGTH", wavelengthUnit: "Angstrom", fluxColumn: "FLUX",
                                    fluxUnit: nil, errorColumn: "ERROR", segments: [order(100), order(200), order(300)])
        XCTAssertTrue(spectrum.binsMerge(maxPoints: 2))
        let binned = spectrum.binned(maxPoints: 2)
        XCTAssertEqual(binned.count, 1, "one list along the axis")
        XCTAssertEqual(binned[0].count, 2)
        let first: Double = 100 + 101 + 102 + 103 + 200 + 201, second: Double = 202 + 203 + 300 + 301 + 302 + 303
        XCTAssertEqual(binned[0].map(\.wavelength), [first / 6, second / 6], "by place on the axis: 100–201.5 and 201.5–303")
        XCTAssertFalse(spectrum.binsMerge(maxPoints: 6))
        let each = spectrum.binned(maxPoints: 6)
        XCTAssertEqual(each.map(\.count), [2, 2, 2])
        XCTAssertEqual(each[0][0].error ?? 0, (1.0 + 9.0).squareRoot() / 2, accuracy: 1e-12, "σ 1 and 3: √10/2, not their mean over √2")
    }

    func testATFormSaysHowManyOfWhat() {
        XCTAssertEqual(FITSBinaryTable.parse(tform: "1024E")?.count, 1024)
        XCTAssertEqual(FITSBinaryTable.parse(tform: "D")?.type, "D")
        XCTAssertEqual(FITSBinaryTable.parse(tform: "1PE(1024)")?.type, "P")
        XCTAssertNil(FITSBinaryTable.parse(tform: "12Z"))
        XCTAssertEqual(FITSBinaryTable.width(type: "X", count: 9), 2)
    }
}
