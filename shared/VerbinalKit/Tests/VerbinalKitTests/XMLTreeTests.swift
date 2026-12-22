// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

/// The tree a DataLink answer is read into.
final class XMLTreeTests: XCTestCase {
    private func tree(_ xml: String) throws -> XMLTreeElement {
        try XMLTreeElement.parse(Data(xml.utf8))
    }

    func testTextIsAnElementsOwnWithItsCDATAAndNamesAreLocal() throws {
        let root = try tree(#"<v:a xmlns:v="urn:v" k="1">x &amp; <v:b><![CDATA[<in>]]></v:b> y</v:a>"#)
        XCTAssertEqual(root.name, "a")
        XCTAssertEqual(root.attribute("k"), "1")
        XCTAssertEqual(root.text, "x &  y")
        XCTAssertEqual(root.elements("b").map(\.text), ["<in>"])
    }

    func testDescendantsAreDepthFirstInDocumentOrder() throws {
        let root = try tree("<a><b><c/><d/></b><e><f/></e></a>")
        XCTAssertEqual(root.descendants.map(\.name), ["b", "c", "d", "e", "f"])
    }

    func testEmptyOrMalformedDataSaysWhy() {
        for xml in ["", "<!-- only -->", "<a><b></a>"] {
            XCTAssertThrowsError(try tree(xml), xml) { error in
                guard case XMLTreeElement.Failure.notWellFormed(let why) = error else { return XCTFail("\(error)") }
                XCTAssertFalse(why.isEmpty)
                XCTAssertEqual(error.localizedDescription, why)
            }
        }
    }

    func testNestingIsBounded() throws {
        func nested(_ depth: Int) -> String {
            String(repeating: "<a>", count: depth) + String(repeating: "</a>", count: depth)
        }
        XCTAssertEqual(try tree(nested(XMLTreeElement.maxDepth)).descendants.count, XMLTreeElement.maxDepth - 1)
        XCTAssertThrowsError(try tree(nested(XMLTreeElement.maxDepth + 1))) { error in
            XCTAssertTrue(error.localizedDescription.contains("nested"), error.localizedDescription)
        }
    }
}
