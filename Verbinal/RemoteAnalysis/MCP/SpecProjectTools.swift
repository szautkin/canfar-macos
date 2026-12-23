// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Remote Analysis's projects for assistants (plan 55 tier 1.3, plan 69): which there
/// are and where, the one open; open and close as the person's menu does;
/// a new one made as a proposal — it can write to the person's storage.
enum SpecProjectTools {
    struct Listing: Encodable, Sendable {
        /// `name` is its folder's; `title` is its own, as the person reads it.
        struct Entry: Encodable, Sendable { let name: String; let title: String; let place: String }
        struct Open: Encodable, Sendable {
            let name: String
            let title: String
            let notes: String
            let place: String
            /// Where its `project.json` is: in the person's storage, or on this Mac.
            let location: String
            /// When it was made, ISO 8601.
            let created: String
            let rev: Int
            /// "saved", "saving", "waiting: …" (kept here until storage can be reached), "failed: …".
            let status: String
            let sources: [String]
            /// Its files this Mac could not open, kept in it.
            let missing: [String]
            /// Its files still being read while it opens: listed, not open yet.
            let opening: [String]
            /// How many analysis runs it keeps (list_analysis_runs lists them).
            let runs: Int
        }
        /// "available", "signedOut", "none" (no CANFAR storage) or "checking".
        let storage: String
        /// Why a project cannot go to storage now.
        let storageNote: String?
        let projects: [Entry]
        let open: Open?
    }

    struct EntryArgs: Decodable, Sendable { let name: String; let place: String? }

    struct CreateArgs: Decodable, Sendable {
        let name: String
        let place: String?
        /// Adds what is open in Remote Analysis; else it starts empty (plan 67 4b decision 1).
        var addOpen: Bool? = nil
    }
    /// The proposal: its place settled when it was made, so the person
    /// approves where it goes, and whether what is open goes in.
    struct CreateRequest: Codable, Sendable, Equatable {
        let name: String
        let place: SpecProjectPlace
        var addOpen: Bool? = nil
    }

    /// A project named, for the tools that copy or remove one.
    struct NameArgs: Decodable, Sendable { let name: String }
    struct NameRequest: Codable, Sendable, Equatable { let name: String }

    /// The projects of `entries` that `asked` names: as it is; else in any
    /// case; else as it is kept — "NGC 6720 North" asks for "NGC_6720_North".
    /// The closest way that finds any, so a project named exactly is never
    /// taken with one that only reads like it.
    static func matching(_ asked: String, in entries: [SpecProjectStore.Entry]) -> [SpecProjectStore.Entry] {
        let kept = SpecProjectStore.keptName(asked)
        let ways: [(String) -> Bool] = [
            { $0 == asked },
            { $0.caseInsensitiveCompare(asked) == .orderedSame },
            { $0.caseInsensitiveCompare(kept) == .orderedSame },
        ]
        for way in ways {
            let found = entries.filter { way($0.name) }
            if !found.isEmpty { return found }
        }
        return []
    }

    /// Why `found`, more than one, are not one project.
    static func several(_ found: [SpecProjectStore.Entry], asked: String) -> String {
        if Set(found.map(\.place)).count == found.count {
            return "Two projects are named “\(found[0].name)”: give place \"storage\" or \"mac\""
        }
        let names = found.map { "\($0.name) (\($0.place.rawValue))" }.joined(separator: ", ")
        return "“\(asked)” reads like several projects: \(names). Give one's `name` as list_projects says it"
    }

    /// Where projects can go now — the default place, and why not storage —
    /// and which there are.
    struct Places: Sendable {
        let preferred: SpecProjectPlace
        let storageNote: String?
        var entries: [SpecProjectStore.Entry] = []

        func has(_ name: String, _ place: SpecProjectPlace) -> Bool {
            entries.contains { $0.name == name && $0.place == place }
        }

        /// The one project on this Mac `asked` names; refused when none or several.
        func onThisMac(_ asked: String) throws(ToolFailureReason) -> String {
            let found = SpecProjectTools.matching(asked, in: entries.filter { $0.place == .mac })
            guard let first = found.first else { throw .unknownTarget("No project “\(asked)” on this Mac (list_projects)") }
            guard found.count == 1 else { throw .invalidArgument(SpecProjectTools.several(found, asked: asked)) }
            return first.name
        }

        static let none = Places(preferred: .mac, storageNote: nil)
    }

    @MainActor
    static func places(_ store: SpecProjectStore) async -> Places {
        await store.refresh()
        return Places(preferred: store.defaultPlace, storageNote: store.storageUnavailable, entries: store.entries)
    }

