// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import MCPCore

final class JSONRPCTests: XCTestCase {

    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    // MARK: - ID round-trip

    func testIDEncodesAsInteger() throws {
        let id = JSONRPCID.int(42)
        let bytes = try encoder.encode(id)
        XCTAssertEqual(String(data: bytes, encoding: .utf8), "42")
    }

    func testIDEncodesAsString() throws {
        let id = JSONRPCID.string("abc")
        let bytes = try encoder.encode(id)
        XCTAssertEqual(String(data: bytes, encoding: .utf8), "\"abc\"")
    }

    func testIDEncodesAsNull() throws {
        let id = JSONRPCID.null
        let bytes = try encoder.encode(id)
        XCTAssertEqual(String(data: bytes, encoding: .utf8), "null")
    }

    func testIDDecodesAllShapes() throws {
        XCTAssertEqual(try decoder.decode(JSONRPCID.self, from: Data("42".utf8)), .int(42))
        XCTAssertEqual(try decoder.decode(JSONRPCID.self, from: Data("\"abc\"".utf8)), .string("abc"))
        XCTAssertEqual(try decoder.decode(JSONRPCID.self, from: Data("null".utf8)), .null)
    }

    // MARK: - Request

    func testRequestRoundTripWithParams() throws {
        let original = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"foo"}}"#
        let req = try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8))
        XCTAssertEqual(req.method, "tools/call")
        XCTAssertEqual(req.id, .int(1))
        XCTAssertNotNil(req.params)
        // Re-encode and ensure semantically equivalent (key order may shift).
        let reEncoded = try encoder.encode(req)
        let reDecoded = try decoder.decode(JSONRPCRequest.self, from: reEncoded)
        XCTAssertEqual(reDecoded.method, "tools/call")
        XCTAssertEqual(reDecoded.id, .int(1))
        XCTAssertEqual(reDecoded.params, req.params)
    }

    func testRequestWithoutParams() throws {
        let original = #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#
        let req = try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8))
        XCTAssertEqual(req.method, "tools/list")
        XCTAssertNil(req.params)
    }

    func testRequestWithStringIDRoundTrips() throws {
        let original = #"{"jsonrpc":"2.0","id":"abc","method":"tools/list"}"#
        let req = try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8))
        XCTAssertEqual(req.id, .string("abc"))
        XCTAssertEqual(req.method, "tools/list")
    }

    // A *present-but-malformed* id (e.g. an array) must surface as a
    // DecodingError rather than silently collapsing to .null. .null is the
    // absent-id (notification) form; coercing a malformed id into it would
    // masquerade as a notification and break request/response correlation.
    func testRequestWithMalformedArrayIDThrows() {
        let original = #"{"jsonrpc":"2.0","method":"x","id":[1,2,3]}"#
        XCTAssertThrowsError(
            try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8))
        ) { error in
            XCTAssertTrue(error is DecodingError, "expected DecodingError, got \(error)")
        }
    }

    func testRequestWithMalformedObjectIDThrows() {
        let original = #"{"jsonrpc":"2.0","method":"x","id":{"k":"v"}}"#
        XCTAssertThrowsError(
            try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8))
        ) { error in
            XCTAssertTrue(error is DecodingError, "expected DecodingError, got \(error)")
        }
    }

    func testRequestWithABooleanOrFractionalIDThrows() {
        for id in ["true", "false", "1.5"] {
            let original = #"{"jsonrpc":"2.0","method":"x","id":"# + id + "}"
            XCTAssertThrowsError(try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8)), id) { error in
                XCTAssertTrue(error is DecodingError, "expected DecodingError, got \(error)")
            }
        }
    }

    // A genuinely absent id key still decodes to .null (notification),
    // unchanged from prior behavior — this is what guards the
    // absent-vs-malformed distinction.
    func testRequestWithAbsentIDDecodesToNull() throws {
        let original = #"{"jsonrpc":"2.0","method":"notify"}"#
        let req = try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8))
        XCTAssertEqual(req.id, .null)
        XCTAssertEqual(req.method, "notify")
    }

    // An explicit `id: null` also decodes to .null (the absent-id form).
    func testRequestWithExplicitNullIDDecodesToNull() throws {
        let original = #"{"jsonrpc":"2.0","id":null,"method":"notify"}"#
        let req = try decoder.decode(JSONRPCRequest.self, from: Data(original.utf8))
        XCTAssertEqual(req.id, .null)
    }

    // MARK: - Response

    private func encodedObject(_ response: JSONRPCResponse) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: try encoder.encode(response)) as? NSDictionary)
    }

    func testSuccessResponseEncodesResult() throws {
        let response = JSONRPCResponse.success(id: .int(7), result: Data("{\"ok\":true}".utf8))
        XCTAssertEqual(try encodedObject(response), ["jsonrpc": "2.0", "id": 7, "result": ["ok": true]] as NSDictionary)
    }

    func testFailureResponseEncodesError() throws {
        let err = JSONRPCErrorPayload(code: -32601, message: "method not found")
        let response = JSONRPCResponse.failure(id: .int(7), error: err)
        XCTAssertEqual(try encodedObject(response), ["jsonrpc": "2.0", "id": 7,
                                                     "error": ["code": -32601, "message": "method not found"]] as NSDictionary)
    }

    /// The bridge answers a down app with such a failure (ticket 008): read back with either kind of id.
    func testFailureResponseRoundTrips() throws {
        for id in [JSONRPCID.int(7), .string("abc")] {
            let payload = JSONRPCErrorPayload(code: JSONRPCErrorCode.serviceUnavailable,
                                              message: "Verbinal app is not running.")
            let data = try encoder.encode(JSONRPCResponse.failure(id: id, error: payload))
            let decoded = try decoder.decode(JSONRPCResponse.self, from: data)
            XCTAssertEqual(decoded.id, id)
            XCTAssertEqual(decoded.error?.code, JSONRPCErrorCode.serviceUnavailable)
            XCTAssertEqual(decoded.error?.message, "Verbinal app is not running.")
            XCTAssertNil(decoded.result, "a failure must not also carry a result")
        }
    }

    func testResponseDecodesError() throws {
        let payload = #"{"jsonrpc":"2.0","id":1,"error":{"code":-32601,"message":"nope"}}"#
        let resp = try decoder.decode(JSONRPCResponse.self, from: Data(payload.utf8))
        XCTAssertEqual(resp.error?.code, -32601)
        XCTAssertEqual(resp.error?.message, "nope")
        XCTAssertNil(resp.result)
    }

    // MARK: - JSONValue

    func testJSONValueRoundTrip() throws {
        let value = JSONValue.object([
            "list": .array([.int(1), .string("two"), .null, .double(3.14)]),
            "flag": .bool(true)
        ])
        let bytes = try encoder.encode(value)
        let decoded = try decoder.decode(JSONValue.self, from: bytes)
        XCTAssertEqual(decoded, value)
    }

    // MARK: - Envelope rules

    func testANotificationIsEncodedWithoutAnID() throws {
        let bytes = try encoder.encode(JSONRPCRequest(id: .null, method: "notify"))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertNil(object["id"])
    }

    func testAFrameThatIsNoResponseIsNotDecodedAsOne() {
        for frame in [#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#,
                      #"{"jsonrpc":"1.0","id":1,"result":{}}"#,
                      #"{"jsonrpc":"2.0","id":1,"result":{},"error":{"code":1,"message":"m"}}"#] {
            XCTAssertThrowsError(try decoder.decode(JSONRPCResponse.self, from: Data(frame.utf8)), frame)
        }
    }

    func testAnIDReadWithJSONSerializationIsATextOrAWholeNumber() throws {
        let ids = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(#"[0,1,"1",true,false,1.5,null]"#.utf8)) as? [Any])
        XCTAssertEqual(ids.map { JSONRPCID(jsonObject: $0) }, [.int(0), .int(1), .string("1"), nil, nil, nil, nil])
    }
}
