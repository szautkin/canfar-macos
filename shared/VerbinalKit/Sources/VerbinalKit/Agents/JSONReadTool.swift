// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Convenience refinement of `AITool` for *read* tools that take typed
/// JSON arguments and return a typed JSON body.
///
/// Concrete read tools conform to this and implement `handle(_:context:)`;
/// the default `invoke` deals with decoding/encoding and ferries throws
/// into `ToolFailureReason`. Cuts the boilerplate per-tool from ~30 lines
/// to ~10 — and centralises the JSON-error envelope so audit tags stay
/// consistent across the surface.
public protocol JSONReadTool: AITool {
    associatedtype Args: Decodable & Sendable
    associatedtype Output: Encodable & Sendable

    /// Implement the tool's actual work. Throw a `ToolFailureReason` to
    /// surface a typed failure; any other error wraps as `.backendError`.
    func handle(_ args: Args, context: AIToolContext) async throws -> Output

    /// An output to give as an image an assistant can see rather than as
    /// JSON (plan 36 1.7); nil, the default, answers JSON.
    func imageAnswer(_ output: Output) -> ToolResult?

    /// Wall-clock deadline applied around every `handle(_:context:)`
    /// invocation. Default `RequestTimeout.toolDeadline` (130s).
    ///
    /// Override for outliers: fast-listing tools should drop to 30s
    /// (the QA report named `list_headless_jobs` as the recurring
    /// 5-minute hang; bounding it tightly is the whole point); heavy
    /// TAP queries that legitimately take 30–60s should extend to
    /// 90–120s. The watchdog throws `ToolFailureReason.backendError`
    /// with a recognisable "<label> exceeded Ns deadline" body — the
    /// agent gets a typed error instead of an indefinite stall.
    var toolTimeoutSeconds: TimeInterval { get }
}

extension JSONReadTool {
    /// Every read tool's answer: dates as ISO 8601 ("2026-09-30T14:02:07Z"),
    /// which an assistant can read — not seconds since 2001 (plan 23).
    public static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static var verbClass: VerbClass { .read }
    public static var agentSafe: Bool { true }

    /// The requests' own patience and a little more
    /// (`RequestTimeout.toolDeadline`): a tool never gives up on CADC
    /// before the request would (plan 23 L7). An override is for a tool
    /// with a reason of its own — a fallback to try in time.
    public var toolTimeoutSeconds: TimeInterval { RequestTimeout.toolDeadline }

    public func imageAnswer(_ output: Output) -> ToolResult? { nil }

    public func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try decodedArguments(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        do {
            // The deadline-exceeded message names the offending tool
            // so the agent's error log identifies which call stalled
            // — not just that *something* did.
            let toolName = definition.name
            let output = try await withToolTimeout(
                seconds: toolTimeoutSeconds,
                label: toolName
            ) {
                try await handle(args, context: context)
            }
            if let image = imageAnswer(output) { return image }
            let bytes = try Self.encoder.encode(output)
            return .data(bytes)
        } catch {
            return .thrown(error)
        }
    }
}

/// Marker `Args` type for tools that take no parameters.
public struct EmptyArgs: Codable, Sendable {
    public init() {}
}

/// A call's arguments as `Args`, for a read and a write alike. Agents may pass
/// null or omit `arguments` for a tool whose arguments are all optional; that
/// is the empty object.
public func decodedArguments<Args: Decodable>(_ type: Args.Type, from arguments: Data) throws -> Args {
    try JSONDecoder().decode(type, from: arguments.isNullOrEmpty ? Data("{}".utf8) : arguments)
}

extension ToolResult {
    /// What a tool that threw `error` answers.
    static func thrown(_ error: any Error) -> ToolResult {
        if let failure = error as? ToolFailureReason { return .failed(failure) }
        if error is CancellationError { return .failed(.backendError("cancelled before it finished")) }
        return .failed(.backendError(errorWords(error)))
    }
}

extension Data {
    /// True when the bytes are missing, empty, or the literal `null`. Looks only
    /// at the ends: a large payload is not copied.
    var isNullOrEmpty: Bool {
        func isText(_ byte: UInt8) -> Bool { byte != 0x20 && byte != 0x09 && byte != 0x0A && byte != 0x0D }
        guard let first = firstIndex(where: isText), let last = lastIndex(where: isText) else { return true }
        return self[first...last].elementsEqual("null".utf8)
    }
}
