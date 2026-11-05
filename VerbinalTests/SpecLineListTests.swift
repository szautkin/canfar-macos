// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Line lists over a spectrum at a redshift (plan 55 tier 1.2): where each
/// line falls, how far the cursor is from one, a line kept as a mark, the
/// figure's legend, and the same through the tools.
@MainActor
final class SpecLineListTests: XCTestCase {
    private func model(medium: Spectrum1D.Medium = .vacuum) throws -> SpecViewerModel {
        let x = Array(stride(from: 6000.0, through: 8000, by: 1))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { _ in 1 }))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .relative, medium: medium, segments: [segment],
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let model = SpecViewerModel(identity: { $0.path })
        model.add(spectrum, id: "s", name: "s", from: URL(fileURLWithPath: "/tmp/lines-\(UUID().uuidString).csv"))
        return model
    }

    func testLinesFallAtTheirRedshiftInTheSpectrumsAirOrVacuum() throws {
        let overlay = SpecLineOverlay.make(lists: ["nebular"], redshift: 0.1, medium: .vacuum, unit: .nanometres)
        let alpha = try XCTUnwrap(overlay.lines.first { $0.name == "Hα" })
        XCTAssertEqual(alpha.x, 656.461 * 1.1, accuracy: 1e-6, "at (1 + z), in the unit shown")
        XCTAssertEqual(overlay.lines.map(\.x), overlay.lines.map(\.x).sorted(), "along the axis")

        let air = SpecLineOverlay.make(lists: ["nebular"], redshift: 0, medium: .air, unit: .angstroms)
        XCTAssertEqual(try XCTUnwrap(air.lines.first { $0.name == "Hα" }).x, 6562.80, accuracy: 0.02)
        XCTAssertEqual(SpecLineOverlay.medium(chosen: nil, file: .air), .air, "an air spectrum: lines in air")
        XCTAssertEqual(SpecLineOverlay.medium(chosen: nil, file: .unknown), .vacuum, "not said: as the lists are written")
        XCTAssertEqual(SpecLineOverlay.medium(chosen: .air, file: .vacuum), .air, "the person's choice first")

        let both = SpecLineOverlay.make(lists: ["nebular", "stellar"], redshift: 0, medium: .vacuum, unit: .angstroms)
        XCTAssertEqual(both.lines.filter { $0.name == "Hα" }.count, 1, "a line in two lists is drawn once")
        XCTAssertTrue(SpecLineOverlay.make(lists: [], redshift: 0, medium: .vacuum, unit: .angstroms).lines.isEmpty)
    }

    func testTheCursorSaysHowFarFromALineInKilometresPerSecond() throws {
        let overlay = SpecLineOverlay.make(lists: ["nebular"], redshift: 0, medium: .vacuum, unit: .angstroms)
        let alpha = try XCTUnwrap(overlay.nearest(to: 6566, within: 5))
        XCTAssertEqual(alpha.name, "Hα")
        XCTAssertNil(overlay.nearest(to: 6400, within: 5), "none near")
        let redder = alpha.observed * (1 + 100_000 / 299_792_458.0)
        XCTAssertEqual(SpecLineOverlay.velocity(of: redder, from: alpha), 100_000, accuracy: 1e-6, "+100 km/s, receding")
    }

    func testAListedLineIsKeptAsAMarkOfThePersons() throws {
        let model = try model(medium: .air)
        model.display.lineLists = ["nebular"]
        model.display.redshift = 0.01
        let overlay = model.lineOverlay(in: .angstroms)
        XCTAssertEqual(overlay.medium, .air, "the spectrum's own medium")
        let alpha = try XCTUnwrap(overlay.lines.first { $0.name == "Hα" })
        let store = MarkStore(persistence: nil)
        let actions = SpecMarkActions(marks: store, viewer: model)
        let mark = try XCTUnwrap(actions.markLine(at: alpha.x, text: alpha.name))
        XCTAssertEqual(mark.text, "Hα")
        XCTAssertEqual(mark.author, .user)
        XCTAssertEqual(SpectralMarks.span(of: mark, in: .angstroms)?.lowerBound ?? 0, alpha.x, accuracy: 1e-6)
    }

    func testTheFigureSaysWhichListsAndWhatZ() async throws {
        let model = try model()
        for _ in 0..<300 where model.plot == nil { try await Task.sleep(for: .milliseconds(10)) }
        model.display.lineLists = ["nebular"]
        model.display.redshift = 0.0234
        let figure = try SpecFigure.make(model: model, region: .whole, marks: [], style: FigureStyle())
        let legend = Dictionary(uniqueKeysWithValues: figure.legend)
        XCTAssertEqual(legend[String(localized: "Lines")], SpectralLineLists.nebular.title)
        XCTAssertEqual(legend[String(localized: "Redshift")], "z = 0.0234")
        XCTAssertFalse(figure.listedLines.isEmpty, "drawn on the figure")
    }

    // MARK: - Through the tools

    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 9))

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    func testAnAssistantShowsListsAtARedshift() async throws {
        let state = AppState()
        let lists = try await call(state, "list_line_lists", "{}")
        XCTAssertTrue(lists.ok, lists.text)
        let all = try XCTUnwrap(lists.body["lists"] as? [[String: Any]])
        XCTAssertEqual(all.compactMap { $0["id"] as? String }, SpectralLineLists.all.map(\.id))
        let alpha = try XCTUnwrap((all.first?["lines"] as? [[String: Any]])?.first { $0["name"] as? String == "Hα" })
        XCTAssertEqual(alpha["airAngstrom"] as? Double ?? 0, 6562.80, accuracy: 0.02)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lines-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,1\n6700,1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await state.specViewer.open(url)
        let shown = try await call(state, "set_spec_view", #"{"lineLists":["nebular","ultraviolet"],"redshift":0.5,"lineMedium":"air"}"#)
        XCTAssertTrue(shown.ok, shown.text)
        let display = try XCTUnwrap(shown.body["display"] as? [String: Any])
        XCTAssertEqual(display["lineLists"] as? [String], ["nebular", "ultraviolet"])
        XCTAssertEqual(display["redshift"] as? Double, 0.5)
        XCTAssertEqual(display["lineMedium"] as? String, "air")
        let refused = try await call(state, "set_spec_view", #"{"lineLists":["nebula"]}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertTrue(refused.text.contains("nebular"), "names the lists there are: \(refused.text)")
        let hidden = try await call(state, "set_spec_view", #"{"lineLists":[],"lineMedium":"file"}"#)
        XCTAssertEqual((hidden.body["display"] as? [String: Any])?["lineLists"] as? [String], [])
    }
}
