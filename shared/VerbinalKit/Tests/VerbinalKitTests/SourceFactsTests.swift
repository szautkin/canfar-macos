// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
@testable import VerbinalKit
import XCTest

/// What a file does not say, the person can say (plan 59 M4): each fact is
/// shown with whose it is, laid over the spectrum as it is sent, and part of
/// a run's cache key; and the one rule by which every tool names a source
/// (plan 59 0.2).
final class SourceFactsTests: XCTestCase {
    private func spectrum(medium: Spectrum1D.Medium = .unknown, unitGuess: String? = nil,
                          frame: Spectrum1D.FrameCorrection? = nil, sigma: Bool = true) -> Spectrum1D {
        var observation = Spectrum1D.Observation()
        observation.frameCorrection = frame
        let x = [6560.0, 6561, 6562, 6563]
        let segment = Spectrum1D.Segment.make(spectral: x, flux: [1, 2, 3, 2], uncertainty: sigma ? [0.1, 0.1, 0.1, 0.1] : nil)!
        return Spectrum1D(spectralUnit: .angstroms, fluxUnit: .jansky, medium: medium, segments: [segment],
                          observation: observation,
                          provenance: .init(reader: "test", hdu: nil, detail: "", assumptions: unitGuess.map { [$0] } ?? [],
                                            taken: unitGuess.map { [.spectralUnit: $0] } ?? [:]))!
    }

    // MARK: - Whose each fact is

    func testEachFactSaysWhoseItIs() {
        let guessed = spectrum(unitGuess: "Å — values near 6561 read as Å")
        XCTAssertEqual(SourceFacts.shown(guessed, said: SourceFacts()), [
            .init(name: .medium, value: "unknown", origin: .taken),
            .init(name: .spectralUnit, value: "a", origin: .taken, why: "Å — values near 6561 read as Å"),
            .init(name: .frame, value: "observed", origin: .taken),
        ])
        let said = SourceFacts(medium: .vacuum, spectralUnit: "nm", frame: .heliocentric)
        XCTAssertEqual(SourceFacts.shown(guessed, said: said).map(\.origin), [.said, .said, .said])

        let read = spectrum(medium: .air, frame: .init(frame: "heliocentric", velocity: -24_324))
        XCTAssertEqual(SourceFacts.shown(read, said: SourceFacts()).map(\.origin), [.read, .read], "a unit read is not listed")
        XCTAssertEqual(SourceFacts.shown(read, said: SourceFacts(medium: .vacuum, frame: .observed)).map(\.origin),
                       [.overridden, .overridden], "a fact read from the file can be overridden, and says so")
    }

    /// The person, 2026-11-12: what an assistant says is the assistant's —
    /// "it is the author, even it follows human user guides" — never "You said".
    func testAFactSaidSaysWhoSaidIt() {
        let guessed = spectrum(unitGuess: "Å — values near 6561 read as Å")
        let said = SourceFacts(medium: .vacuum, spectralUnit: "nm")
        let shown = SourceFacts.shown(guessed, said: said, by: [.medium: .assistant])
        XCTAssertEqual(shown.first { $0.name == .medium }?.by, .assistant)
        XCTAssertEqual(shown.first { $0.name == .spectralUnit }?.by, .person, "said, and by no one else: the person")
        XCTAssertNil(shown.first { $0.name == .frame }?.by, "taken: no one said it")
        let read = spectrum(medium: .air)
        XCTAssertEqual(SourceFacts.shown(read, said: SourceFacts(medium: .vacuum), by: [.medium: .assistant])
            .first { $0.name == .medium }.map { [$0.origin.rawValue, $0.by?.rawValue] }, ["overridden", "assistant"])
    }

