// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import XCTest
import VerbinalKit
@testable import Verbinal

/// Spec Viewer's sources of three kinds (plan 55 2.10): spectra, images and
/// photometry, opened by what the file holds, selected and closed alike,
/// kept in a project with their kind, and so for assistants.
@MainActor
final class SpecSourceKindsTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-kinds-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func model() -> SpecViewerModel {
        SpecViewerModel(identity: { FileIdentity.key($0) })
    }

    /// Remote Analysis over `model`, its projects kept in the test's folder.
    private func remote(over model: SpecViewerModel) -> RemoteAnalysisModel {
        RemoteAnalysisModel(workspace: model,
                            projects: SpecProjectStore(mac: MacProjectPlace(root: folder.appendingPathComponent("projects")), persistence: nil))
    }

    private let sed = "band,wavelength [um],flux [mJy],flux_err [mJy]\n2MASS J,1.235,20.1,0.6\nWISE W1,3.4,12.5,0.4\n"

    func testEachFileOpensAsWhatItHolds() async throws {
        let model = model()
        let spectrum = try file("vega.csv", "wavelength [Angstrom],flux\n6550,1\n6560,2\n6570,1\n")
        let photometry = try file("sed.csv", sed)
        let image = try FITSTestFixtures.writeImage()
        defer { try? FileManager.default.removeItem(at: image) }

        guard case .spectrum? = await model.openItem(spectrum) else { return XCTFail("a spectrum's columns") }
        guard case .photometry(let table)? = await model.openItem(photometry) else { return XCTFail("a band column") }
        XCTAssertEqual(table.table.points.map(\.band), ["2MASS J", "WISE W1"])
        XCTAssertNil(model.selected, "no spectrum is shown while photometry is selected")
        XCTAssertEqual(model.selectedPhotometry?.id, table.id)
        guard case .image(let opened)? = await model.openItem(image) else { return XCTFail("a 2D FITS image") }
        XCTAssertEqual(opened.facts.width, 16)
        XCTAssertEqual(opened.title, "TESTFIELD")
        XCTAssertEqual(model.selectedImage?.id, opened.id)

        let again = await model.open(photometry)
        XCTAssertNil(again, "open answers a spectrum: photometry is selected, already open")
        XCTAssertEqual(model.photometry.count, 1, "not opened twice")
        model.close(opened.id)
        model.close(table.id)
        XCTAssertEqual(model.selected?.url.lastPathComponent, "vega.csv")
        XCTAssertFalse(model.isEmpty)
    }

    func testPhotometryItCannotReadIsRefusedSayingWhy() async throws {
        let model = model()
        let opened = await model.openItem(try file("vega.csv", "band,wavelength [um],vega_mag\nJ,1.2,10\nH,1.6,9\n"))
        XCTAssertNil(opened)
        XCTAssertTrue(model.document.state.problem?.message.contains("not AB") == true, "\(String(describing: model.document.state.problem))")
    }

    /// Plan 59 1.5 (S5): a `mag` column that does not say its system was
    /// taken for AB. It is refused with its way out, which the person
    /// presses — or an assistant gives — and the table opens, said by them.
    func testMagnitudesThatDoNotSayTheirSystemOpenOnThePersonsWord() async throws {
        let model = model()
        let url = try file("sed.csv", "band,wavelength [um],mag,mag_err\nJ,1.235,10.0,0.02\nH,1.662,9.5,0.02\n")
        let refused = await model.openItem(url)
        XCTAssertNil(refused)
        XCTAssertTrue(model.document.state.problem?.message.contains("do not say their system") == true,
                      "\(String(describing: model.document.state.problem))")
        let remedy = try XCTUnwrap(model.openRemedy, "the banner offers the way out")
        XCTAssertEqual(remedy.facts, SourceFacts(magnitudes: .ab))

        guard case .photometry(let table)? = await model.openItem(remedy.url, said: remedy.facts) else { return XCTFail("opens on their word") }
        XCTAssertNil(model.openRemedy)
        XCTAssertEqual(table.facts.magnitudes, .ab)
        XCTAssertEqual(table.table.magnitudes, .said)
        XCTAssertTrue(SpecItemFacts.photometry(table).rows.contains { $0.1 == "AB — you said" })

        let vega = await model.openItem(try file("vega.csv", "band,wavelength [um],vega_mag\nJ,1.2,10\nH,1.6,9\n"))
        XCTAssertNil(vega)
        XCTAssertNil(model.openRemedy, "Vega has no such way out")
    }

    /// open_spectrum's own part (its folder rules are tested apart): told
    /// what would open the table, then opening it with `magnitudes: "AB"`.
    func testAnAssistantGivesTheWordWhenItOpensTheTable() async throws {
        let state = AppState()
        let url = try file("sed.csv", "band,wavelength [um],mag\nJ,1.235,10.0\nH,1.662,9.5\n")
        let refusal = await state.readRefusal(url, said: SourceFacts())
        let refused = try XCTUnwrap(refusal)
        XCTAssertTrue("\(refused)".contains("magnitudes \"AB\""), "says how: \(refused)")
        let said = try SourceFacts().changing(SetSpectrumFactsTool.Facts(medium: nil, spectralUnit: nil, frame: nil, magnitudes: "AB").changes)
        let none = await state.readRefusal(url, said: said)
        XCTAssertNil(none)
        _ = await state.specViewer.openItem(url, said: said)
        XCTAssertEqual(state.specViewer.photometry.first?.facts.magnitudes, .ab)
        let again = await state.readRefusal(url, said: SourceFacts())
        XCTAssertNil(again, "open already: nothing to refuse")
    }

    func testAProjectKeepsEachKindAndOpensThemAgain() async throws {
        let model = model()
        _ = await model.openItem(try file("vega.csv", "wavelength [Angstrom],flux\n6550,1\n6560,2\n6570,1\n"))
        let image = try FITSTestFixtures.writeImage()
        defer { try? FileManager.default.removeItem(at: image) }
        _ = await model.openItem(image)
        _ = await model.openItem(try file("sed.csv", sed))
        let tile = remote(over: model)
        let session = tile.session
        try await session.createProject(named: "Three_kinds", in: .mac, adding: true)
        let kept = try XCTUnwrap(session.projects.open?.project.sources)
        XCTAssertEqual(kept.map(\.kind), [nil, .image, .photometry], "a spectrum's kind is left out, as older projects have it")

        session.closeProject()
        XCTAssertTrue(model.isEmpty)
        let missing = try await session.openProject(.init(name: "Three_kinds", place: .mac)) { source in
            URL(fileURLWithPath: source.identity)
        }
        XCTAssertEqual(missing, [])
        XCTAssertEqual([model.sources.count, model.images.count, model.photometry.count], [1, 1, 1])
        XCTAssertNotNil(model.selectedPhotometry, "selected as it was")
        session.closeProject()
    }

    func testAssistantsSeeSelectAndCloseEachKind() async throws {
        let state = AppState()
        let viewer = state.specViewer
        _ = await viewer.openItem(try file("vega.csv", "wavelength [Angstrom],flux\n6550,1\n6560,2\n6570,1\n"))
        _ = await viewer.openItem(try file("sed.csv", sed))
        var snapshot = SpecViewSnapshot(viewer, onScreen: false)
        XCTAssertEqual(snapshot.photometry.map(\.points.count), [2])
        XCTAssertEqual(snapshot.selectedKind, "photometry")
        let spectrum = try viewer.source(named: "vega.csv")
        viewer.selectedID = spectrum.id
        snapshot = SpecViewSnapshot(viewer, onScreen: false)
        XCTAssertEqual(snapshot.selectedKind, "spectrum")
        let table = try viewer.source(named: "sed")
        XCTAssertEqual(table.kind, .photometry, "photometry by its title")
        viewer.close(table.id)
        XCTAssertEqual(SpecViewSnapshot(viewer, onScreen: false).photometry.count, 0)
        for id in viewer.sources.map(\.id) { viewer.close(id) }
    }

    /// Two epochs of one star, one choice each: told apart in the list by
    /// when they were observed (seen live, 2026-11-10: "Betelgeuse ·
    /// Normalized" twice).
    func testTheListTellsTwoEpochsOfOneStarApart() throws {
        func epoch(_ date: String?) throws -> SpecSource {
            var observation = Spectrum1D.Observation()
            observation.object = "Betelgeuse"
            observation.dateObs = date
            let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .nanometres, fluxUnit: .relative,
                                                    segments: [.make(spectral: [500, 501], flux: [1, 1], uncertainty: nil)!],
                                                    observation: observation, provenance: .init(reader: "test", hdu: 0, detail: "")))
            return SpecSource(url: URL(fileURLWithPath: "/x/\(date ?? "none").fits"), identity: "x",
                              choices: [SpectrumChoice(id: "hdu0/0", name: "Normalized", spectrum: spectrum)])
        }
        let (february, september) = (try epoch("2012-02-14"), try epoch("2012-09-26"))
        XCTAssertEqual(february.title, september.title)
        XCTAssertEqual(february.listDetail, "Normalized · 2012-02-14")
        XCTAssertEqual(september.listDetail, "Normalized · 2012-09-26")
        XCTAssertEqual(try epoch(nil).listDetail, "Normalized", "no date: the choice alone")
    }

    /// The SED's log axes, drawn: on log axes of its own domains, Swift
    /// Charts trapped laying out the bands' annotations — the app stopped on
    /// opening this very table (2026-11-10). Its domains are the points'.
    func testTheSEDIsDrawnOnLogAxesOfItsOwnPoints() async throws {
        let model = model()
        let text = """
            band,wavelength [um],flux [mJy],flux_err [mJy]
            "2MASS J",1.235,1.019e+04,3.1e+02
            "2MASS H",1.662,1.036e+04,3.1e+02
            "2MASS Ks",2.159,8983,2.7e+02
            "WISE W1",3.353,5691,1.7e+02
            "WISE W2",4.603,3671,1.1e+02
            "WISE W3",11.56,782.9,23
            "WISE W4",22.08,234.5,7
            """
        guard case .photometry(let sed)? = await model.openItem(try file("sed-3500K.csv", text + "\n")) else {
            return XCTFail("a band column")
        }
        let x = SpecPhotometryPlot.logDomain(sed.table.points.map(\.spectral))
        XCTAssertLessThan(x.lowerBound, 1.235)
        XCTAssertGreaterThan(x.upperBound, 22.08)
        XCTAssertGreaterThan(x.lowerBound, 0, "nothing at or below zero on a log axis")
        let y = SpecPhotometryPlot.logDomain(sed.table.points.flatMap { point in
            [point.flux - (point.sigma ?? 0), point.flux + (point.sigma ?? 0)]
        })
        XCTAssertLessThan(y.lowerBound, 234.5 - 7)
        XCTAssertGreaterThan(y.upperBound, 1.036e4 + 310)
        XCTAssertEqual(SpecPhotometryPlot.logDomain([5]).contains(5), true, "one point has room around it")
        XCTAssertEqual(SpecPhotometryPlot.logDomain([0, -1]), 1...10, "none drawable: a decade, never zero")

        // Read at 1, 2 and 5 of each decade; every digit when that is too few.
        XCTAssertEqual(SpecPhotometryPlot.logTicks(x), [1, 2, 5, 10, 20])
        XCTAssertEqual(SpecPhotometryPlot.logTicks(y), [200, 500, 1000, 2000, 5000, 10000])
        XCTAssertEqual(SpecPhotometryPlot.logTicks(3...8), [3, 4, 5, 6, 7, 8])
        let wide = SpecPhotometryPlot.logTicks(0.9e-3...1.1e5)
        XCTAssertEqual(wide.count, 9, "\(wide): over four decades, the decades alone")
        for (tick, expected) in zip(wide, [1e-3, 1e-2, 0.1, 1, 10, 100, 1000, 1e4, 1e5]) {
            XCTAssertEqual(tick, expected, accuracy: expected * 1e-12)
        }
        // At the size seen live: J's name above; H's would cover it, so
        // below; Ks's above would cover H's below, so below too; the WISE
        // bands, apart, above. No two names cover each other.
        let named = sed.table.points.map { ($0.spectral, $0.flux, $0.band) }
        let plot = SpecPhotometryPlot.plotArea(CGSize(width: 456, height: 760))
        let below = SpecPhotometryPlot.namedBelow(named, x: x, y: y, plot: plot)
        XCTAssertEqual(below, [1, 2])
        let frames = named.indices.compactMap {
            SpecPhotometryPlot.nameFrame(named[$0], below: below.contains($0), x: x, y: y, plot: plot)
        }
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] { XCTAssertFalse(a.intersects(b), "\(a) covers \(b)") }
        }
        let apart = [(1.0, 10.0, "U" as String?), (10.0, 100.0, "K"), (100.0, 1000.0, "W4")]
        XCTAssertEqual(SpecPhotometryPlot.namedBelow(apart, x: 0.5...200, y: 5...2000, plot: plot), [], "apart: all above")

        let renderer = ImageRenderer(content: SpecPhotometryPlot(photometry: sed).frame(width: 640, height: 400))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage, "drawn, its bands named")
        XCTAssertEqual(image.width, 640)
    }
}
