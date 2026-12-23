// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

/// Ticket 001: `JSONReadTool.invoke` synthesises `EmptyArgs` for no-arg tools
/// when arguments are null/empty/`{}` — verified without the former
/// `as! Args` force-cast — and does NOT take that special case for tools
/// with a real `Args` type.
final class JSONReadToolEmptyArgsTests: XCTestCase {

    private struct NoArgsTool: JSONReadTool {
        struct Out: Codable & Sendable, Equatable { let ok: Bool }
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

    private func decoded<T: Decodable>(_ result: ToolResult, as type: T.Type,
                                       file: StaticString = #filePath, line: UInt = #line) throws -> T {
        guard case .data(let bytes) = result else {
            XCTFail("expected .data, got \(result)", file: file, line: line)
            throw CancellationError()
        }
        return try JSONDecoder().decode(type, from: bytes)
    }

    func testEmptyArgsToolAcceptsEmptyNullAndBraces() async throws {
        let tool = NoArgsTool()
        for arguments in ["", "null", "{}"] {
            let result = await tool.invoke(arguments: Data(arguments.utf8), context: ctx())
            let out = try decoded(result, as: NoArgsTool.Out.self)
            XCTAssertEqual(out, NoArgsTool.Out(ok: true), arguments)
        }
    }

    func testTypedToolDecodesRealArgs() async throws {
        let result = await TypedTool().invoke(arguments: Data(#"{"x":5}"#.utf8), context: ctx())
        XCTAssertEqual(try decoded(result, as: TypedTool.Out.self).x, 5)
    }

    func testTypedToolDoesNotTakeEmptyArgsShortcut() async {
        // Args != EmptyArgs, so empty input must NOT synthesise EmptyArgs;
        // it should fail to decode the required `x`.
        let result = await TypedTool().invoke(arguments: Data(), context: ctx())
        XCTAssertEqual(result.failure, .invalidArgument("`x` is required"))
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

private extension ToolResult {
    var failure: ToolFailureReason? {
        if case .failed(let reason) = self { return reason }
        return nil
    }
}