    func testAFactChangedIsItsSayersAndTheRestKeepTheirs() {
        let before = SourceFacts(medium: .vacuum, frame: .heliocentric)
        let authors: [SourceFacts.Name: MadeBy] = [.medium: .person, .frame: .person]
        let after = SourceFacts(medium: .air, frame: .heliocentric, magnitudes: nil)
        XCTAssertEqual(SourceFacts.authors(authors, from: before, to: after, by: .assistant),
                       [.medium: .assistant, .frame: .person], "the assistant changed the medium, not the frame")
        XCTAssertEqual(SourceFacts.authors(authors, from: before, to: SourceFacts(frame: .heliocentric), by: .assistant),
                       [.frame: .person], "given back to the file: no one's")
        XCTAssertEqual(before.value(of: .medium), "vacuum")
        XCTAssertNil(before.value(of: .magnitudes))
    }

    func testWhatIsSaidIsLaidOverTheSpectrumAsItIsSent() {
        let guessed = spectrum(unitGuess: "Å — values near 6561 read as Å")
        let said = guessed.saying(SourceFacts(medium: .air, spectralUnit: "nm", frame: .barycentric))
        XCTAssertEqual(said.medium, .air)
        XCTAssertEqual(said.spectralUnit, .nanometres)
        XCTAssertEqual(said.segments.first?.spectral, guessed.segments.first?.spectral, "the numbers are in the unit said, not converted")
        XCTAssertEqual(said.observation.frameCorrection, .init(frame: "barycentric", velocity: nil))
        XCTAssertEqual(said.provenance.assumptions, [], "what was said is no longer taken")
        XCTAssertFalse(said.provenance.guessedSpectralUnit)
        XCTAssertEqual(guessed.saying(SourceFacts()), guessed)

        let corrected = spectrum(frame: .init(frame: "heliocentric", velocity: -24_324))
        XCTAssertNil(corrected.saying(SourceFacts(frame: .observed)).observation.frameCorrection)
        XCTAssertEqual(corrected.saying(SourceFacts(frame: .heliocentric)).observation.frameCorrection?.velocity, -24_324,
                       "the file's number stays with its own frame")
    }

    func testAToolSaysAFactOrGivesTheFilesBack() throws {
        let facts = try SourceFacts().changing([.medium: .set("Vacuum"), .spectralUnit: .set("nm"), .frame: .set("heliocentric")])
        XCTAssertEqual(facts, SourceFacts(medium: .vacuum, spectralUnit: "nm", frame: .heliocentric))
        XCTAssertEqual(try facts.changing([.medium: .file, .frame: .file]), SourceFacts(spectralUnit: "nm"))
        XCTAssertEqual(try SourceFacts().changing([.spectralUnit: .set("Å")]).spectralUnit, "a", "by label too, kept by id")
        XCTAssertEqual(try SourceFacts().changing([.magnitudes: .set("ab")]).magnitudes, .ab)
        XCTAssertThrowsError(try SourceFacts().changing([.medium: .set("unknown")]))
        XCTAssertThrowsError(try SourceFacts().changing([.magnitudes: .set("Vega")]), "Vega's zero points are per band")
        XCTAssertNil(SourceFacts(medium: .unknown).medium, "not saying is not a fact")
    }

