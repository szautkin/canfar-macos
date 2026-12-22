// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// Public-facing tool definition. Wraps a manual JSON Schema string to
/// stay agnostic of any schema-generation library; the schema is parsed
/// at composition time so a typo crashes at startup, not on first call.
public struct AIToolDefinition: Sendable {
    public let name: String
    public let description: String
    public let inputSchema: JSONValue

    /// Convenience: construct from a literal JSON-Schema string. Crashes
    /// (precondition) at composition time if the string isn't valid JSON,
    /// so a typo can't ship.
    public static func withStaticSchema(
        name: String,
        description: String,
        schema: String
    ) -> AIToolDefinition {
        guard let bytes = schema.data(using: .utf8) else {
            preconditionFailure("AIToolDefinition[\(name)]: schema is not utf-8")
        }
        do {
            let parsed = try JSONDecoder().decode(JSONValue.self, from: bytes)
            if let problem = ToolInputSchema.problems(in: parsed).first {
                preconditionFailure("AIToolDefinition[\(name)]: \(problem)")
            }
            return AIToolDefinition(
                name: name,
                description: description,
                inputSchema: parsed
            )
        } catch {
            preconditionFailure("AIToolDefinition[\(name)]: schema parse failed — \(error)")
        }
    }

    public init(name: String, description: String, inputSchema: JSONValue) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }

    /// Express the definition in the wire shape expected by `tools/list`.
    public var wire: ToolDefinitionWire {
        ToolDefinitionWire(name: name, description: description, inputSchema: inputSchema)
    }
}

/// One tool exposed over MCP.
///
/// Implementations:
///   * Declare `verbClass` and `agentSafe` **statically** so the router
///     can classify before instantiation.
///   * Provide a `definition` describing themselves to the agent.
///   * Implement `invoke` to do the work.
///
/// Tools are passed an `AIToolContext` that injects every capability they
/// need (read handles, proposal queue, etc.). Tools must not reach into
/// app-global state directly; that breaks unit testability.
public protocol AITool: Sendable {
    /// What this tool *does* in the gate-class matrix. Static so the
    /// router doesn't instantiate the tool to read it.
    static var verbClass: VerbClass { get }

    /// Whether external agents (MCP clients) can call this tool. Tools
    /// that are user-only (e.g. `withdraw_proposal` initiated by the
    /// user UI) set this to `false` so external callers see
    /// `methodNotFound`.
    static var agentSafe: Bool { get }

    /// Manifest entry. Stable — agents cache it.
    var definition: AIToolDefinition { get }

    /// Entry point. `arguments` is the raw JSON of the `params.arguments`
    /// field (or `null`), so each tool deserialises against its own
    /// argument struct.
    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult
}

extension AITool {
    /// Convenience for the common case where each tool's name is its
    /// definition's name.
    public var name: String { definition.name }
}

/// Outcome envelope. Mirrors the three discriminants the bridge needs:
/// data to forward, a proposal to enqueue, or a typed failure.
public enum ToolResult: Sendable {
    /// Read tool returning data. Bytes are JSON; the bridge wraps them
    /// in a `text` content block.
    case data(Data)

    /// Write tool that has enqueued a proposal. The bridge tells the
    /// agent *what* was queued so it can reference the proposal id.
    case proposed(PendingProposal)

    /// Typed failure. The bridge converts to a `CallToolResult` with
    /// `isError: true` (per MCP convention).
    case failed(ToolFailureReason)

    /// Read tool returning an inline image fetched server-side: raw `data`
    /// (NOT a URL) + its `mimeType`, plus an optional text `caption`
    /// (metadata). The bridge emits an MCP `image` content block (base64) so
    /// the agent can display it, followed by the caption as a text block.
    case image(data: Data, mimeType: String, caption: String?)
}

