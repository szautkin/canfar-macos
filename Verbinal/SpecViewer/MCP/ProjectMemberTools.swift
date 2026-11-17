// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A project's own list and words, for assistants (plan 67 phase 2, D4):
/// what the person's Add Source, Remove from Project, Locate… and Project
/// tab do. Adding and removing apply at once, as the person's do, and the
/// bar says who did it with the way back; a title or notes are proposed.
enum ProjectMemberTools {
    struct UpdateArgs: Decodable, Sendable {
        var title: String? = nil
        var notes: String? = nil
    }

    /// The proposal: the project it was asked of, so it is never applied to another opened since.
    struct UpdateRequest: Codable, Sendable, Equatable {
        let name: String
        let place: SpecProjectPlace
        var title: String? = nil
        var notes: String? = nil
    }

    struct AddArgs: Decodable, Sendable {
        let path: String?
        let downloaded_observation_id: String?
        let file: String?
        /// A member not on this Mac, by name: the file given is where it is now (the person's Locate…).
        let missing: String?
    }

    struct RemoveArgs: Decodable, Sendable { let source: String }
}

/// `update_project`: the open project's title or notes — a proposal.
struct UpdateProjectTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite
    typealias Args = ProjectMemberTools.UpdateArgs
    typealias Payload = ProjectMemberTools.UpdateRequest

    let definition = AIToolDefinition.withStaticSchema(
        name: "update_project",
        description: "Change the open project's title or notes, as the person's Project tab does. A title like another project's, whatever its case, is refused, with one offered; the project's folder stays as it was made (list_projects `name`). Notes replace the notes there are: read them first (list_projects `open.notes`). Proposal-gated: its kind is notes and saved things.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "title": { "type": "string", "minLength": 1 },
            "notes": { "type": "string" }
          },
          "additionalProperties": false
        }
        """#)

    /// The request for `args` and its summary, checked against the project open now.
    let prepare: @Sendable (Args) async throws -> (request: Payload, summary: String)

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard args.title != nil || args.notes != nil else { throw ToolFailureReason.invalidArgument("Give `title`, `notes` or both") }
        let (request, summary) = try await prepare(args)
        return try ProposalPlan.encoding(kind: "update_project", summary: summary, payload: request)
    }
}

extension AppState {
    func makeProjectMemberTools() -> [any AITool] {
        [UpdateProjectTool { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await self.updateRequest(args)
        },
         makeAddToProjectTool(), makeRemoveFromProjectTool(), makeDeleteProjectTool()]
    }

    /// What `update_project` would change in the project open now, and how
    /// its summary says it; refused as the Project tab refuses.
    private func updateRequest(_ args: ProjectMemberTools.UpdateArgs) async throws -> (request: ProjectMemberTools.UpdateRequest, summary: String) {
        let store = projectSession.projects
        guard let open = store.open else { throw ToolFailureReason.notOpen("No project is open: open_project or create_project first") }
        var request = ProjectMemberTools.UpdateRequest(name: open.entry.name, place: open.entry.place)
        var said: [String] = []
        if let title = args.title?.trimmingCharacters(in: .whitespacesAndNewlines), title != open.project.title {
            if let why = SpecProjectStore.problem(with: title) { throw ToolFailureReason.invalidArgument(why) }
            await store.refresh()
            if let why = await store.titleTaken(title, in: open.entry.place, except: open.entry) { throw ToolFailureReason.invalidArgument(why) }
            request.title = title
            said.append("Rename the project “\(open.project.title)” to “\(title)”")
        }
        if let notes = args.notes, notes != open.project.notes {
            request.notes = notes
            said.append(said.isEmpty ? "Change the notes of the project “\(open.project.title)”" : "change its notes")
        }
        guard !said.isEmpty else { throw ToolFailureReason.invalidArgument("The project “\(open.project.title)” has that title and those notes already") }
        return (request, said.joined(separator: ", and "))
    }

    /// What `update_project` does once the person allows it: to the project
    /// it was asked of, when it is still the one open.
    func makeProjectMemberAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        [ResultApplier<ProjectMemberTools.UpdateRequest>(
            kind: "update_project",
            result: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                let session = await MainActor.run { self.projectSession }
                let entry = SpecProjectStore.Entry(name: request.name, place: request.place)
                guard await MainActor.run(body: { session.projects.open?.entry == entry }) else {
                    throw ProposalApplyError.backendError("The project “\(request.name)” is no longer the one open: nothing was changed")
                }
                if let title = request.title { try await session.retitleProject(title, of: entry) }
                if let notes = request.notes { await session.setProjectNotes(notes, of: entry) }
                return AutoAppliedAck.Extra(note: request.title.map { "Renamed to “\($0)”; its folder stays “\(request.name)”" } ?? "Its notes changed")
            },
            activity: activity),
         makeDeleteProjectApplier(activity: activity)]
    }

    /// `add_to_project`: a file into the project open, as Add Source does —
    /// or, with `missing`, a member not on this Mac found where it is now.
    func makeAddToProjectTool() -> LiveViewTool<ProjectMemberTools.AddArgs, SpecProjectTools.Listing> {
        let store = researchModel.observationStore
        return LiveViewTool(definition: .withStaticSchema(
            name: "add_to_project",
            description: "Add a file to the project open, as the person's Add Source does: a spectrum, an image or a photometry table, by `path` (an absolute local path) or `downloaded_observation_id` (a Research record: its main file, or `file` by name). The project refers to it where it is: nothing is moved or copied. It is shown, and the person's bar says you added it, with Remove from Project. With `missing` (the name of a member list_projects gives as `open.missing`), the file given is that member, found where it is now — the person's Locate…: the same entry, shown as it was kept. Tell the person what you add. Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "properties": {
                "path": { "type": "string", "minLength": 1 },
                "downloaded_observation_id": { "type": "string" },
                "file": { "type": "string", "minLength": 1 },
                "missing": { "type": "string", "minLength": 1 }
              },
              "additionalProperties": false
            }
            """#)) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            let session = await MainActor.run { self.projectSession }
            guard let project = await MainActor.run(body: { session.projects.open?.project.title }) else {
                return .failure(.notOpen("No project is open: open_project or create_project first; open_spectrum opens a file without one"))
            }
            guard args.path != nil || args.downloaded_observation_id != nil else {
                return .failure(.invalidArgument("Give `path` or `downloaded_observation_id`"))
            }
            let url: URL
            do {
                url = try await self.specFileURL(path: args.path, record: args.downloaded_observation_id, file: args.file, store: store)
            } catch let failure as ToolFailureReason {
                return .failure(failure)
            } catch { return .failure(.backendError("\(error)")) }
            await MainActor.run { self.navigateTo(.specViewer) }
            if let name = args.missing {
                guard let entry = await MainActor.run(body: { session.projectMissing.first { $0.name.caseInsensitiveCompare(name) == .orderedSame || $0.id == name } }) else {
                    let missing = await MainActor.run { session.projectMissing.map(\.name) }
                    return .failure(.unknownTarget("No member “\(name)” is missing from “\(project)”\(missing.isEmpty ? "" : ": \(missing.joined(separator: ", ")) are")"))
                }
                guard await session.locate(entry, at: url) else {
                    let why = await MainActor.run { session.workspace.document.state.problem?.message }
                    return .failure(.invalidArgument(why ?? "\(url.lastPathComponent) holds nothing Spec Viewer reads"))
                }
                return await MainActor.run {
                    self.logSpec("add_to_project", "Found \(entry.name) of the project “\(project)” at \(url.lastPathComponent)")
                    return .success(SpecProjectTools.listing(session))
                }
            }
            if await MainActor.run(body: { session.workspace.isOpen(url) }) {
                return .failure(.invalidArgument("\(url.lastPathComponent) is in the project “\(project)” already"))
            }
            if let refused = await self.readRefusal(url, said: SourceFacts()) { return .failure(refused) }
            guard let item = await session.workspace.openItem(url, by: .assistant) else {
                let why = await MainActor.run { session.workspace.document.state.problem?.message }
                return .failure(.invalidArgument(why ?? "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read"))
            }
            return await MainActor.run {
                self.saidAdded(item.id, url.lastPathComponent)
                self.logSpec("add_to_project", "Added \(url.lastPathComponent) to the project “\(project)”")
                return .success(SpecProjectTools.listing(session))
            }
        }
    }

    /// `remove_from_project`: a member out of the project open — the
    /// reference, never its file — as the person's Remove from Project does.
    func makeRemoveFromProjectTool() -> LiveViewTool<ProjectMemberTools.RemoveArgs, SpecProjectTools.Listing> {
        LiveViewTool(definition: .withStaticSchema(
            name: "remove_from_project",
            description: "Take a file out of the project open, as the person's Remove from Project does: the project no longer refers to it, and it is no longer shown. Its file is never deleted, nor its marks. `source`: \(SpecViewerTools.sourceKeyRule); or a member not on this Mac by name (list_projects `open.missing`). The person's bar says you removed it, with Put It Back. Tell the person why. Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "required": ["source"],
              "properties": { "source": { "type": "string", "minLength": 1 } },
              "additionalProperties": false
            }
            """#)) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            return await MainActor.run {
                let session = self.projectSession
                guard let project = session.projects.open?.project.title else {
                    return .failure(.notOpen("No project is open: there is nothing to remove from"))
                }
                if let missing = session.projectMissing.first(where: { $0.name.caseInsensitiveCompare(args.source) == .orderedSame || $0.id == args.source }) {
                    session.removeMissing(missing)
                    self.logSpec("remove_from_project", "Took \(missing.name), not on this Mac, out of the project “\(project)”")
                    return .success(SpecProjectTools.listing(session))
                }
                let found: (id: UUID, title: String)
                do throws(ToolFailureReason) {
                    let source = try session.workspace.source(named: args.source)
                    found = (source.id, source.title)
                } catch {
                    return .failure(error)
                }
                guard let removed = session.removeFromProject(found.id) else {
                    return .failure(.unknownTarget("\(found.title) is not in the project “\(project)”"))
                }
                session.assistantNote = .init(what: .removed(removed), name: removed.url.lastPathComponent)
                self.logSpec("remove_from_project", "Took \(removed.url.lastPathComponent) out of the project “\(project)”; the file stays")
                return .success(SpecProjectTools.listing(session))
            }
        }
    }
}
