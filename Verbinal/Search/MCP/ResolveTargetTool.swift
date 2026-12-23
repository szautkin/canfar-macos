// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Resolve a target name to coordinates via the CADC name resolver.
///
/// Service is "all" by default (consults SIMBAD, NED, and VizieR in turn);
/// agents can pin to a specific resolver for repeatability.
struct ResolveTargetTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let name: String
        var service: String?
    }

    struct Output: Encodable, Sendable {
        let target: String
        let service: String
        let raDeg: Double?
        let decDeg: Double?
        let raString: String
        let decString: String
        let coordsys: String?
        let objectType: String?
        let morphologyType: String?
        /// Present when `objectType` is a Simbad/NED passthrough — those
        /// labels are noisy (M31 often comes back as AGN). Prefer coordinates.
        let note: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "resolve_target",
        description: "Look up a target name (e.g. 'M31', 'NGC 1234', 'HD 209458') and return its coordinates plus type/morphology, from CADC's resolver, which asks SIMBAD, NED and VizieR. When it cannot place the name — its SIMBAD is at CDS, and degrades with it — Sesame at the person's catalogue mirrors is asked (for all, simbad or vizier; not for ned alone). `service` says which answered: \"ned(ned.ipac.caltech.edu)\", or \"Sesame at CfA, by Simbad\". `objectType` is a noisy Simbad/NED passthrough (M31 is often labelled AGN) — prefer `raDeg`/`decDeg`. Service defaults to 'all'.",
        schema: #"""
        {
          "type": "object",
          "required": ["name"],
          "properties": {
            "name":    { "type": "string" },
            "service": { "type": "string", "enum": ["all", "simbad", "ned", "vizier"] }
          },
          "additionalProperties": false
        }
        """#
    )

    /// Closure that runs the resolver and returns a flat output the tool
    /// can encode without owning the service type.
    let resolve: @Sendable (_ name: String, _ service: String) async throws -> Output

    static let objectTypeCaveat =
        "objectType is a noisy Simbad/NED classification passthrough (e.g. M31 is often labelled AGN). Prefer raDeg/decDeg; treat objectType as a hint, not a canonical type."

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let svc = args.service ?? "all"
        // Refused, not asked of all: a caller pins one resolver to get the same answer again.
        guard let known = ResolverValue(named: svc), known != .none else {
            throw ToolFailureReason.invalidArgument("service is one of all, simbad, ned, vizier, not \"\(svc)\"")
        }
        // No name is not asked of the resolver, which answered HTTP 425 (plan 74 S-B1).
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ToolFailureReason.invalidArgument("name is empty: give a target's name, as M31 or NGC 1234") }
        return try await resolve(name, svc)
    }
}
