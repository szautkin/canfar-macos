// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
@testable import VerbinalKit

/// Argument spellings with acronyms, and ranges wherever a value is.
final class ToolInputSpellingTests: XCTestCase {

    private func check(_ schema: String, _ arguments: String) throws -> ToolInputSchema.ArgumentCheck {
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(schema.utf8))
        return ToolInputSchema.check(schema: value, arguments: Data(arguments.utf8))
    }

    func testAnAcronymIsOneWord() throws {
        for (name, snake) in [("observationID", "observation_id"), ("thumbnailURL", "thumbnail_url"),
                              ("ADQLQuery", "adql_query"), ("rowIDs", "row_ids"), ("proposalId", "proposal_id")] {
            XCTAssertEqual(ToolInputSchema.snakeCase(name), snake)
        }
        XCTAssertEqual(ToolInputSchema.declaredSpellings(["image_id": .null])["imageID"], "image_id")
        XCTAssertEqual(ToolInputSchema.declaredSpellings(["imageID": .null])["image_id"], "imageID")
    }

    func testAListsItemsAreHeldToTheirRange() throws {
        let schema = #"{"type":"object","properties":{"hdus":{"type":"array","items":{"type":"integer","minimum":1}}}}"#
        XCTAssertEqual(try check(schema, #"{"hdus":[1,0]}"#), .refused("`hdus[1]` is at least 1, not 0"))
    }

    func testTheStricterBoundIsNamedAndALargeWholeNumberIsWhole() throws {
        let schema = """
        {"type":"object","properties":{"n":{"type":"integer","minimum":0,"exclusiveMinimum":5},
         "m":{"type":"integer","exclusiveMaximum":10},"big":{"type":"integer","minimum":0}}}
        """
        XCTAssertEqual(try check(schema, #"{"n":3}"#), .refused("`n` is at least 6, not 3"))
        XCTAssertEqual(try check(schema, #"{"m":10}"#), .refused("`m` is at most 9, not 10"))
        let big = #"{"big":9223372036854775807}"#
        XCTAssertEqual(try check(schema, big), .accepted(Data(big.utf8)))
    }

    func testAnObjectWithNoPropertiesStillForbidsOthers() throws {
        guard case .refused(let why) = try check(#"{"type":"object","additionalProperties":false}"#, #"{"x":1}"#) else {
            return XCTFail("accepted")
        }
        XCTAssertTrue(why.hasPrefix("unknown argument(s)"), why)
    }
}
