// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import XCTest
@testable import VerbinalKit

/// Plan 97 tier 2: an argument that takes a whole number, such as a line of the activity bar.
final class EventNumberArgumentTests: XCTestCase {
    let type = EventType("a.line", "A line.", arguments: [EventArgument("task", .number("task"), "Only this line.")],
                         fields: [EventField("task", .integer, "Its line.")])

    func occurrence(_ task: Int) -> EventOccurrence {
        EventOccurrence(token: 1, name: "a.line", timestamp: Date(), data: ["task": .int(task)], session: nil)
    }

    func testItTakesAWholeNumberAsJSONGivesIt() throws {
        let catalogue = EventCatalogue([type])
        for given: JSONValue in [.int(3), .double(3)] {
            let matches = try catalogue.filter([type], arguments: ["task": given], session: nil)
            XCTAssertTrue(matches(occurrence(3)), "\(given)")
            XCTAssertFalse(matches(occurrence(4)), "\(given)")
        }
        XCTAssertTrue(try catalogue.filter([type], arguments: [:], session: nil)(occurrence(4)), "none given: every line")
    }

    func testItRefusesWhatIsNotAWholeNumberSayingWhatItTakes() {
        let catalogue = EventCatalogue([type])
        for given: JSONValue in [.string("3"), .double(3.5), .bool(true)] {
            XCTAssertThrowsError(try catalogue.filter([type], arguments: ["task": given], session: nil)) { error in
                XCTAssertEqual(error as? EventReadError, .notAValue(argument: "task", expected: "a whole number"), "\(given)")
            }
        }
    }

    func testItsSchemaIsAnInteger() throws {
        guard case .object(let schema) = type.inputSchema, case .object(let properties)? = schema["properties"],
              case .object(let task)? = properties["task"] else { return XCTFail("a schema with task") }
        XCTAssertEqual(task["type"], .string("integer"))
        XCTAssertNotNil(task["description"])
    }
}
