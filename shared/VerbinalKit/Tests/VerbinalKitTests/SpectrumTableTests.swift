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

    /// Seen live (plan 65, 2026-11-13): Betelgeuse's ESPaDOnS spectrum exported
    /// as ECSV opened again as "unknown" medium, "taken: observed" frame and
    /// under its file's name — though its meta says air, heliocentric and
    /// Betelgeuse. What Verbinal writes of an observation is read back, and
    /// counted as read from the file.
    func testWhatAnECSVSaysOfItsObservationIsReadBack() throws {
        let source = spectrum(segments: [[656.0, 656.1, 656.2]], sigma: true, unit: .nanometres, flux: .relative)
        let meta = [("object", "HD 39801: \"Betelgeuse\""), ("telescope", "CFHT 3.6m"), ("instrument", "ESPaDOnS"),
                    ("date_obs", "2012-09-26"), ("resolving_power", "65000"), ("program", "12BC12"),
                    ("wavelengths", "air"), ("already_corrected", "heliocentric 28,714 km/s"),
                    ("frame", "heliocentric"), ("frame_velocity", "28714.0")]
        let read = try XCTUnwrap(TextSpectrumReader().read(text: SpectrumTable.text(source, format: .ecsv, meta: meta))).spectrum
        XCTAssertEqual(read.observation.object, "HD 39801: \"Betelgeuse\"", "YAML's quoting undone")
        XCTAssertEqual(read.observation.telescope, "CFHT 3.6m")
        XCTAssertEqual(read.observation.instrument, "ESPaDOnS")
        XCTAssertEqual(read.observation.dateObs, "2012-09-26")
        XCTAssertEqual(read.observation.resolvingPower, 65000)
        XCTAssertEqual(read.observation.program, "12BC12")
        XCTAssertEqual(read.medium, .air)
        XCTAssertEqual(read.observation.frameCorrection, .init(frame: "heliocentric", velocity: 28714))
        XCTAssertNil(read.provenance.taken[.medium], "read, not taken")

        let analysisInput = try XCTUnwrap(TextSpectrumReader().read(text: SpectrumTable.text(source, format: .ecsv, meta: [("medium", "vacuum")])))
        XCTAssertEqual(analysisInput.spectrum.medium, .vacuum, "a run's input says it as `medium`")
        let bare = try XCTUnwrap(TextSpectrumReader().read(text: SpectrumTable.text(source, format: .ecsv)))
        XCTAssertEqual(bare.spectrum.medium, .unknown, "nothing said, nothing made up")
        XCTAssertNil(bare.spectrum.observation.frameCorrection)
    }

    /// Seen live (plan 65, 2026-11-13): Betelgeuse's normalized flux came back
    /// "relative", "taken, as the file does not say" — and a JCMT spectrum's K
    /// was written beside its column (`flux_unit_text`), never read. A flux
    /// with no unit astropy knows is read back by the words written with it.
    func testAFluxWithoutAnAstropyUnitIsReadBackByItsWords() throws {
        let kelvin = try XCTUnwrap(FluxUnit.parse("K"))
        let co = spectrum(segments: [[230.53, 230.54, 230.55]], sigma: true, unit: .gigahertz, flux: kelvin)
        let temperature = try XCTUnwrap(TextSpectrumReader().read(text: SpectrumTable.text(co, format: .ecsv))).spectrum
        XCTAssertTrue(temperature.fluxUnit.isTemperature, "\(temperature.fluxUnit)")
        XCTAssertEqual(temperature.fluxUnitText, "K")
        XCTAssertEqual(temperature.provenance.assumptions, [], "the file says K")

        let normalized = FluxUnit(kind: .relative, scale: 1, label: "normalized")
        let star = spectrum(segments: [[656.0, 656.1, 656.2]], sigma: true, unit: .nanometres, flux: normalized)
        let back = try XCTUnwrap(TextSpectrumReader().read(text: SpectrumTable.text(star, format: .ecsv))).spectrum
        XCTAssertEqual(back.fluxUnit.label, "normalized")
        XCTAssertEqual(back.provenance.assumptions, [], "the file says normalized")
        let plain = try XCTUnwrap(TextSpectrumReader().read(text: SpectrumTable.text(spectrum(segments: [[1, 2, 3]], sigma: false, flux: .relative),
                                                                                    format: .ecsv))).spectrum
        XCTAssertEqual(plain.provenance.assumptions, ["the file names no flux unit: shown as relative"], "nothing written: said")
    }

    /// A value with a line break stays on its comment line and reads back.
    func testAMetaValueReadsBackAsItself() throws {
        for value in ["two\nlines", "a\ttab", "- dash", "true", "01234", "2026-01-02", "say \"x\" \\ y"] {
            let yaml = SpectrumTable.yaml(value)
            XCTAssertTrue(yaml.hasPrefix("\""), "quoted: \(value)")
            XCTAssertFalse(yaml.contains { $0.isNewline }, value)
            XCTAssertEqual(TextSpectrumReader.metaEntry("#   object: \(yaml)")?.1, value)
        }
        XCTAssertEqual(SpectrumTable.yaml("60123.5"), "60123.5", "a number stays one")
    }
}