    @MainActor
    static func listing(_ session: SpecProjectSession) -> Listing {
        let store = session.projects
        let status: String = switch store.status {
        case .idle, .saved: "saved"
        case .saving: "saving"
        case .waiting(let why): "waiting: \(why)"
        case .failed(let why): "failed: \(why)"
        }
        let storage: String = switch store.storage {
        case .available: "available"
        case .signedOut: "signedOut"
        case .none: "none"
        case .checking: "checking"
        }
        return Listing(storage: storage, storageNote: store.storageUnavailable ?? store.listNote,
                       projects: store.entries.map { .init(name: $0.name, title: store.title(of: $0), place: $0.place.rawValue) },
                       open: store.open.map { open in
                           Listing.Open(name: open.entry.name, title: open.project.title, notes: open.project.notes,
                                        place: open.entry.place.rawValue,
                                        location: store.location(of: open.entry),
                                        created: open.project.created.formatted(.iso8601), rev: open.rev, status: status,
                                        sources: (session.workspace.sources.map(\.url) + session.workspace.images.map(\.url) + session.workspace.photometry.map(\.url))
                                            .map(\.lastPathComponent),
                                        missing: session.projectMissing.map(\.name), opening: session.projectOpening.map(\.name),
                                        runs: open.project.runs.count)
                       })
    }
}

/// `list_projects`.
struct ListSpecProjectsTool: JSONReadTool {
    typealias Args = EmptyArgs
    typealias Output = SpecProjectTools.Listing
    let definition = AIToolDefinition.withStaticSchema(
        name: "list_projects",
        description: "Remote Analysis's projects — spectra worked on together, with their units, line lists and z — and where each is kept: `storage` (the person's CANFAR storage, Verbinal-Analysis/<name>/project.json) or `mac` (this Mac). `title` is the project's own, as the person reads it; `name` is its folder's, which stays as made when the title changes. `storage` says whether a project can go to storage now: `available`; or `signedOut`, `none` (an account without CANFAR storage) or `checking`, and then projects are kept on this Mac and `storageNote` says why. `open` is the project open: where its file is, its revision, whether it is saved, its spectra, those this Mac could not open (`missing`, kept in it), and, while it opens, those still being read (`opening`: call again once it is empty). `open` also gives its `notes`, when it was `created`, and how many analysis `runs` it keeps. Projects are Remote Analysis's, not Spec Viewer's: what it shows while one is open (get_analysis_view) is what the project holds. add_to_project and remove_from_project change what it holds — a file is referred to where it is, never moved, copied or deleted — and update_project its title and notes. A project saves itself as the viewer changes; marks stay with each file. Read-only.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    let read: @Sendable () async -> Output
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output { await read() }
}

/// `create_project`: a new project, empty or of what is open — a proposal.
struct CreateSpecProjectTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite
    typealias Args = SpecProjectTools.CreateArgs
    typealias Payload = SpecProjectTools.CreateRequest

