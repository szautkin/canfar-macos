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
        var order: [String]?
        var enable: [String]?
        var disable: [String]?
        var add: [NewMirror]?
        var remove: [String]?
        var restoreDefaults: Bool?
    }

    struct Payload: Codable, Sendable, Equatable {
        let order: [String]
        let enable: [String]
        let disable: [String]
        let add: [NewMirror]
        var remove: [String] = []
        var restoreDefaults = false
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "set_catalogue_mirrors",
        description: "Propose a change to the VizieR and Sesame mirrors catalogue searches ask, as Settings ▸ Endpoints ▸ Catalogues does: `order`, the ids from get_endpoints' `catalogueMirrors`, first-asked first (the rest keep their order after them) — the list's up and down arrows; `enable` and `disable`, ids to switch on or off; `add`, a mirror of the person's own (`name`, `vizier`: its https …/viz-bin address, `sesame` if it has one), asked after the others — Add Mirror…; `remove`, ids of mirrors the person added (the app's own are switched off instead); `restoreDefaults`, the app's own list, as shipped. Use it when a mirror keeps failing (check_catalogue_mirrors, `tried` in vizier_cone_search) and another answers.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "order":   { "type": "array", "items": { "type": "string" }, "description": "Mirror ids, the first asked first." },
            "enable":  { "type": "array", "items": { "type": "string" } },
            "disable": { "type": "array", "items": { "type": "string" } },
            "remove":  { "type": "array", "items": { "type": "string" }, "description": "Ids of mirrors the person added." },
            "restoreDefaults": { "type": "boolean", "description": "The app's own list, as shipped; applied first." },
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
        let payload = Payload(order: args.order ?? [], enable: args.enable ?? [], disable: args.disable ?? [], add: args.add ?? [],
                              remove: args.remove ?? [], restoreDefaults: args.restoreDefaults ?? false)
        guard !(payload.order.isEmpty && payload.enable.isEmpty && payload.disable.isEmpty && payload.add.isEmpty
                && payload.remove.isEmpty && !payload.restoreDefaults) else {
            throw ToolFailureReason.invalidArgument("nothing to change: give order, enable, disable, add, remove or restoreDefaults")
        }
        let mirrors = current()
        let known = Set((payload.restoreDefaults ? CatalogueMirror.defaults : mirrors).map(\.id))
        let unknown = (payload.order + payload.enable + payload.disable + payload.remove).filter { !known.contains($0) }
        guard unknown.isEmpty else {
            throw ToolFailureReason.invalidArgument("no mirror \(unknown.joined(separator: ", ")): get_endpoints lists their ids")
        }
        guard Set(payload.order).count == payload.order.count else {
            throw ToolFailureReason.invalidArgument("order names a mirror twice")
        }
        let both = Set(payload.enable).intersection(payload.disable).sorted()
        guard both.isEmpty else {
            throw ToolFailureReason.invalidArgument("\(both.joined(separator: ", ")) is in both enable and disable")
        }
        let base = payload.restoreDefaults ? CatalogueMirror.defaults : mirrors
        let builtIn = payload.remove.filter { id in base.first { $0.id == id }?.builtIn == true }
        guard builtIn.isEmpty else {
            throw ToolFailureReason.invalidArgument("\(builtIn.joined(separator: ", ")) came with the app: switch it off with `disable` instead")
        }
        var taken = Set(base.filter { $0.builtIn || !payload.remove.contains($0.id) }.map(\.id))
        for mirror in payload.add {
            let id = Self.addedID(mirror.name)
            guard id != "mine-" else {
                throw ToolFailureReason.invalidArgument("\(mirror.name): a mirror's name needs a letter or a number")
            }
            guard taken.insert(id).inserted else {
                throw ToolFailureReason.invalidArgument("\(mirror.name): there is already a mirror \(id); remove it first, or give another name")
            }
            // As Add Mirror… checks it: each address HTTPS, with a host.
            let asked = CatalogueMirror(id: "", name: mirror.name, place: "", asu: mirror.vizier, sesame: mirror.sesame)
            guard asked.asu != nil, asked.isUsable else {
                throw ToolFailureReason.invalidArgument("\(mirror.name): a mirror's addresses start with https://")
            }
        }
        return try ProposalPlan.encoding(kind: "set_catalogue_mirrors", summary: Self.summary(payload), payload: payload)
    }

    static func addedID(_ name: String) -> String {
        "mine-" + name.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func summary(_ payload: Payload) -> String {
        var said: [String] = []
        if payload.restoreDefaults { said.append("restore the app's own list") }
        if !payload.remove.isEmpty { said.append("remove \(payload.remove.joined(separator: ", "))") }
        if !payload.order.isEmpty { said.append("ask \(payload.order.joined(separator: ", ")) first") }
        if !payload.enable.isEmpty { said.append("switch on \(payload.enable.joined(separator: ", "))") }
        if !payload.disable.isEmpty { said.append("switch off \(payload.disable.joined(separator: ", "))") }
        if !payload.add.isEmpty { said.append("add \(payload.add.map(\.name).joined(separator: ", "))") }
        return "Catalogue mirrors: " + said.joined(separator: "; ")
    }

    /// The list once the change is made, from the list as it is then.
    static func applied(_ payload: Payload, to mirrors: [CatalogueMirror]) -> [CatalogueMirror] {
        var list = payload.restoreDefaults ? CatalogueMirror.defaults : mirrors
        list.removeAll { mirror in payload.remove.contains(mirror.id) && !mirror.builtIn }
        for mirror in payload.add {
            let id = addedID(mirror.name)
            guard !list.contains(where: { $0.id == id }) else { continue }
            list.append(CatalogueMirror(id: id, name: mirror.name, place: "", asu: mirror.vizier, sesame: mirror.sesame))
        }
        var asked = Set<String>()
        // A mirror named twice is listed once.
        let first = payload.order.filter { asked.insert($0).inserted }.compactMap { id in list.first { $0.id == id } }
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

// MARK: - check_catalogue_mirrors

/// Settings ▸ Endpoints ▸ Catalogues ▸ Check Now: Vega in the Bright Star
/// Catalogue from each mirror switched on, through the path a search takes.
struct CheckCatalogueMirrorsTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let mirrors: [Mirror]

        struct Mirror: Encodable, Sendable {
            let id: String
            let name: String
            let answered: Bool
            let seconds: Double?
            let problem: String?
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "check_catalogue_mirrors",
        description: "Check each VizieR mirror switched on, as Settings ▸ Endpoints ▸ Catalogues ▸ Check Now does: one known cone (Vega in the Bright Star Catalogue, V/50) asked of each at once, through the very path vizier_cone_search takes — TAP at CDS, VizieR's own interface at the others. Each says whether it answered, in how many seconds, or what went wrong. A mirror switched off is not asked. Its requests count toward each mirror's state in get_endpoints. Read-only.",
        schema: #"""
        { "type": "object", "properties": {}, "additionalProperties": false }
        """#
    )

    var mirrors: @Sendable () -> [CatalogueMirror] = { LiveMirrors.shared.current }
    var check: @Sendable ([CatalogueMirror]) async -> [VizierClient.Check] = { await VizierClient.check($0) }

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        Output(mirrors: await check(mirrors()).map {
            Output.Mirror(id: $0.id, name: $0.name, answered: $0.answered,
                          seconds: $0.seconds.map { ($0 * 10).rounded() / 10 }, problem: $0.problem)
        })
    }
}
