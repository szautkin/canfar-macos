// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Spec Viewer's data export (plan 55 tier 1.4): what is written is read
/// back the same, by Verbinal and — through its unit spellings — astropy.
final class SpectrumTableTests: XCTestCase {
    private func spectrum(segments: [[Double]], sigma: Bool, unit: SpectralUnit = .angstroms, flux: FluxUnit = .jansky) -> Spectrum1D {
        let made = segments.compactMap { x in
            Spectrum1D.Segment.make(spectral: x, flux: x.map { $0 / 1000 }, uncertainty: sigma ? x.map { _ in 0.01 } : nil)
        }
        return Spectrum1D(spectralUnit: unit, fluxUnit: flux, segments: made,
                          observation: .init(), provenance: .init(reader: "test", hdu: nil, detail: ""))!
    }

    func testEveryUnitIsWrittenAsItIsReadBack() throws {
        for unit in SpectralUnit.all {
            XCTAssertEqual(SpectralUnit.parse(unit.machine), unit, unit.label)
        }
        for unit in FluxUnit.displayUnits where unit.kind != .relative {
            XCTAssertEqual(FluxUnit.parse(unit.machine), unit, unit.label)
        }
        XCTAssertEqual(FluxUnit.fLambdaCGS.machine, "erg / (s cm2 Angstrom)")
        XCTAssertEqual(SpectralUnit.micrometres.machine, "um")
        XCTAssertEqual(FluxUnit.abMagnitude.machine, "mag(AB)")
        // Plan 59 1.1 (S3): written from what it is, not as the file spelt it — astropy cannot read SDSS's spelling.
        XCTAssertEqual(try XCTUnwrap(FluxUnit.parse("1E-17 erg/cm^2/s/Ang")).machine, "1e-17 erg / (s cm2 Angstrom)")
    }

    func testAStretchIsWrittenAndReadBack() throws {
        let source = spectrum(segments: [[5000, 5001, 5002, 5003]], sigma: true)
        for format in SpectrumTable.Format.allCases {
            let text = SpectrumTable.text(source, over: 5000.5...5002.5, format: format, meta: [("object", "HD 12345: \"A\"")])
            let read = try XCTUnwrap(TextSpectrumReader().read(text: text), "\(format)\n\(text)")
            XCTAssertEqual(read.spectrum.segments.first?.spectral, [5001, 5002], "\(format)")
            XCTAssertEqual(read.spectrum.segments.first?.flux, [5.001, 5.002])
            XCTAssertEqual(read.spectrum.segments.first?.uncertainty, [0.01, 0.01])
            XCTAssertEqual(read.spectrum.spectralUnit, .angstroms)
            XCTAssertEqual(read.spectrum.fluxUnit, .jansky)
            XCTAssertTrue(read.spectrum.provenance.assumptions.isEmpty, "every unit said: \(read.spectrum.provenance.assumptions)")
        }
        XCTAssertEqual(SpectrumTable.count(source, over: 5000.5...5002.5), 2)
        XCTAssertEqual(SpectrumTable.count(source, over: nil), 4)
    }

    func testOrdersAndMetadataAreSaid() {
        let source = spectrum(segments: [[400, 401], [402, 403]], sigma: false, unit: .nanometres, flux: .relative)
        let ecsv = SpectrumTable.text(source, format: .ecsv, meta: [("object", "Betelgeuse"), ("note", "a: b")])
        XCTAssertTrue(ecsv.hasPrefix("# %ECSV 1.0\n# ---\n"))
        XCTAssertTrue(ecsv.contains("# - {name: wavelength, unit: nm, datatype: float64}"))
        XCTAssertTrue(ecsv.contains("# - {name: flux, datatype: float64}"), "relative flux has no unit")
        XCTAssertTrue(ecsv.contains("# - {name: segment, datatype: int64}"))
        XCTAssertTrue(ecsv.contains("#   object: Betelgeuse"))
        XCTAssertTrue(ecsv.contains("#   note: \"a: b\""), "quoted where YAML needs it")
        XCTAssertTrue(ecsv.hasSuffix("403.0 0.403 2\n"))
        let csv = SpectrumTable.text(source, format: .csv)
        XCTAssertTrue(csv.hasPrefix("wavelength [nm],flux [relative],segment\n"))
    }
}
