// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - set_catalogue_mirrors

/// An assistant proposes a change to the VizieR and Sesame mirrors — their
/// order, which are on, one more — and it waits for the person unless they
/// allow "Verbinal's settings" (plan 58 D3). The proposal carries what to do,
/// not a whole list: what the person changed meanwhile stays.
struct SetCatalogueMirrorsTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct NewMirror: Codable, Sendable, Equatable {
        let name: String
        /// VizieR's own interface, `https://…/viz-bin`.
        let vizier: String
        let sesame: String?
    }

    struct Args: Decodable, Sendable {
        let order: [String]?
        let enable: [String]?
        let disable: [String]?
        let add: [NewMirror]?
    }

    struct Payload: Codable, Sendable, Equatable {
        let order: [String]
        let enable: [String]
        let disable: [String]
        let add: [NewMirror]
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "set_catalogue_mirrors",
        description: "Propose a change to the VizieR and Sesame mirrors catalogue searches ask (Settings ▸ Endpoints ▸ Catalogues): `order`, the ids from get_endpoints' `catalogueMirrors` first-asked first (the rest keep their order after them); `enable` and `disable`, ids to switch; `add`, a mirror of the person's own (`name`, `vizier`: its https …/viz-bin address, `sesame` if it has one), asked after the others. Use it when one mirror keeps failing (get_service_health, `tried` in vizier_cone_search) and another answers.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "order":   { "type": "array", "items": { "type": "string" }, "description": "Mirror ids, the first asked first." },
            "enable":  { "type": "array", "items": { "type": "string" } },
            "disable": { "type": "array", "items": { "type": "string" } },
            "add": {
              "type": "array",
              "items": {
                "type": "object",
                "required": ["name", "vizier"],
                "properties": {
                  "name":   { "type": "string", "minLength": 1 },
                  "vizier": { "type": "string", "description": "https://…/viz-bin" },
                  "sesame": { "type": "string", "description": "https://…/nph-sesame" }
                },
                "additionalProperties": false
              }
            }
          },
          "additionalProperties": false
        }
        """#
    )

    /// The mirrors as they are now, to check the ids against.
    var current: @Sendable () -> [CatalogueMirror] = { LiveMirrors.shared.current }

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let payload = Payload(order: args.order ?? [], enable: args.enable ?? [], disable: args.disable ?? [], add: args.add ?? [])
        guard !(payload.order.isEmpty && payload.enable.isEmpty && payload.disable.isEmpty && payload.add.isEmpty) else {
            throw ToolFailureReason.invalidArgument("nothing to change: give order, enable, disable or add")
        }
        let known = Set(current().map(\.id))
        let unknown = (payload.order + payload.enable + payload.disable).filter { !known.contains($0) }
        guard unknown.isEmpty else {
            throw ToolFailureReason.invalidArgument("no mirror \(unknown.joined(separator: ", ")): get_endpoints lists their ids")
        }
        for mirror in payload.add {
            guard mirror.vizier.lowercased().hasPrefix("https://"), mirror.sesame.map({ $0.lowercased().hasPrefix("https://") }) ?? true else {
                throw ToolFailureReason.invalidArgument("\(mirror.name): a mirror's addresses start with https://")
            }
        }
        return try ProposalPlan.encoding(kind: "set_catalogue_mirrors", summary: Self.summary(payload), payload: payload)
    }

    static func summary(_ payload: Payload) -> String {
        var said: [String] = []
        if !payload.order.isEmpty { said.append("ask \(payload.order.joined(separator: ", ")) first") }
        if !payload.enable.isEmpty { said.append("switch on \(payload.enable.joined(separator: ", "))") }
        if !payload.disable.isEmpty { said.append("switch off \(payload.disable.joined(separator: ", "))") }
        if !payload.add.isEmpty { said.append("add \(payload.add.map(\.name).joined(separator: ", "))") }
        return "Catalogue mirrors: " + said.joined(separator: "; ")
    }

    /// The list once the change is made, from the list as it is then.
    static func applied(_ payload: Payload, to mirrors: [CatalogueMirror]) -> [CatalogueMirror] {
        var list = mirrors
        for mirror in payload.add {
            let id = "mine-" + mirror.name.lowercased().filter { $0.isLetter || $0.isNumber }
            guard !list.contains(where: { $0.id == id }) else { continue }
            list.append(CatalogueMirror(id: id, name: mirror.name, place: "", asu: mirror.vizier, sesame: mirror.sesame))
        }
        let first = payload.order.compactMap { id in list.first { $0.id == id } }
        list = first + list.filter { mirror in !payload.order.contains(mirror.id) }
        for index in list.indices {
            if payload.enable.contains(list[index].id) { list[index].enabled = true }
            if payload.disable.contains(list[index].id) { list[index].enabled = false }
        }
        return list
    }
}

/// Runs when the person approves a `set_catalogue_mirrors` proposal, or at
/// once when they allow "Verbinal's settings".
struct SetCatalogueMirrorsApplier: ProposalApplier {
    let kind = "set_catalogue_mirrors"
    let store: CatalogueMirrorStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(SetCatalogueMirrorsTool.Payload.self, from: proposal.payload)
        await MainActor.run {
            store.replace(with: SetCatalogueMirrorsTool.applied(payload, to: store.mirrors),
                          why: SetCatalogueMirrorsTool.summary(payload))
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}
