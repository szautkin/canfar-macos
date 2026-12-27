// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import VerbinalKit
import XCTest
@testable import Verbinal

/// The FITS Viewer's Min and Max fields say the cut they hold, whatever its
/// size, and going through one changes nothing (QA 100, 100-4).
@MainActor
final class CutFieldTests: XCTestCase {

    /// The two fields of a panel of `width`, over an image cut from `min` to `max`.
    private func fields(min: Float, max: Float, width: CGFloat = 220,
                        _ body: ([NSTextField], FITSViewerModel) throws -> Void) rethrows {
        let state = AppState()
        let tab = state.fitsTabHost.addTab()
        FITSTestFixtures.loadRamp(into: tab, path: "/tmp/cuts.fits")
        tab.pixels = [min, max]
        (tab.pixelMin, tab.pixelMax) = (min, max)
        tab.renderParams.minCut = min
        tab.renderParams.maxCut = max
        let panel = FITSRenderControlsView(model: tab, marks: state.marks, canvas: state.fitsMarkEditor)
        try LaidOut.window(panel.frame(width: width), CGSize(width: width, height: 700)) { host in
            let all = LaidOut.views(NSTextField.self, in: host).filter(\.isEditable)
                .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
            try body(Array(all.prefix(2)), tab)
        }
    }

    func testAValueIsWrittenWholeInItsField() {
        for (min, max) in [(4552.01123, 6046.47216796875), (-12345.678912, 65535), (-1.234568e-18, 1.5e-18),
                           (-0.001234568, 0.1234567), (-9_999_999, 1.677722e7)] as [(Float, Float)] {
            fields(min: min, max: max) { fields, _ in
                XCTAssertEqual(fields.count, 2)
                for (field, value) in zip(fields, [min, max]) {
                    let said = field.stringValue
                    let read = (try? Float(said, format: .number)) ?? .nan
                    XCTAssertLessThanOrEqual(abs(read - value), abs(value) * 1e-6, "\(value) is written “\(said)”")
                    let words = (said as NSString).size(withAttributes: [.font: field.font as Any]).width
                    // What AppKit's own cell asks for the words, with its insets.
                    XCTAssertLessThanOrEqual(field.cell?.cellSize.width ?? .infinity, field.bounds.width + 0.5,
                                             "“\(said)”, \(Int(words)) points of words, in \(Int(field.bounds.width))")
                }
            }
        }
    }

    /// A cut typed past the other takes it along: with Max under Min nothing can be drawn, and the image
    /// stayed as it was, not what the fields said (QA 100, V11).
    func testACutTypedPastTheOtherTakesItAlong() throws {
        func type(_ text: String, in field: NSTextField) throws {
            let window = try XCTUnwrap(field.window)
            XCTAssertTrue(window.makeFirstResponder(field))
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            editor.insertText(text, replacementRange: editor.selectedRange())
            window.makeFirstResponder(nil)
            LaidOut.spin(0.2)
        }
        func drawn(_ tab: FITSViewerModel) -> Bool {
            FITSRenderEngine.render(pixels: [0, 1], width: 2, height: 1, params: tab.renderParams) != nil
        }
        try fields(min: 0.2662675, max: 0.3569129) { fields, tab in
            try type("1.5E-18", in: fields[1])
            XCTAssertEqual(tab.renderParams.maxCut, 1.5e-18, "what was typed is kept")
            XCTAssertLessThan(tab.renderParams.minCut, 1.5e-18)
            XCTAssertTrue(drawn(tab))
            try type("7", in: fields[0])
            XCTAssertEqual(tab.renderParams.minCut, 7)
            XCTAssertGreaterThan(tab.renderParams.maxCut, 7)
            XCTAssertTrue(drawn(tab))
        }
        // So large that a thousandth of the values' range is lost in it.
        try fields(min: 0, max: 1) { fields, tab in
            try type("1E9", in: fields[0])
            XCTAssertGreaterThan(tab.renderParams.maxCut, 1e9)
            XCTAssertTrue(drawn(tab))
        }
    }

    /// Types `text` a key at a time, as a person does; the field is not left.
    private func type(_ text: String, keyByKeyIn field: NSTextField) throws {
        let window = try XCTUnwrap(field.window)
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        for (typed, key) in zip(1..., text) {
            editor.insertText(String(key), replacementRange: editor.selectedRange())
            LaidOut.spin(0.1)
            XCTAssertEqual(editor.string, String(text.prefix(typed)), "the field rewrote what was being typed")
        }
    }

    /// Key by key, "0.3" was 0 on its way, and took Min down with it for good;
    /// "1.5e-18" was rewritten at "1.5e-1" (QA 100, V11 on 89f17a4d).
    func testWhatIsTypedIsTheCutOnceItIsWhole() throws {
        for (text, wanted) in [("0.3", 0.3), ("1.5e-18", 1.5e-18), ("-0.25", -0.25)] as [(String, Float)] {
            try fields(min: 0.2662675, max: 0.3569129) { fields, tab in
                try type(text, keyByKeyIn: fields[1])
                XCTAssertEqual(tab.renderParams.maxCut, 0.3569129, "nothing is cut while \(text) is typed")
                XCTAssertEqual(tab.renderParams.minCut, 0.2662675)
                fields[1].window?.makeFirstResponder(nil)
                LaidOut.spin(0.2)
                XCTAssertEqual(tab.renderParams.maxCut, wanted)
                if wanted > 0.2662675 { XCTAssertEqual(tab.renderParams.minCut, 0.2662675, "Min was not passed: it stays") }
                XCTAssertEqual(fields[1].stringValue, CutStyle().format(wanted))
            }
        }
    }

