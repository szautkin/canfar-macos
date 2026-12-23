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
        var path: String? = nil
        var downloaded_observation_id: String? = nil
        var file: String? = nil
        /// A member not on this Mac, by name: the file given is where it is now (the person's Locate…).
        var missing: String? = nil
        /// A source open in Spec Viewer, with what was said of it and its choice: its Add to Project (plan 69).
        var source: String? = nil
        /// A run of the open project, by its id: its product that is a spectrum, Open as a Source (plan 69 D5).
        var run: String? = nil
        /// With `run`: which of its products, by its name (`table`) or its file's; its one spectrum product when absent.
        var product: String? = nil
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
                var said: [String] = []
                if let title = request.title {
                    // One save, so one revision, when the notes change with it.
                    try await session.retitleProject(title, notes: request.notes, of: entry)
                    said.append("Renamed to “\(title)”; its folder stays “\(request.name)”")
                    if request.notes != nil { said.append("its notes changed") }
                } else if let notes = request.notes {
                    await session.setProjectNotes(notes, of: entry)
                    said.append("Its notes changed")
                }
                return AutoAppliedAck.Extra(note: said.joined(separator: "; "))
            },
            activity: activity),
         makeDeleteProjectApplier(activity: activity)]
    }

    /// `add_to_project`: a file into the project open, as Add Source does; a
    /// source open in Spec Viewer, as its Add to Project does; a run's
    /// product, as Open as a Source does — or, with `missing`, a member not on
    /// this Mac found where it is now.
    func makeAddToProjectTool() -> LiveViewTool<ProjectMemberTools.AddArgs, SpecProjectTools.Listing> {
        let store = researchModel.observationStore
        return LiveViewTool(definition: .withStaticSchema(
            name: "add_to_project",
            description: "Add a file to the project open in Remote Analysis: a spectrum, an image or a photometry table. Give one of: `path` (an absolute local path) or `downloaded_observation_id` (a Research record: its main file, or `file` by name), as the person's Add Source does; `source`, a source open in Spec Viewer (get_spec_view lists them), with what was said of it and the spectrum chosen, as Spec Viewer's Add to Project does; or `run` (a run of the open project, list_analysis_runs), its product that is a spectrum — Stack epochs' stack and each epoch, Normalize continuum's normalized spectrum, the spectrum and its continuum — as Open as a Source does, `product` naming one by its name or file when the run kept several (one in the project already is selected). The project refers to it where it is: nothing is moved or copied. It is shown, and the person's bar says you added it, with Remove from Project. With `missing` (the name of a member list_projects gives as `open.missing`), the file given by `path` or `downloaded_observation_id` is that member, found where it is now — the person's Locate…: the same entry, shown as it was kept. Tell the person what you add. Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "properties": {
                "path": { "type": "string", "minLength": 1 },
                "downloaded_observation_id": { "type": "string" },
                "file": { "type": "string", "minLength": 1 },
                "missing": { "type": "string", "minLength": 1 },
                "source": { "type": "string", "minLength": 1, "description": "A source open in Spec Viewer — \#(SpecViewerTools.sourceKeyRule)." },
                "run": { "type": "string", "minLength": 1, "description": "A run of the open project, by its id: its product that is a spectrum." },
                "product": { "type": "string", "minLength": 1, "description": "With `run`: which product, by its name (\"table\") or its file's." }
              },
              "additionalProperties": false
            }
            """#)) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            let session = await MainActor.run { self.projectSession }
            guard let (entry, project) = await MainActor.run(body: { session.projects.open.map { ($0.entry, $0.project.title) } }) else {
                return .failure(.notOpen("No project is open: open_project or create_project first; open_spectrum opens a file in Spec Viewer, to look at"))
            }
            if let refused = Self.addRefusal(args) { return .failure(refused) }
            if let run = args.run { return await self.addRunProduct(run, product: args.product, to: project) }
            if let key = args.source { return await self.addFromSpecViewer(key, to: project) }
            let url: URL
            do {
                url = try await self.specFileURL(path: args.path, record: args.downloaded_observation_id, file: args.file, store: store)
            } catch let failure as ToolFailureReason {
                return .failure(failure)
            } catch { return .failure(.backendError(errorWords(error))) }
            // Another project opened while the file was read: never changed in its place.
            let changed = ToolFailureReason.invalidArgument("The project “\(project)” is no longer the one open: nothing was changed")
            guard await MainActor.run(body: { session.projects.open?.entry == entry }) else { return .failure(changed) }
            if let name = args.missing {
                guard let member = await MainActor.run(body: { session.projectMissing.first { $0.name.caseInsensitiveCompare(name) == .orderedSame || $0.id == name } }) else {
                    let missing = await MainActor.run { session.projectMissing.map(\.name) }
                    return .failure(.unknownTarget("No member “\(name)” is missing from “\(project)”\(missing.isEmpty ? "" : ": \(missing.joined(separator: ", ")) are")"))
                }
                guard await session.locate(member, at: url) else {
                    let why = await MainActor.run { session.workspace.document.state.problem?.message }
                    return .failure(.invalidArgument(why ?? "\(url.lastPathComponent) holds nothing Spec Viewer reads"))
                }
                return await MainActor.run {
                    self.navigateTo(.remoteAnalysis)
                    self.logSpec("add_to_project", "Found \(member.name) of the project “\(project)” at \(url.lastPathComponent)")
                    return .success(SpecProjectTools.listing(session))
                }
            }
            if let refused = await self.readRefusal(url, said: SourceFacts(), in: session.workspace) { return .failure(refused) }
            guard await MainActor.run(body: { session.projects.open?.entry == entry }) else { return .failure(changed) }
            let item: SpecItem
            do throws(AddToProjectRefusal) {
                item = try await self.addToProject(SpecSourceFile(url: url), by: .assistant)
            } catch {
                return .failure(.invalidArgument(error.message))
            }
            return await MainActor.run {
                self.navigateTo(.remoteAnalysis)
                self.saidAdded(item.id, url.lastPathComponent)
                self.logSpec("add_to_project", "Added \(url.lastPathComponent) to the project “\(project)”")
                return .success(SpecProjectTools.listing(session))
            }
        }
    }

    /// What `add_to_project` refuses before it reads anything: each argument
    /// without the one it goes with — said first, so `product` or `file`
    /// alone hears why — then one way of naming the file.
    nonisolated static func addRefusal(_ args: ProjectMemberTools.AddArgs) -> ToolFailureReason? {
        if args.file != nil, args.downloaded_observation_id == nil { return .invalidArgument(fileNeedsRecord) }
        if args.product != nil, args.run == nil { return .invalidArgument("`product` is a run's: give `run` with it") }
        let ways = [args.path, args.downloaded_observation_id, args.source, args.run].compactMap(\.self).count
        guard ways == 1 else {
            return .invalidArgument("Give one of `path`, `downloaded_observation_id`, `source` (a source open in Spec Viewer) or `run`")
        }
        if args.missing != nil, args.path == nil, args.downloaded_observation_id == nil {
            return .invalidArgument("`missing` is found by `path` or `downloaded_observation_id`: where the file is now")
        }
        return nil
    }

    /// A source open in Spec Viewer into the project, as its Add to Project
    /// does: one implementation, `AppState.addToProject` (plan 69).
    private func addFromSpecViewer(_ key: String, to project: String) async -> Result<SpecProjectTools.Listing, ToolFailureReason> {
        let file: SpecSourceFile
        do throws(ToolFailureReason) {
            let found = try specViewer.source(named: key)
            guard let made = specViewer.sourceFile(found.id) else { throw .unknownTarget("No source “\(key)” is open in Spec Viewer") }
            file = made
        } catch {
            return .failure(error)
        }
        let item: SpecItem
        do throws(AddToProjectRefusal) {
            item = try await addToProject(file, by: .assistant)
        } catch {
            return .failure(.invalidArgument(error.message))
        }
        navigateTo(.remoteAnalysis)
        saidAdded(item.id, file.url.lastPathComponent)
        logSpec("add_to_project", "Added \(file.url.lastPathComponent), open in Spec Viewer, to the project “\(project)”")
        return .success(SpecProjectTools.listing(projectSession))
    }

    /// Run `id`'s product that is a spectrum into the project, as Open as a
    /// Source does (plan 69 D5); one in it already is selected.
    private func addRunProduct(_ id: String, product: String?, to project: String) async -> Result<SpecProjectTools.Listing, ToolFailureReason> {
        let entry = projectSession.projects.open?.entry
        let chosen: (path: String, run: AnalysisRun)
        do {
            chosen = try await runProduct(run: id, product: product)
        } catch let failure as ToolFailureReason {
            return .failure(failure)
        } catch { return .failure(.backendError(errorWords(error))) }
        guard projectSession.projects.open?.entry == entry else {
            return .failure(.invalidArgument("The project “\(project)” is no longer the one open: nothing was changed"))
        }
        let name = (chosen.path as NSString).lastPathComponent
        do {
            if let added = try await openProduct(chosen.path, of: chosen.run, by: .assistant) {
                saidAdded(added.id, name)
                logSpec("add_to_project", "Added \(name), run \(id)'s product, to the project “\(project)”")
            } else {
                logSpec("add_to_project", "Showed \(name), run \(id)'s product, in the project “\(project)” already")
            }
        } catch {
            return .failure(.invalidArgument(Problem(error).message))
        }
        navigateTo(.remoteAnalysis)
        return .success(SpecProjectTools.listing(projectSession))
    }

    /// Run `id`'s product that is a spectrum (plan 66 piece 0): `product` by
    /// its name or its file's, else its one spectrum product.
    func runProduct(run id: String, product: String?) async throws -> (path: String, run: AnalysisRun) {
        guard let open = projectSession.projects.open else {
            throw ToolFailureReason.notOpen("No project is open: a run's products are its project's (open_project)")
        }
        guard let run = await projectSession.projects.run(id: id) else {
            throw ToolFailureReason.invalidArgument("No run \(id) in “\(open.project.title)”: list_analysis_runs lists them")
        }
        let products = run.envelope.products.sorted { $0.key < $1.key }
        let spectra = products.filter { !productSpectra($0.key, of: run).isEmpty }
        guard !products.isEmpty else { throw ToolFailureReason.invalidArgument("Run \(id) kept no product") }
        let said = { (list: [(key: String, value: String)]) in
            list.map { "\($0.key) (\(($0.value as NSString).lastPathComponent))" }.joined(separator: ", ")
        }
        let chosen: (key: String, value: String)
        if let wanted = product {
            guard let named = products.first(where: { $0.key == wanted || ($0.value as NSString).lastPathComponent == wanted }) else {
                throw ToolFailureReason.invalidArgument("Run \(id) has no product “\(wanted)”: it kept \(said(products))")
            }
            chosen = named
        } else {
            guard let only = spectra.first else {
                throw ToolFailureReason.invalidArgument("Run \(id) kept no spectrum: \(said(products)) — get_analysis_run gives its values")
            }
            guard spectra.count == 1 else {
                throw ToolFailureReason.invalidArgument("Run \(id)'s spectra: \(said(spectra)) — `product` names the one to add")
            }
            chosen = only
        }
        guard !productSpectra(chosen.key, of: run).isEmpty else {
            throw ToolFailureReason.invalidArgument("\((chosen.value as NSString).lastPathComponent) holds no spectrum: a table of values (get_analysis_run gives them)")
        }
        return (chosen.value, run)
    }

    /// The bar says an assistant added `id` to the project open.
    func saidAdded(_ id: UUID, _ name: String) {
        guard projectSession.projects.open != nil else { return }
        projectSession.assistantNote = .init(what: .added(id), name: name)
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