/// Typed reasons a tool can fail. New cases append; existing cases keep
/// their string forms stable so audit logs over time stay comparable.
public enum ToolFailureReason: Error, Equatable, CustomStringConvertible {
    case invalidArgument(String)
    /// Generic "the thing you asked about isn't here". Prefer the more
    /// specific cases below when the failure mode is known —
    /// `unknownTarget` stays for callers that legitimately don't know
    /// which sub-mode applies.
    case unknownTarget(String)
    /// Name resolver couldn't translate the target string to coords
    /// (e.g., a typo, or an object NED, SIMBAD and VizieR don't index).
    /// Distinct from `unknownTarget` so the agent can tell whether to
    /// fix the spelling vs. fall back to RA/Dec input. (Platform
    /// review F-8.)
    case targetNotResolved(String)
    /// The publisher_id supplied uses a scheme or shape we don't
    /// support (e.g., a non-`ivo://` URI). Hint should explain.
    case unsupportedIdScheme(String)
    /// The caller passed a Plane-form publisher_id where an
    /// Observation-form one was expected, AND we couldn't normalise
    /// it. (Most cases are now normalised automatically — this
    /// surfaces when the input is malformed even after stripping the
    /// productID tail and `/mirror` segment.)
    case planePublisherIdNotSupported(String)
    case authRequired
    case perTurnProposalCapExceeded(limit: Int)
    case backendError(String)
    case notImplemented
    /// No preview-image artifact for the requested observation/band. The
    /// message should list the bands that DO have previews.
    case previewNotFound(String)
    /// A resolved preview exceeded the caller's `max_bytes` cap; carries the
    /// offending size in bytes.
    case previewTooLarge(Int)
    /// An upstream fetch exceeded the tool watchdog deadline.
    case upstreamTimeout(String)
    /// Fetched bytes did not match the declared/expected media type — e.g. a
    /// 403 "host_not_allowed" body returned where image bytes were expected.
    case contentTypeMismatch(String)
    /// A local file/folder exists but the sandbox (or permissions) cannot
    /// read it. The message should name the path and the grant/workaround.
    case notReadable(String)
    /// A downloaded observation id is not in the research archive (or the
    /// on-disk file is gone). Carries the id and the last-known local path
    /// so the agent can tell "never downloaded" from "file was deleted".
    case observationNotFound(id: String, localPath: String?)
    /// A payload exceeded a documented size cap (MCP message, inline text
    /// upload, etc.). `bytes` is the actual size; the message names the
    /// limit and the streaming/path-based workaround.
    case payloadTooLarge(bytes: Int, message: String)
    /// No session yet: the person has not allowed one (plan 25 M).
    case sessionRequired
    /// The person declined the session the assistant asked for (plan 25 S).
    case sessionDeclined
    /// The session the person allowed has ended, for `why` (plan 34 S):
    /// a session is required again.
    case sessionEnded(why: String)
    /// What the tool acts on is not open or not shown — no image, cube,
    /// spectrum or project; a screen that needs the person signed in. The
    /// message says what to open. Not `targetNotResolved`, which is a name
    /// NED, SIMBAD and VizieR could not resolve, and said so to the
    /// assistant whatever it carried (plan 55).
    case notOpen(String)

    /// Bound a user- or server-supplied string before it goes onto the wire
    /// description, so an overlong or noisy value (a giant URI, a verbose
    /// backend stack trace) can't bloat the agent-facing error or leak a large
    /// payload verbatim. The head — the actionable part — is kept; the rest is
    /// marked truncated. `auditTag` never interpolates input, so log/PII
    /// hygiene there is unaffected.
    public static func clip(_ value: String, max: Int = 200) -> String {
        // Walks no further than `max`: a server's error page can be megabytes.
        guard let cut = value.index(value.startIndex, offsetBy: max, limitedBy: value.endIndex),
              cut != value.endIndex else { return value }
        return String(value[..<cut]) + "… (truncated)"
    }

    /// A refusal in the app's own words, with what it was given inside it: a
    /// path, a name. At 200 the way on was what was cut — a note's (75-FIX-9),
    /// an unreadable file's "Copy the file into Downloads…" (QA 80, 80-T-1) —
    /// so it is bounded as a service's reason is.
    public static let wordsMax = 500