    let definition = AIToolDefinition.withStaticSchema(
        name: "create_project",
        description: "Make a project and open it in Remote Analysis — as the person's New Project… does. It starts empty; with `addOpen: true` it holds what is open in Remote Analysis now, with their units, line lists and z (the person's sheet asks them the same). `place`: \"storage\", the person's CANFAR storage (Verbinal-Analysis/<name>/), the default when they have it; or \"mac\", this Mac, where it goes anyway when they are signed out or have no storage (list_projects says which). Proposal-gated: its kind is where it writes — adding to the person's storage, or a file on this Mac. Once applied, the answer says where project.json was written.",
        schema: #"""
        {
          "type": "object",
          "required": ["name"],
          "properties": {
            "name": { "type": "string", "minLength": 1, "description": "Its title, kept as typed. Its folder is the title as CANFAR storage takes a name — spaces, accents, / : ; [ ] and the like become _ (\"NGC 6720 North\" in NGC_6720_North) — with the time added when that folder is taken. A title like another project's, whatever its case, is refused, with one offered." },
            "place": { "type": "string", "enum": ["storage", "mac"] },
            "addOpen": { "type": "boolean", "description": "Add what is open in Remote Analysis now. Without it, what is open closes; its files stay where they are." }
          },
          "additionalProperties": false
        }
        """#)

    let places: @Sendable () async throws -> SpecProjectTools.Places
    /// Why another project has this title already; nil when none does.
    var titleTaken: @Sendable (String, SpecProjectPlace) async -> String? = { _, _ in nil }

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        if let why = SpecProjectStore.problem(with: args.name) { throw ToolFailureReason.invalidArgument(why) }
        let now = try await places()
        let place: SpecProjectPlace
        switch args.place {
        case nil: place = now.preferred
        case "mac"?: place = .mac
        case "storage"?:
            if let why = now.storageNote { throw ToolFailureReason.invalidArgument("\(why) Ask for place \"mac\", or wait until storage is available.") }
            place = .storage
        default: throw ToolFailureReason.invalidArgument("place is \"storage\" or \"mac\"")
        }
        // The title as typed (plan 67): its folder is the title as storage takes a name, made by the store.
        let title = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Refused before the person is asked: the same check that would refuse it once allowed.
        if let why = await titleTaken(title, place) { throw ToolFailureReason.invalidArgument(why) }
        let where_ = place == .storage ? "in your CANFAR storage" : "on this Mac"
        let adding = args.addOpen == true
        return try ProposalPlan.encoding(
            kind: "create_project",
            summary: "Create the project “\(title)” \(where_), \(adding ? "with what is open in Remote Analysis" : "empty")",
            payload: SpecProjectTools.CreateRequest(name: title, place: place, addOpen: adding ? true : nil))
    }
}

/// `copy_project_to_storage`: a project on this Mac copied to the
/// person's storage — a proposal; the Mac's copy stays.
struct CopySpecProjectToStorageTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite
    typealias Args = SpecProjectTools.NameArgs
    typealias Payload = SpecProjectTools.NameRequest

    let definition = AIToolDefinition.withStaticSchema(
        name: "copy_project_to_storage",
        description: "Copy a project kept on this Mac to the person's CANFAR storage (Verbinal-Analysis/<name>/), as their Copy to CANFAR Storage… does — for a project made while they were signed out or had no storage; one named with a space or an accent goes as the name storage takes (\"NGC 6720 North\" as \"NGC_6720_North\"). As the viewer shows it when it is the one open, which then opens from storage. The copy on this Mac stays: remove_project_from_mac removes it, as its own step. Proposal-gated: it adds to the person's storage.",
        schema: #"""
        {
          "type": "object",
          "required": ["name"],
          "properties": { "name": { "type": "string", "minLength": 1 } },
          "additionalProperties": false
        }
        """#)

    let places: @Sendable () async throws -> SpecProjectTools.Places

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let now = try await places()
        if let why = now.storageNote { throw ToolFailureReason.invalidArgument(why) }
        let name = try now.onThisMac(args.name)
        // It goes to storage under its kept name.
        let stored = SpecProjectStore.keptName(name)
        guard !now.has(stored, .storage) else { throw ToolFailureReason.invalidArgument("The person's storage has a project “\(stored)” already") }
        return try ProposalPlan.encoding(kind: "copy_project_to_storage",
                                         summary: "Copy the project “\(name)” to your CANFAR storage",
                                         payload: SpecProjectTools.NameRequest(name: name))
    }
}

/// `remove_project_from_mac`: the old copy of a project now in the
/// person's storage — a proposal, a removal.
struct RemoveSpecProjectFromMacTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive
    typealias Args = SpecProjectTools.NameArgs
    typealias Payload = SpecProjectTools.NameRequest

    let definition = AIToolDefinition.withStaticSchema(
        name: "remove_project_from_mac",
        description: "Remove the copy on this Mac of a project that is in the person's CANFAR storage too, as their Remove the Copy on This Mac… does; the project stays in storage. Only such a copy: a project kept only on this Mac is not removed, nor one open from this Mac. Proposal-gated: a removal of files on this Mac.",
        schema: #"""
        {
          "type": "object",
          "required": ["name"],
          "properties": { "name": { "type": "string", "minLength": 1 } },
          "additionalProperties": false
        }
        """#)

    let places: @Sendable () async throws -> SpecProjectTools.Places

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let now = try await places()
        let name = try now.onThisMac(args.name)
        guard now.has(name, .storage) || now.has(SpecProjectStore.keptName(name), .storage) else {
            throw ToolFailureReason.invalidArgument("“\(name)” is only on this Mac: copy_project_to_storage first")
        }
        return try ProposalPlan.encoding(kind: "remove_project_from_mac",
                                         summary: "Remove the project “\(name)” from this Mac; it stays in your CANFAR storage",
                                         payload: SpecProjectTools.NameRequest(name: name))
    }
}

extension AppState {
    func makeSpecProjectTools() -> [any AITool] {
        let places: @Sendable () async throws -> SpecProjectTools.Places = { [weak self] in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return await SpecProjectTools.places(self.projectSession.projects)
        }
        return [ListSpecProjectsTool { [weak self] in
            guard let self else { return SpecProjectTools.Listing(storage: "signedOut", storageNote: nil, projects: [], open: nil) }
            await self.projectSession.projects.refresh()
            return await SpecProjectTools.listing(self.projectSession)
        },
                CreateSpecProjectTool(places: places, titleTaken: { [weak self] title, place in
                    await self?.projectSession.projects.titleTaken(title, in: place)
                }), CopySpecProjectToStorageTool(places: places),
                RemoveSpecProjectFromMacTool(places: places), makeOpenSpecProjectTool(), makeCloseSpecProjectTool()]
    }

    /// What the project proposals do once the person allows them. A new
    /// one goes where they approved: storage gone since is said, not
    /// swapped for this Mac.
    func makeSpecProjectAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        [ResultApplier<SpecProjectTools.CreateRequest>(
            kind: "create_project",
            result: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                let session = await MainActor.run { self.projectSession }
                await session.projects.refresh()
                try await session.createProject(named: request.name, in: request.place, adding: request.addOpen == true)
                return await MainActor.run {
                    guard let open = session.projects.open else { return AutoAppliedAck.Extra() }
                    let location = session.projects.location(of: open.entry)
                    self.navigateTo(.remoteAnalysis)
                    return request.place == .mac ? AutoAppliedAck.Extra(file: location)
                        : AutoAppliedAck.Extra(note: "Written to your CANFAR storage at \(location)")
                }
            },
            activity: activity),
         ResultApplier<SpecProjectTools.NameRequest>(
            kind: "copy_project_to_storage",
            result: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                try await self.projectSession.copyProjectToStorage(request.name)
                let path = StorageProjectPlace.path(SpecProjectStore.keptName(request.name))
                return AutoAppliedAck.Extra(note: "Copied to your CANFAR storage at \(path); the copy on this Mac stays")
            },
            activity: activity),
         ResultApplier<SpecProjectTools.NameRequest>(
            kind: "remove_project_from_mac",
            result: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                try await self.projectSession.projects.removeFromMac(request.name)
                let path = StorageProjectPlace.path(SpecProjectStore.keptName(request.name))
                return AutoAppliedAck.Extra(note: "Removed from this Mac; it stays in your CANFAR storage at \(path)")
            },
            activity: activity)]
    }

    func makeOpenSpecProjectTool() -> LiveViewTool<SpecProjectTools.EntryArgs, SpecProjectTools.Listing> {
        LiveViewTool(definition: .withStaticSchema(
            name: "open_project",
            description: "Open a project in Remote Analysis, in place of the spectra open there, as the person's Open Project does: each of its spectra opened from where it is (the person's storage, Research, or this Mac), shown as it was kept. Those this Mac cannot open stay in it, as `missing`. Give `place` when two projects share a name. From this Mac's copy when storage cannot be reached (`status` says so). Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "required": ["name"],
              "properties": {
                "name": { "type": "string", "minLength": 1 },
                "place": { "type": "string", "enum": ["storage", "mac"] }
              },
              "additionalProperties": false
            }
            """#)) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            let session = await MainActor.run { self.projectSession }
            await session.projects.refresh()
            let entries = await MainActor.run { session.projects.entries }
            let matching = SpecProjectTools.matching(args.name, in: entries.filter { args.place == nil || $0.place.rawValue == args.place })
            guard let entry = matching.first else {
                let names = entries.map { "\($0.name) (\($0.place.rawValue))" }
                return .failure(.unknownTarget("No project “\(args.name)”\(args.place.map { " in \($0)" } ?? ""). There are: \(names.isEmpty ? "none" : names.joined(separator: ", "))"))
            }
            guard matching.count == 1 else {
                return .failure(.invalidArgument(SpecProjectTools.several(matching, asked: args.name)))
            }
            do {
                try await session.openProject(entry) { [weak self] in await self?.locate($0) }
            } catch {
                return .failure(.backendError(Problem(error).message))
            }
            return await MainActor.run {
                self.navigateTo(.remoteAnalysis)
                self.logSpec("open_project", "Opened the project “\(entry.name)” in Remote Analysis")
                return .success(SpecProjectTools.listing(session))
            }
        }
    }

    func makeCloseSpecProjectTool() -> LiveViewTool<EmptyArgs, SpecProjectTools.Listing> {
        LiveViewTool(definition: .withStaticSchema(
            name: "close_project",
            description: "Close the project open in Remote Analysis and its spectra, as the person's Close Project does. It was saved as it changed. Live-applied; no proposal.",
            schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)) { [weak self] _ in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            guard let name = await MainActor.run(body: { self.projectSession.projects.open?.entry.name }) else {
                return .failure(.notOpen("No project is open"))
            }
            // What it changed in the last moment is saved to it first (plan 95 O3).
            await self.projectSession.leaveProject()
            return await MainActor.run {
                self.logSpec("close_project", "Closed the project “\(name)”")
                return .success(SpecProjectTools.listing(self.projectSession))
            }
        }
    }
}
