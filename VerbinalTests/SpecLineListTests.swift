// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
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
        try await model.waitForPlot()
        model.display.lineLists = ["nebular"]
        model.display.redshift = 0.0234
        let figure = try SpecFigure.make(model: model, region: .whole, marks: [], style: FigureStyle())
        let legend = Dictionary(uniqueKeysWithValues: figure.legend)
        XCTAssertEqual(legend[String(localized: "Lines")], SpectralLineLists.nebular.localizedTitle)
        XCTAssertEqual(legend[String(localized: "Redshift")], "z = \(0.0234.formatted(.number.precision(.fractionLength(0...6))))")
        XCTAssertFalse(figure.listedLines.isEmpty, "drawn on the figure")
    }

    // MARK: - Through the tools


    func testAnAssistantShowsListsAtARedshift() async throws {
        let state = AppState()
        let lists = try await state.callDirectly("list_line_lists", "{}")
        XCTAssertTrue(lists.ok, lists.text)
        let all = try XCTUnwrap(lists.body["lists"] as? [[String: Any]])
        XCTAssertEqual(all.compactMap { $0["id"] as? String }, SpectralLineLists.all.map(\.id))
        let alpha = try XCTUnwrap((all.first?["lines"] as? [[String: Any]])?.first { $0["name"] as? String == "Hα" })
        XCTAssertEqual(alpha["airAngstrom"] as? Double ?? 0, 6562.80, accuracy: 0.02)

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lines-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,1\n6700,1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await state.specViewer.open(url)
        let shown = try await state.callDirectly("set_spec_view", #"{"lineLists":["nebular","ultraviolet"],"redshift":0.5,"lineMedium":"air"}"#)
        XCTAssertTrue(shown.ok, shown.text)
        let display = try XCTUnwrap(shown.body["display"] as? [String: Any])
        XCTAssertEqual(display["lineLists"] as? [String], ["nebular", "ultraviolet"])
        XCTAssertEqual(display["redshift"] as? Double, 0.5)
        XCTAssertEqual(display["lineMedium"] as? String, "air")
        let refused = try await state.callDirectly("set_spec_view", #"{"lineLists":["nebula"]}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertTrue(refused.text.contains("nebular"), "names the lists there are: \(refused.text)")
        let hidden = try await state.callDirectly("set_spec_view", #"{"lineLists":[],"lineMedium":"file"}"#)
        XCTAssertEqual((hidden.body["display"] as? [String: Any])?["lineLists"] as? [String], [])
    }

    /// A redshift typed a key at a time is the one that comes out: a field that takes its number at each key
    /// rewrites "0." as "0", as the FITS Viewer's cuts did (QA 100, V11).
    func testARedshiftTypedKeyByKeyIsTheOneTyped() throws {
        for (text, wanted) in [("0.3", 0.3), ("0.05", 0.05), ("-0.001", -0.001), ("1.02", 1.02)] {
            let model = try self.model()
            model.display.lineLists = ["nebular"]
            let bar = SpecPlotToolbar(model: model).environment(\.controlIDPrefix, "spec")
            try LaidOut.window(bar.frame(width: 900, height: 160), CGSize(width: 900, height: 160)) { host in
                let field = try XCTUnwrap(LaidOut.views(NSTextField.self, in: host).first(where: \.isEditable))
                let window = try XCTUnwrap(field.window)
                XCTAssertTrue(window.makeFirstResponder(field))
                let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
                editor.selectAll(nil)
                for (typed, key) in zip(1..., text) {
                    editor.insertText(String(key), replacementRange: editor.selectedRange())
                    LaidOut.spin(0.1)
                    XCTAssertEqual(editor.string, String(text.prefix(typed)), "the field rewrote what was being typed")
                }
                window.makeFirstResponder(nil)
                LaidOut.spin(0.2)
            }
            XCTAssertEqual(model.display.redshift, wanted, accuracy: 1e-9, text)
        }
    }
}