    /// No number leaves the cut as it was; Auto, pressed while a cut is typed, is the cut.
    func testWordsThatAreNoCutChangeNothing() throws {
        try fields(min: 0.25, max: 0.5) { fields, tab in
            try type("abc", keyByKeyIn: fields[1])
            fields[1].window?.makeFirstResponder(nil)
            LaidOut.spin(0.2)
            XCTAssertEqual(tab.renderParams.maxCut, 0.5)
            XCTAssertEqual(fields[1].stringValue, CutStyle().format(0.5))
            try type("0.4", keyByKeyIn: fields[1])
            tab.setCuts((0.1, 0.9))
            LaidOut.spin(0.2)
            fields[1].window?.makeFirstResponder(nil)
            LaidOut.spin(0.2)
            XCTAssertEqual(tab.renderParams.maxCut, 0.9)
        }
    }

    @Observable @MainActor
    final class Front {
        var tab: FITSViewerModel
        init(_ tab: FITSViewerModel) { self.tab = tab }
    }

    private struct FrontControls: View {
        let front: Front
        var body: some View { FITSRenderControlsView(model: front.tab, marks: nil) }
    }

    /// Going to another tab leaves the field: what was typed is the first file's cut, never the other's.
    func testACutTypedBeforeATabIsChangedIsItsOwnFiles() throws {
        let (first, second) = (FITSViewerModel(), FITSViewerModel())
        for (tab, path) in [(first, "/tmp/first.fits"), (second, "/tmp/second.fits")] {
            FITSTestFixtures.loadRamp(into: tab, path: path)
            (tab.renderParams.minCut, tab.renderParams.maxCut) = (0.25, 0.75)
        }
        let front = Front(first)
        try LaidOut.window(FrontControls(front: front).frame(width: 260), CGSize(width: 260, height: 700)) { host in
            let all = LaidOut.views(NSTextField.self, in: host).filter(\.isEditable)
                .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
            try type("0.5", keyByKeyIn: all[1])
            front.tab = second
            LaidOut.spin(0.3)
        }
        XCTAssertEqual(first.renderParams.maxCut, 0.5)
        XCTAssertEqual(second.renderParams.maxCut, 0.75)
        XCTAssertEqual(second.renderParams.minCut, 0.25)
    }

    /// The longest values, in both of the app's languages: read back as they were written, and no wider than the field.
    func testBothLanguagesFitAndAreReadBack() throws {
        let field = NSTextField(string: "")
        field.font = .monospacedSystemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption2).pointSize, weight: .regular)
        for language in ["en_CA", "fr_CA", "fr_FR"] {
            let style = CutStyle(locale: Locale(identifier: language))
            for value in [0, -1.234568e-18, 1.5e-18, -0.001234568, 0.00099999, 6046.472, -9_999_999, 1e7, -3.402823e38] as [Float] {
                let said = style.format(value)
                XCTAssertEqual(style.format(try style.parseStrategy.parse(said)), said, language)
                XCTAssertEqual(try style.parseStrategy.parse(said), value, accuracy: abs(value) * 1e-6, "“\(said)” in \(language)")
                field.stringValue = said
                XCTAssertLessThanOrEqual(field.cell?.cellSize.width ?? .infinity, CutStyle.fieldWidth, "“\(said)” in \(language)")
            }
            XCTAssertThrowsError(try style.parseStrategy.parse("abc"))
        }
        XCTAssertEqual(CutStyle(locale: Locale(identifier: "en_CA")).format(1.5e-18), "1.5E-18")
        XCTAssertEqual(CutStyle(locale: Locale(identifier: "fr_CA")).format(1.5e-18), "1,5E-18")
    }

    /// The field writes seven digits: left as it was written, or typed again
    /// as it was, the cut keeps the value it had.
    func testGoingThroughAFieldKeepsTheCut() throws {
        let min: Float = -12345.678912, max: Float = 1_234_567.25
        try fields(min: min, max: max) { fields, tab in
            let window = try XCTUnwrap(fields.first?.window)
            for field in fields {
                XCTAssertTrue(window.makeFirstResponder(field))
                let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
                let said = editor.string
                editor.selectAll(nil)
                editor.insertText(said, replacementRange: editor.selectedRange())
                window.makeFirstResponder(nil)
                LaidOut.spin(0.2)
            }
            XCTAssertEqual(tab.renderParams.minCut, min)
            XCTAssertEqual(tab.renderParams.maxCut, max)
            let field = try XCTUnwrap(fields.first)
            XCTAssertTrue(window.makeFirstResponder(field))
            let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            editor.insertText("-3E-5", replacementRange: editor.selectedRange())
            window.makeFirstResponder(nil)
            LaidOut.spin(0.2)
            XCTAssertEqual(tab.renderParams.minCut, -3e-5, "a value typed is the cut")
        }
    }
}
