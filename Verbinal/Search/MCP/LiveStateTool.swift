// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A live change to what is on screen, applied without a proposal: decode the
/// arguments, run, answer. No deadline, as `JSONReadTool` has: a search that
/// is waited for may run long.
protocol LiveStateTool: AITool {
    associatedtype Args: Decodable & Sendable
    associatedtype Output: Encodable & Sendable

    /// Throw a `ToolFailureReason` to say why it could not be done.
    func answer(_ args: Args) async throws -> Output
}

extension LiveStateTool {
    static var verbClass: VerbClass { .viewState }
    static var agentSafe: Bool { true }

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        // Omitted or null arguments are the empty object.
        let text = String(decoding: arguments, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let object = text.isEmpty || text == "null" ? Data("{}".utf8) : arguments
        let args: Args
        do {
            args = try JSONDecoder().decode(Args.self, from: object)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        do {
            return .data(try JSONEncoder().encode(try await answer(args)))
        } catch let failure as ToolFailureReason {
            return .failed(failure)
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}