    public var description: String {
        switch self {
        case .invalidArgument(let msg): return "invalidArgument: \(Self.clip(msg, max: Self.wordsMax))"
        case .unknownTarget(let what): return "unknownTarget: \(Self.clip(what, max: Self.wordsMax))"
        case .targetNotResolved(let name):
            return "targetNotResolved: '\(Self.clip(name, max: 120))' did not resolve via NED, SIMBAD or VizieR. Try a different spelling, or pass `ra`+`dec` directly."
        case .unsupportedIdScheme(let id):
            return "unsupportedIdScheme: '\(Self.clip(id, max: 120))' must be ivo://cadc.nrc.ca/<COLL>?<id>, ivo://cadc.nrc.ca/<COLL>/<id>, caom:<COLL>/<id>, or <COLL>?<id>."
        case .planePublisherIdNotSupported(let id):
            return "planePublisherIdNotSupported: '\(Self.clip(id, max: 120))' looks like a Plane publisher_id; couldn't reduce to an Observation URI."
        case .authRequired: return "authRequired"
        case .perTurnProposalCapExceeded(let limit): return "perTurnProposalCapExceeded(\(limit))"
        // A service's reason runs long (VizieR names every unresolved column): 500 (plan 36 2.6).
        case .backendError(let msg): return "backendError: \(Self.clip(msg, max: Self.wordsMax))"
        case .notImplemented: return "notImplemented"
        case .previewNotFound(let msg): return "previewNotFound: \(Self.clip(msg))"
        case .previewTooLarge(let bytes): return "previewTooLarge: \(bytes) bytes exceeds the max_bytes cap"
        case .upstreamTimeout(let msg): return "upstreamTimeout: \(Self.clip(msg))"
        case .contentTypeMismatch(let msg): return "contentTypeMismatch: \(Self.clip(msg))"
        case .notReadable(let msg): return "notReadable: \(Self.clip(msg, max: Self.wordsMax))"
        case .observationNotFound(let id, let path):
            if let path, !path.isEmpty {
                return "observationNotFound: '\(Self.clip(id, max: 80))' (last known path: \(Self.clip(path, max: 120)))"
            }
            return "observationNotFound: '\(Self.clip(id, max: 80))'"
        case .payloadTooLarge(let bytes, let message):
            return "payloadTooLarge: \(bytes) bytes — \(Self.clip(message))"
        case .sessionRequired:
            return "sessionRequired: No session — call start_session first, saying who you are and your purpose. The person allows it in Verbinal, and may give you instructions for the session."
        case .sessionDeclined:
            return "sessionDeclined: The person declined the session in Verbinal. Ask them in the conversation before calling start_session again."
        case .sessionEnded(let why):
            return "sessionRequired: \(Self.clip(why, max: Self.wordsMax)) Call start_session again, saying who you are and your purpose; the person allows it in Verbinal."
        case .notOpen(let what): return "notOpen: \(Self.clip(what))"
        }
    }

    /// What went wrong, without its tag: for the person to read.
    public var message: String {
        let text = description
        guard let colon = text.firstIndex(of: ":") else { return text }
        return text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }

    /// Stable short tag for audit logs (no PII).
    public var auditTag: String {
        switch self {
        case .invalidArgument: return "invalidArgument"
        case .unknownTarget: return "unknownTarget"
        case .targetNotResolved: return "targetNotResolved"
        case .unsupportedIdScheme: return "unsupportedIdScheme"
        case .planePublisherIdNotSupported: return "planePublisherIdNotSupported"
        case .authRequired: return "authRequired"
        case .perTurnProposalCapExceeded: return "perTurnProposalCapExceeded"
        case .backendError: return "backendError"
        case .notImplemented: return "notImplemented"
        case .previewNotFound: return "previewNotFound"
        case .previewTooLarge: return "previewTooLarge"
        case .upstreamTimeout: return "upstreamTimeout"
        case .contentTypeMismatch: return "contentTypeMismatch"
        case .notReadable: return "notReadable"
        case .observationNotFound: return "observationNotFound"
        case .payloadTooLarge: return "payloadTooLarge"
        case .sessionRequired: return "sessionRequired"
        case .sessionDeclined: return "sessionDeclined"
        case .sessionEnded: return "sessionEnded"
        case .notOpen: return "notOpen"
        }
    }
}