    func testAFactSaidIsReadBackAndChangesTheCacheKey() throws {
        let facts = SourceFacts(medium: .air, frame: .heliocentric)
        let data = try JSONEncoder().encode(facts)
        XCTAssertEqual(String(decoding: data, as: UTF8.self).contains("\"medium\":\"air\""), true)
        XCTAssertEqual(try JSONDecoder().decode(SourceFacts.self, from: data), facts)

        let descriptor = SpectrumAnalyses.fitLineProfile
        let band = AnalysisBand(lower: 6560, upper: 6563, unit: "Angstrom")
        func key(_ facts: SourceFacts?) -> String? {
            let input = AnalysisInput(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:1", facts: facts)
            let call = try? AnalysisRunner.call(for: AnalysisRequest(analysis: descriptor.id, inputs: [input], band: band),
                                                of: descriptor, runID: "r")
            return call.flatMap { AnalysisRunner.cacheKey(of: $0) }
        }
        XCTAssertNotNil(key(nil))
        XCTAssertNotEqual(key(nil), key(facts), "a run on what the person said is not one on what the file said")
        XCTAssertEqual(key(nil), key(SourceFacts()), "nothing said is the file's")
    }

    // MARK: - One rule for naming a source (0.2)

    private let ids = [UUID(uuidString: "1A2B3C4D-0000-0000-0000-000000000001")!,
                       UUID(uuidString: "1A2B9999-0000-0000-0000-000000000002")!,
                       UUID(uuidString: "77777777-0000-0000-0000-000000000003")!]

    private var candidates: [SourceKey.Candidate] {
        [.init(id: ids[0], identity: "vos:Betelgeuse/a.fits", title: "Betelgeuse", fileName: "a.fits", index: 0, detail: "2012-09-26"),
         .init(id: ids[1], identity: "vos:Betelgeuse/b.fits", title: "Betelgeuse", fileName: "b.fits", index: 1, detail: "2013-01-02"),
         .init(id: ids[2], identity: "/Users/x/sed.csv", title: "sed", fileName: "sed.csv", index: nil)]
    }

    func testEveryKeyAToolTakesNamesOneSource() {
        let table: [(String, UUID?)] = [
            (ids[2].uuidString, ids[2]), (ids[2].uuidString.lowercased(), ids[2]),
            ("0", ids[0]), ("1", ids[1]), (" 1 ", ids[1]),
            ("7777", ids[2]), ("1A2B3C", ids[0]),
            ("vos:Betelgeuse/b.fits", ids[1]),
            ("A.FITS", ids[0]), ("SED", ids[2]), ("Sed.csv", ids[2]),
            ("2", nil), ("nothing", nil), ("", nil),
        ]
        for (key, expected) in table {
            switch SourceKey.resolve(key, among: candidates) {
            case .success(let found): XCTAssertEqual(found.id, expected, "“\(key)”")
            case .failure(let problem):
                XCTAssertNil(expected, "“\(key)”: \(problem.english(in: "Spec Viewer"))")
                XCTAssertEqual(problem, .none(key))
            }
        }
    }

    func testAKeyThatNamesSeveralIsRefusedNamingThem() {
        for key in ["Betelgeuse", "1A2B"] {
            guard case .failure(let problem) = SourceKey.resolve(key, among: candidates),
                  case .ambiguous(_, let matches) = problem else { return XCTFail("“\(key)” names two") }
            XCTAssertEqual(matches.map(\.id), [ids[0], ids[1]])
            let said = problem.english(in: "Remote Analysis")
            XCTAssertTrue(said.contains("Betelgeuse · 2012-09-26 (id 1A2B3C4D)"), said)
            XCTAssertTrue(said.contains("Betelgeuse · 2013-01-02 (id 1A2B9999)"), said)
            XCTAssertTrue(said.contains("sources open in Remote Analysis"), "the screen it was asked of (QA 2026-11-18): \(said)")
        }
    }

    /// A unit made for a text keeps its SI case through its id: a millihertz
    /// is never read back as the megahertz, and a terahertz is read at all.
    func testAMadeUnitsIdReadsBackAsItself() throws {
        for text in ["mHz", "meV", "Mm", "THz"] {
            let unit = try XCTUnwrap(SpectralUnit.parse(text), text)
            XCTAssertEqual(SpectralUnit.unit(withID: unit.id), unit, text)
            XCTAssertEqual(SpectralUnit.kept(unit.id), unit, text)
            XCTAssertEqual(SpectralUnit.parse(unit.machine), unit, "written to a table as itself")
            XCTAssertEqual(try SourceFacts().changing([.spectralUnit: .set(text)]).spectralUnit, unit.id)
        }
    }

    func testAnUnknownMediumReadFromAProjectIsNotSaying() throws {
        let facts = try JSONDecoder().decode(SourceFacts.self, from: Data(#"{"medium":"unknown"}"#.utf8))
        XCTAssertTrue(facts.isEmpty)
    }
}
