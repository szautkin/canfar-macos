// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit
@testable import MCPCore

final class ToolInputSchemaTests: XCTestCase {

    private func parse(_ json: String) -> JSONValue {
        try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    }

    func testRejectsNonObjectSchema() {
        let problems = ToolInputSchema.problems(in: parse(#""string""#))
        XCTAssertEqual(problems, ["schema must be a JSON object"])
    }

    func testRejectsNonObjectType() {
        let problems = ToolInputSchema.problems(in: parse(#"{"type":"array","items":{}}"#))
        XCTAssertTrue(problems.contains { $0.contains("type must be") }, "\(problems)")
    }

    func testRequiredMustBeDeclaredInProperties() {
        let problems = ToolInputSchema.problems(in: parse(#"""
        {"type":"object","properties":{"a":{"type":"string"}},"required":["b"]}
        """#))
        XCTAssertTrue(problems.contains { $0.contains("required \"b\"") }, "\(problems)")
    }

    func testValidObjectSchemaHasNoProblems() {
        let problems = ToolInputSchema.problems(in: parse(#"""
        {"type":"object","properties":{"id":{"type":"string"}},"required":["id"],"additionalProperties":false}
        """#))
        XCTAssertEqual(problems, [])
    }

    private let strictSchema = #"""
    {"type":"object","properties":{"downloaded_observation_id":{"type":"string"},"proposalId":{"type":"string"}},"additionalProperties":false}
    """#

    private func check(_ arguments: String) -> ToolInputSchema.ArgumentCheck {
        ToolInputSchema.check(schema: parse(strictSchema), arguments: Data(arguments.utf8))
    }

    private func object(_ result: ToolInputSchema.ArgumentCheck) -> [String: JSONValue]? {
        guard case .accepted(let data) = result else { return nil }
        return ToolInputSchema.argumentObject(in: data)
    }

    func testDeclaredSpellingPassesUnchanged() {
        let raw = #"{"downloaded_observation_id":"x"}"#
        XCTAssertEqual(check(raw), .accepted(Data(raw.utf8)))
    }

    /// Tools decode with a plain JSONDecoder, so an alias must reach them
    /// under the declared name — passing it through would drop an optional
    /// argument silently.
    func testAliasIsRenamedToTheDeclaredSpelling() {
        XCTAssertEqual(object(check(#"{"downloadedObservationId":"x"}"#)),
                       ["downloaded_observation_id": .string("x")])
        XCTAssertEqual(object(check(#"{"proposal_id":"u"}"#)),
                       ["proposalId": .string("u")])
    }

    func testUnknownArgumentIsRefusedByName() {
        guard case .refused(let why) = check(#"{"downloaded_observation_id":"x","extra":1}"#) else {
            return XCTFail("expected refusal")
        }
        XCTAssertTrue(why.contains("extra"), why)
        XCTAssertTrue(why.contains("downloaded_observation_id"), why)
    }

    func testTwoSpellingsOfOneArgumentAreRefused() {
        guard case .refused(let why) = check(#"{"proposalId":"a","proposal_id":"b"}"#) else {
            return XCTFail("expected refusal")
        }
        XCTAssertTrue(why.contains("proposalId") && why.contains("proposal_id"), why)
    }

    func testNullAndEmptyArgumentsAreAnEmptyObject() {
        XCTAssertEqual(check("null"), .accepted(Data("null".utf8)))
        XCTAssertEqual(check(""), .accepted(Data()))
    }

    func testCamelCaseLeavesNamesWithoutUnderscoresAlone() {
        XCTAssertEqual(ToolInputSchema.camelCase("proposalId"), "proposalId")
        XCTAssertEqual(ToolInputSchema.camelCase("foo_bar_baz"), "fooBarBaz")
        XCTAssertEqual(ToolInputSchema.snakeCase("proposalId"), "proposal_id")
        // An id as an answer spells it, passed back as the tool spells it (handout 31).
        XCTAssertEqual(ToolInputSchema.declaredSpellings(["proposalId": .object([:])])["proposalID"], "proposalId")
        XCTAssertEqual(ToolInputSchema.declaredSpellings(["rowID": .object([:])])["rowId"], "rowID")
        XCTAssertNil(ToolInputSchema.idSpelling("ID"))
    }

    // MARK: - Nested (plan 30 S2)

    /// A bulk tool's items, each an object of its own.
    private let bulk = """
    {"type":"object","additionalProperties":false,"required":["items"],"properties":{
      "items":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["publisher_id"],
        "properties":{"publisher_id":{"type":"string"},"text":{"type":"string"},"rating":{"type":"integer"}}}}}}
    """

    /// The QA pass's call: the fields nested under a key the item does not
    /// take. It was accepted, wrote nothing, and said it had.
    func testAnItemsUnknownKeyIsRefusedNamingWhere() {
        let result = ToolInputSchema.check(schema: parse(bulk), arguments: Data(#"""
        {"items":[{"publisher_id":"a"},{"publisher_id":"b","notes":{"text":"x","rating":3}}]}
        """#.utf8))
        guard case .refused(let why) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(why.contains("unknown argument(s) in `items[1]` [\"notes\"]"), why)
        XCTAssertTrue(why.contains("publisher_id"), "says what it takes: \(why)")
    }

    func testAnItemsAliasIsRenamedAndItsNumberKept() throws {
        let result = ToolInputSchema.check(schema: parse(bulk), arguments: Data(#"{"items":[{"publisherId":"a","rating":3}]}"#.utf8))
        guard case .accepted(let data) = result else { return XCTFail("\(result)") }
        let item = try XCTUnwrap(JSONDecoder().decode(JSONValue.self, from: data).objectValue?["items"]?.arrayValue?.first?.objectValue)
        XCTAssertEqual(item["publisher_id"], .string("a"))
        XCTAssertEqual(item["rating"], .int(3), "an integer stays one")
    }

    func testANestedObjectsUnknownKeyIsRefused() {
        let schema = parse("""
        {"type":"object","additionalProperties":false,"properties":{
          "region":{"type":"object","additionalProperties":false,"properties":{"ra":{"type":"number"},"dec":{"type":"number"}}}}}
        """)
        guard case .refused(let why) = ToolInputSchema.check(schema: schema, arguments: Data(#"{"region":{"ra":1,"decl":2}}"#.utf8)) else {
            return XCTFail()
        }
        XCTAssertTrue(why.contains("in `region` [\"decl\"]"), why)
    }

    // MARK: - What a schema requires (plan 74 A-B1)

    /// `{}` was answered in the decoder's words: "DecodingError.keyNotFound: Key 'mode' not found
    /// in keyed decoding container … CodingKeys(stringValue: "mode", intValue: nil)".
    func testAMissingRequiredArgumentIsNamedWithWhatItTakes() {
        let schema = parse("""
        {"type":"object","additionalProperties":false,"required":["mode"],"properties":{
          "mode":{"type":"string","enum":["search","research","fits"]},"tab":{"type":"integer"}}}
        """)
        XCTAssertEqual(ToolInputSchema.check(schema: schema, arguments: Data("{}".utf8)),
                       .refused("`mode` (one of search, research, fits) is required"))
        XCTAssertEqual(ToolInputSchema.check(schema: schema, arguments: Data("null".utf8)),
                       .refused("`mode` (one of search, research, fits) is required"), "no arguments are the empty object")
        XCTAssertEqual(ToolInputSchema.check(schema: schema, arguments: Data(#"{"mode":"fits"}"#.utf8)),
                       .accepted(Data(#"{"mode":"fits"}"#.utf8)))
    }

    func testEachMissingArgumentIsNamedWithItsDescriptionOrType() {
        let schema = parse("""
        {"type":"object","required":["name","adql"],"properties":{
          "name":{"type":"string"},
          "adql":{"type":"string","description":"The query. Written as ADQL."}}}
        """)
        XCTAssertEqual(ToolInputSchema.check(schema: schema, arguments: Data("{}".utf8)),
                       .refused("`name` (a string), `adql` (The query) are required"))
        XCTAssertEqual(ToolInputSchema.check(schema: schema, arguments: Data(#"{"name":"a"}"#.utf8)),
                       .refused("`adql` (The query) is required"))
    }

    func testAnAliasCountsAsTheArgumentItSpells() {
        let schema = parse(#"{"type":"object","required":["publisher_id"],"properties":{"publisher_id":{"type":"string"}}}"#)
        guard case .accepted(let given) = ToolInputSchema.check(schema: schema, arguments: Data(#"{"publisherId":"ivo://x"}"#.utf8)) else {
            return XCTFail("the alias is the argument")
        }
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: given), ["publisher_id": "ivo://x"])
    }

    /// 75-FIX-1: get_session_log took limit 0, −1 and 1e9 and answered 1, 1 and 500 unsaid.
    /// A whole number outside its schema's range is refused, naming the range.
    func testAWholeNumberOutsideItsRangeIsRefused() {
        let schema = parse("""
        {"type":"object","properties":{
          "limit":{"type":"integer","minimum":1,"maximum":500},
          "page":{"type":"integer","minimum":0},
          "top":{"type":"integer","maximum":10},
          "count":{"type":"integer","exclusiveMinimum":0},
          "radius":{"type":"number","minimum":0,"maximum":90}}}
        """)
        func check(_ json: String) -> ToolInputSchema.ArgumentCheck { ToolInputSchema.check(schema: schema, arguments: Data(json.utf8)) }
        XCTAssertEqual(check(#"{"limit":0}"#), .refused("`limit` is from 1 to 500, not 0"))
        XCTAssertEqual(check(#"{"limit":-1}"#), .refused("`limit` is from 1 to 500, not -1"))
        XCTAssertEqual(check(#"{"limit":1000000000}"#), .refused("`limit` is from 1 to 500, not 1000000000"))
        XCTAssertEqual(check(#"{"limit":1e9}"#), .refused("`limit` is from 1 to 500, not 1000000000"))
        XCTAssertEqual(check(#"{"page":-2}"#), .refused("`page` is at least 0, not -2"))
        XCTAssertEqual(check(#"{"top":11}"#), .refused("`top` is at most 10, not 11"))
        XCTAssertEqual(check(#"{"count":0}"#), .refused("`count` is at least 1, not 0"))
        guard case .accepted = check(#"{"limit":500,"page":0,"top":10,"count":1}"#) else { return XCTFail("its ends are inside") }
        guard case .accepted = check(#"{"radius":180}"#) else { return XCTFail("a measurement's range is its tool's to word") }
        // QA 76-C-2: set_cube_view channel 1.5 was "the arguments are not JSON".
        XCTAssertEqual(check(#"{"page":1.5}"#), .refused("`page` is a whole number, not 1.5"))
        XCTAssertEqual(check(#"{"page":1e30}"#), .refused("`page` is a whole number, not 1e+30"))
        guard case .accepted = check(#"{"page":2.0}"#) else { return XCTFail("2.0 is whole") }
    }

    func testANestedObjectsRequiredKeyIsNamedWhereItIs() {
        let schema = parse("""
        {"type":"object","properties":{"items":{"type":"array","items":{
          "type":"object","required":["rating"],"properties":{"rating":{"type":"integer"}}}}}}
        """)
        XCTAssertEqual(ToolInputSchema.check(schema: schema, arguments: Data(#"{"items":[{"rating":1},{}]}"#.utf8)),
                       .refused("`items[1].rating` (a whole number) is required"))
    }
}

/// A tool that read its arguments wrongly says so in words (plan 74 A-B1).
final class ArgumentProblemTests: XCTestCase {
    private struct Args: Decodable {
        enum Mode: String, Decodable { case search, fits }
        let mode: Mode
        let radius: Double?
        let items: [Item]?
        struct Item: Decodable { let rating: Int }
    }

    private func said(_ json: String) -> String {
        do {
            _ = try JSONDecoder().decode(Args.self, from: Data(json.utf8))
            return "decoded"
        } catch {
            return ArgumentProblem.said(error)
        }
    }

    func testEachDecodingFailureIsSaidWithoutTheCodesInside() {
        XCTAssertEqual(said("{}"), "`mode` is required")
        XCTAssertEqual(said(#"{"mode":"search","radius":"far"}"#), "`radius` must be a number")
        XCTAssertEqual(said(#"{"mode":"volume"}"#), "`mode` is not one of the values it takes (man lists them)")
        XCTAssertEqual(said(#"{"mode":"fits","items":[{"rating":2},{"rating":"x"}]}"#), "`items[1].rating` must be a whole number")
        XCTAssertEqual(said(#"{"mode":"fits","items":{}}"#), "`items` must be a list")
        XCTAssertEqual(said("{"), "the arguments are not JSON: give an object of named arguments")
        XCTAssertEqual(said(#"{"mode":"fits","items":[{"rating":1.5}]}"#),
                       "1.5 does not fit the argument it is given for: a whole number takes no fraction (man gives each argument's type)")
        XCTAssertEqual(said(#"{"mode":"fits","items":[{"rating":99999999999999999999}]}"#),
                       "99999999999999999999 does not fit the argument it is given for: it is out of range (man gives each argument's type)")
        // A type's own decoder refusing the whole value is said, not called bad JSON.
        XCTAssertEqual(ArgumentProblem.said(DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "give one of a or b"))),
                       "give one of a or b")
        XCTAssertEqual(ArgumentProblem.kind(DateInterval.self), "a DateInterval")
        XCTAssertEqual(ArgumentProblem.kind(Set<String>.self), "a list")
        XCTAssertEqual(ArgumentProblem.kind(Int?.self), "a whole number")
        for json in ["{}", #"{"mode":"volume"}"#, #"{"mode":"fits","items":[{"rating":"x"}]}"#] {
            let words = said(json)
            XCTAssertFalse(words.contains("DecodingError") || words.contains("CodingKeys") || words.contains("Swift."), words)
        }
    }

    func testAnErrorNotTheDecodersIsAsItSaysItself() {
        XCTAssertEqual(ArgumentProblem.said(ToolFailureReason.invalidArgument("name is empty")),
                       "\(ToolFailureReason.invalidArgument("name is empty"))")
    }
}
