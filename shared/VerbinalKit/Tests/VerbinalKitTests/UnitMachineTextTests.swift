// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

@testable import VerbinalKit
import XCTest

/// One unit text between the engines (plan 59 1.1, S3, Q6): live, Fit line
/// profile failed on SDSS's `1E-17 erg/cm^2/s/Ang`, sent as the file wrote it,
/// which astropy cannot read. Each unit now writes one machine text from
/// what it means — its kind and size — read back the same here, and read by
/// astropy as the same size on the compute image (`test_unit_texts.py`), from
/// one fixture both suites read.
final class UnitMachineTextTests: XCTestCase {
    private struct Fixture: Decodable {
        /// `si`: the size astropy must read `machine` as; per steradian when `per_sr`.
        struct Flux: Decodable { let file: String; let machine: String; let kind: String; let si: Double?; let per_sr: Bool? }
        struct Spectral: Decodable { let id: String; let machine: String; let si: Double }
        let flux: [Flux]
        let spectral: [Spectral]
    }

    private static let fixture = RecipesFolder.url("tests/fixtures/unit_texts.json")

    private func fixture() throws -> Fixture {
        // Skipped only in a checkout of the kit alone: in the repository, a missing fixture fails.
        guard FileManager.default.fileExists(atPath: RecipesFolder.url("").path) else {
            throw XCTSkip("the recipes' fixtures are not beside this checkout of the kit")
        }
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: Self.fixture))
    }

    func testEachFluxSpellingWritesOneMachineTextThatReadsBackTheSame() throws {
        for entry in try fixture().flux {
            let unit = try XCTUnwrap(FluxUnit.parse(entry.file), "“\(entry.file)” is a unit the kit reads")
            XCTAssertEqual(unit.kind.rawValue, entry.kind, "“\(entry.file)”")
            XCTAssertEqual(unit.machine, entry.machine, "“\(entry.file)”")
            if let si = entry.si {
                XCTAssertEqual(unit.scale, si, accuracy: si * 1e-9, "“\(entry.file)”: the size the fixture gives astropy")
                XCTAssertEqual(unit.perSolidAngle, entry.per_sr ?? false, "“\(entry.file)”")
            }
            if !entry.machine.isEmpty {
                XCTAssertEqual(FluxUnit.parse(entry.machine), unit, "“\(entry.machine)” reads back as “\(entry.file)”")
            }
        }
    }

    func testEachSpectralUnitWritesItsMachineTextFromItsID() throws {
        let fixture = try fixture()
        XCTAssertEqual(Set(fixture.spectral.map(\.id)), Set(SpectralUnit.all.map(\.id)), "every unit is in the fixture")
        for entry in fixture.spectral {
            let unit = try XCTUnwrap(SpectralUnit.unit(withID: entry.id))
            XCTAssertEqual(unit.machine, entry.machine, entry.id)
            let si = unit.factorFromBase * (unit.dimension == .energy ? PhysicalConstants.codata2018.electronVolt : 1)
            XCTAssertEqual(si, entry.si, accuracy: entry.si * 1e-9, "\(entry.id): the size the fixture gives astropy")
            XCTAssertEqual(SpectralUnit.parse(entry.machine), unit, "“\(entry.machine)” reads back")
        }
    }

    func testEveryUnitAMenuOffersIsInTheFixture() throws {
        let written = Set(try fixture().flux.map(\.machine))
        for unit in FluxUnit.displayUnits {
            XCTAssertTrue(written.contains(unit.machine), "\(unit.label): \(unit.machine) is not checked against astropy")
        }
    }

    func testOneMicroSignInEveryLabel() {
        let labels = SpectralUnit.all.map(\.label) + FluxUnit.displayUnits.map(\.label)
        XCTAssertFalse(labels.contains { $0.contains("\u{00B5}") }, "the micro sign, U+00B5: \(labels.filter { $0.contains("\u{00B5}") })")
        XCTAssertTrue(labels.contains("μm") && labels.contains("μJy"), "the Greek mu, U+03BC, in both")
    }

    /// A table writes the machine text; a unit Verbinal does not know is no
    /// unit there, with the file's own text in the meta.
    func testATableWritesTheMachineTextAndKeepsAnUnknownUnitsTextAside() throws {
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [6560, 6561], flux: [1, 2], uncertainty: [0.1, 0.1]))
        let sdss = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: try XCTUnwrap(FluxUnit.parse("1E-17 erg/cm^2/s/Ang")),
                                            fluxUnitText: "1E-17 erg/cm^2/s/Ang", segments: [segment],
                                            provenance: .init(reader: "test", hdu: nil, detail: "")))
        let text = SpectrumTable.text(sdss, format: .ecsv)
        XCTAssertTrue(text.contains("{name: flux, unit: 1e-17 erg / (s cm2 Angstrom), datatype: float64}"), text)
        let counts = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: try XCTUnwrap(FluxUnit.parse("Counts/s")),
                                              fluxUnitText: "Counts/s", segments: [segment],
                                              provenance: .init(reader: "test", hdu: nil, detail: "")))
        let other = SpectrumTable.text(counts, format: .ecsv)
        XCTAssertTrue(other.contains("# - {name: flux, datatype: float64}"), other)
        XCTAssertTrue(other.contains("flux_unit_text: Counts/s"), other)
    }
}
