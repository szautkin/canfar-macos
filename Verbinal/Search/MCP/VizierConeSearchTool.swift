// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Cone-search a VizieR catalogue, at CDS or a mirror (plan 58). Closes the recurring
/// "I want all known variables within N arcmin of M71 from
/// catalogue V/97" pattern that the 2026-05-14 QA review named —
/// previously every agent had to write the CDS TAP boilerplate
/// from scratch. Public, no auth, completes inside the standard
/// TAP retry window.
///
/// Different VizieR catalogues use different column names for
/// position. The default RAJ2000 / DEJ2000 covers the majority
/// of holdings (Clement+2001 V/97, OGLE, ASAS-SN, ZTF). Override
/// per-catalogue when needed.
struct VizierConeSearchTool: JSONReadTool {

    struct Args: Decodable, Sendable {
        let catalogue: String
        let raDeg: Double
        let decDeg: Double
        let radiusArcsec: Double
        var raColumn: String?
        var decColumn: String?
        /// The catalogue's columns to return; all of them when omitted.
        var columns: [String]?
        var maxRec: Int?
    }

    struct Output: Encodable, Sendable {
        let catalogue: String
        let headers: [String]
        let rows: [[String]]
        let rowCount: Int
        /// True when the row count equals the requested `maxRec`,
        /// meaning the server probably had more matches and the
        /// caller may want to widen `maxRec` or narrow the cone.
        let probablyTruncated: Bool
        /// The mirror that answered: "CfA (vizier.cfa.harvard.edu)" (plan 58).
        let servedBy: String
        /// The mirrors asked before it, each with why it was passed over.
        let tried: [String]
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "vizier_cone_search",
        description: "Cone-search a VizieR catalogue, at CDS or the first of the person's mirrors that answers (Settings ▸ Endpoints ▸ Catalogues: CfA, IDIA, …; `servedBy` says which, `tried` which were passed over and why). Standard pattern for catalogue cross-matches against any of VizieR's many holdings (variable stars as B/vsx/vsx, Gaia DR3 as I/355/gaiadr3, OGLE, ASAS-SN, ZTF, etc.). Public, no auth. `catalogue` is the VizieR identifier exactly (`B/vsx/vsx`, `I/355/gaiadr3`, …); a catalogue without position columns cannot be cone-searched, and the answer says so. Position columns default to RAJ2000 / DEJ2000, except Gaia DR3 (`I/355/…`) which defaults to RA_ICRS / DE_ICRS — override `raColumn` / `decColumn` if the catalogue uses different names. `radiusArcsec` is in arcseconds for the convenience of typical cluster work; the tool converts to degrees internally. Rows come nearest first, each with its separation from the centre in a last column, `sep_arcsec` — so with `maxRec` they are the nearest. `columns` picks the catalogue's columns to return (Gaia DR3 has ~250; e.g. [\"Source\", \"RA_ICRS\", \"DE_ICRS\", \"Gmag\"]); all of them when omitted. Returns parsed rows + a `probablyTruncated` hint when the row count hit the cap. Values come as the mirror that answered writes them: CDS's TAP gives positions in decimal degrees, the other mirrors as the catalogue prints them (sexagesimal for V/50); `sep_arcsec` is computed alike from either. A mirror that does not answer in 15 s while others remain is passed over, and asked last next time; one that does not hold the catalogue (a very large one, such as Gaia DR3, may be missing) is passed over too.",
        schema: #"""
        {
          "type": "object",
          "required": ["catalogue", "raDeg", "decDeg", "radiusArcsec"],
          "properties": {
            "catalogue":    { "type": "string", "minLength": 1, "description": "VizieR catalogue identifier, e.g. B/vsx/vsx." },
            "raDeg":        { "type": "number" },
            "decDeg":       { "type": "number" },
            "radiusArcsec": { "type": "number", "minimum": 0, "description": "Cone radius in arcseconds; converted to degrees internally." },
            "raColumn":     { "type": "string", "description": "Override the RA column name. Default: RAJ2000." },
            "decColumn":    { "type": "string", "description": "Override the Dec column name. Default: DEJ2000." },
            "columns":      { "type": "array", "items": { "type": "string" }, "description": "The catalogue's columns to return; all when omitted. sep_arcsec is always added." },
            "maxRec":       { "type": "integer", "minimum": 1, "maximum": 5000, "description": "Row cap; default 500." }
          },
          "additionalProperties": false
        }
        """#
    )

    /// Closure shape so the tool doesn't depend on VizierClient directly.
    let search: @Sendable (_ cone: VizierASU.Cone) async throws -> VizierClient.Answer

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let maxRec = args.maxRec ?? 500
        let catalogue = args.catalogue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !catalogue.isEmpty, !catalogue.contains(where: { $0 == "\"" || $0.isNewline }) else {
            throw ToolFailureReason.invalidArgument("catalogue is a VizieR identifier, as B/vsx/vsx, without quotes")
        }
        guard args.raDeg.isFinite, (0..<360).contains(args.raDeg) else {
            throw ToolFailureReason.invalidArgument("raDeg is in degrees from 0 to below 360, not \(args.raDeg)")
        }
        guard args.decDeg.isFinite, (-90...90).contains(args.decDeg) else {
            throw ToolFailureReason.invalidArgument("decDeg is in degrees from −90 to 90, not \(args.decDeg)")
        }
        let radiusDeg = args.radiusArcsec / 3600.0
        guard ADQL.isSearchRadius(radiusDeg) else {
            throw ToolFailureReason.invalidArgument(
                "radiusArcsec is above 0 and at most \(Int(ADQL.maxSearchRadius * 3600)) arcseconds, not \(args.radiusArcsec)")
        }
        let defaults = TAPClient.vizierDefaultPositionColumns(catalogue: catalogue)
        let raCol = args.raColumn ?? defaults.ra
        let decCol = args.decColumn ?? defaults.dec
        // A column's name goes into the query as it is: nothing in it may end the name.
        for name in [raCol, decCol] where name.isEmpty || name.contains(where: { $0.isWhitespace || "\"',;".contains($0) }) {
            throw ToolFailureReason.invalidArgument("raColumn and decColumn are column names, as RAJ2000, not \"\(name)\"")
        }
        do {
            let answer = try await search(VizierASU.Cone(
                catalogue: catalogue, raDeg: args.raDeg, decDeg: args.decDeg, radiusDeg: radiusDeg,
                raColumn: raCol, decColumn: decCol, columns: args.columns, maxRec: maxRec))
            return Output(
                catalogue: catalogue,
                headers: answer.headers,
                rows: answer.rows,
                rowCount: answer.rows.count,
                probablyTruncated: answer.rows.count >= maxRec,
                servedBy: answer.servedBy,
                tried: answer.tried
            )
        } catch let failure as ToolFailureReason {
            throw failure
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ToolFailureReason.backendError("vizier_cone_search: \(error.localizedDescription)")
        }
    }
}
