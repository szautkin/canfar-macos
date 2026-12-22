// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

/// Ticket 001: `JSONReadTool.invoke` synthesises `EmptyArgs` for no-arg tools
/// when arguments are null/empty/`{}` — verified without the former
/// `as! Args` force-cast — and does NOT take that special case for tools
/// with a real `Args` type.
final class JSONReadToolEmptyArgsTests: XCTestCase {

    private struct NoArgsTool: JSONReadTool {
        struct Out: Encodable & Sendable { let ok: Bool }
        let definition = AIToolDefinition.withStaticSchema(
            name: "noargs", description: "no-arg tool",
            schema: #"{"type":"object","properties":{}}"#
        )
        func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Out { Out(ok: true) }
    }

    private struct TypedTool: JSONReadTool {
        struct Args: Decodable & Sendable { let x: Int }
        struct Out: Codable & Sendable { let x: Int }
        let definition = AIToolDefinition.withStaticSchema(
            name: "typed", description: "needs x",
            schema: #"{"type":"object","properties":{"x":{"type":"integer"}}}"#
        )
        func handle(_ args: Args, context: AIToolContext) async throws -> Out { Out(x: args.x) }
    }

    private func ctx() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "test"),
                      proposals: InMemoryProposalStore(),
                      budget: ProposalBudget(limit: 8))
    }

    private func assertData(_ result: ToolResult, file: StaticString = #filePath, line: UInt = #line) {
        guard case .data = result else { return XCTFail("expected .data, got \(result)", file: file, line: line) }
    }
    private func assertFailed(_ result: ToolResult, file: StaticString = #filePath, line: UInt = #line) {
        guard case .failed = result else { return XCTFail("expected .failed, got \(result)", file: file, line: line) }
    }

    func testEmptyArgsToolAcceptsEmptyNullAndBraces() async {
        let tool = NoArgsTool()
        assertData(await tool.invoke(arguments: Data(), context: ctx()))
        assertData(await tool.invoke(arguments: Data("null".utf8), context: ctx()))
        assertData(await tool.invoke(arguments: Data("{}".utf8), context: ctx()))
    }

    func testTypedToolDecodesRealArgs() async {
        let result = await TypedTool().invoke(arguments: Data(#"{"x":5}"#.utf8), context: ctx())
        guard case .data(let bytes) = result else { return XCTFail("expected .data, got \(result)") }
        let out = try? JSONDecoder().decode(TypedTool.Out.self, from: bytes)
        XCTAssertEqual(out?.x, 5)
    }

    func testTypedToolDoesNotTakeEmptyArgsShortcut() async {
        // Args != EmptyArgs, so empty input must NOT synthesise EmptyArgs;
        // it should fail to decode the required `x`.
        assertFailed(await TypedTool().invoke(arguments: Data(), context: ctx()))
    }

    func testAbsentArgumentsAreRecognisedByTheirEnds() {
        for empty in ["", "  ", "null", " \n null\t "] { XCTAssertTrue(Data(empty.utf8).isNullOrEmpty, empty) }
        for given in ["{}", "nul", "null null", #"{"a":null}"#] { XCTAssertFalse(Data(given.utf8).isNullOrEmpty, given) }
        XCTAssertTrue(Data("xx null".utf8).dropFirst(2).isNullOrEmpty, "a slice is read from its own start")
    }

    private struct PlannedTool: JSONWriteTool {
        static let verbClass: VerbClass = .semanticWrite
        struct Args: Decodable & Sendable {}
        let definition = AIToolDefinition.withStaticSchema(
            name: "planned", description: "plans", schema: #"{"type":"object","properties":{}}"#)
        func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
            ProposalPlan(kind: "planned", summary: "Plan", payload: Data())
        }
    }

    /// A caller that gave up leaves nothing for the person to decide.
    func testACancelledWriteLeavesNothingInPending() async {
        let store = InMemoryProposalStore()
        let context = AIToolContext(origin: .external(clientID: "test"), proposals: store, budget: ProposalBudget(limit: 8))
        let call = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await PlannedTool().invoke(arguments: Data("{}".utf8), context: context)
        }
        let result = await call.value
        guard case .failed(.backendError(let message)) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(message, "cancelled before it finished")
        let waiting = await store.list(origin: nil)
        XCTAssertTrue(waiting.isEmpty)
    }
}
