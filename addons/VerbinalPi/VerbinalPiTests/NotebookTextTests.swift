// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalPi

/// The text a notebook shows: tracebacks, highlighted code, HTML outputs, source lines.
final class NotebookTextTests: XCTestCase {

    private func colour(of word: String, in text: NSAttributedString) -> NSColor? {
        let range = (text.string as NSString).range(of: word)
        guard range.location != NSNotFound else { return nil }
        return text.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor
    }

    func testAnEmptyResetEndsTheColour() {
        let text = AnsiColorParser.parse("\u{1b}[1;31mred\u{1b}[m plain")
        XCTAssertEqual(text.string, "red plain")
        XCTAssertEqual(colour(of: "red", in: text), .systemRed)
        XCTAssertEqual(colour(of: "plain", in: text), .labelColor)
    }

    func testExtendedColourNumbersAreNotCodes() {
        // The trailing 31 and 0 belong to the colour.
        let text = AnsiColorParser.parse("\u{1b}[32mgreen \u{1b}[38;5;31ma\u{1b}[38;2;0;31;0mb \u{1b}[91mc")
        XCTAssertEqual(text.string, "green ab c")
        XCTAssertEqual(colour(of: "a", in: text), .labelColor)
        XCTAssertEqual(colour(of: "b", in: text), .labelColor)
        XCTAssertEqual(colour(of: "c", in: text), .systemRed)
    }

    private func tokens(_ source: String, _ kind: PythonToken.Kind) -> [String] {
        PythonHighlighter.tokens(in: source).filter { $0.kind == kind }
            .map { (source as NSString).substring(with: $0.range) }
    }

    func testAHashInAStringIsNotAComment() {
        let source = "c = \"#ff0000\"  # don't\nu = f'a#b'"
        XCTAssertEqual(tokens(source, .comment), ["# don't"])
        XCTAssertEqual(tokens(source, .string), ["\"#ff0000\"", "f'a#b'"])
    }

    func testNamesHoldNoNumbersAndAnOpenQuoteEndsWithItsLine() {
        let source = "hdu0 = m31 + x1 + 2.5e3 + 0x1F\ns = 'open\nt = 'u'"
        XCTAssertEqual(Set(tokens(source, .number)), ["2.5e3", "0x1F"])
        XCTAssertEqual(tokens(source, .string), ["'u'"])
    }

    func testEscapedBracketsSurviveAndStylesDoNot() {
        let html = """
        <style scoped>.dataframe { color: red }</style>
        <i>&lt;Table length=42&gt;</i><br/>a &amp;lt; b &#39;c&#x27;
        """
        XCTAssertEqual(SimpleHtmlRenderer.render(html), "<Table length=42>\na &lt; b 'c'")
    }

    func testWindowsLineEndingsSplitIntoLines() {
        XCTAssertEqual(NotebookParser.splitSourceLines("a\r\nb\r\nc"), ["a\r\n", "b\r\n", "c"])
    }

    @MainActor
    func testARawCellStaysRawAndIsNotRun() async throws {
        let json = """
        {"nbformat": 4, "nbformat_minor": 5, "metadata": {},
         "cells": [{"cell_type": "raw", "id": "r", "metadata": {}, "source": ["x"]}]}
        """
        let opened = try NotebookFile.open(Data(json.utf8))
        let cell = try XCTUnwrap(opened.cells.first)
        XCTAssertEqual(cell.cellType, .raw)
        let model = NotebookModel()
        await model.runCell(cell)
        XCTAssertEqual(model.kernelState, .stopped)
    }

    func testNotebooksHaveTheirOwnDocumentType() throws {
        let types = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]])
        XCTAssertEqual(types.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] },
                       ["org.jupyter.notebook", "public.python-script"])
    }
}
