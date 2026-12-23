// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O3 (ProjectSaveOracleTests): read docs/oracles.md before changing it.

import Foundation
import VerbinalKit

/// The viewer and its project (plan 55 tier 1.3): what a project keeps of
/// the viewer, saved when the edits settle; a project opened into the
/// viewer, each of its files found where it is.
extension SpecProjectSession {
    /// How long edits settle before the project is saved.
    static let projectSaveDelay: Duration = .milliseconds(800)

    /// `base` as the workspace has it now: its sources — those this Mac could
    /// not open too — and how they are shown; the rest of it — its id, title,
    /// notes, what a newer Verbinal wrote (plan 67) — as it was.
    func projectSnapshot(of base: SpecProject) -> SpecProject {
        func keep(_ sourceID: UUID, _ url: URL, _ identity: String, choice: String, kind: AnalysisDescriptor.DataKind?,
                  facts: SourceFacts = SourceFacts(), by: [SourceFacts.Name: MadeBy] = [:]) -> SpecProject.Source {
            let id = projectSourceIDs[sourceID] ?? UUID().uuidString
            projectSourceIDs[sourceID] = id
            projects.remember(url, as: identity)
            return SpecProject.Source(id: id, identity: identity, name: url.lastPathComponent, choice: choice, kind: kind,
                                      facts: facts, factsBy: by)
        }
        var kept: [SpecProject.Source] = workspace.sources.map {
            keep($0.id, $0.url, $0.identity, choice: $0.chosen, kind: nil, facts: $0.facts, by: $0.factsBy)
        }
        kept += workspace.images.map { keep($0.id, $0.url, $0.identity, choice: "", kind: .image) }
        kept += workspace.photometry.map { keep($0.id, $0.url, $0.identity, choice: "", kind: .photometry, facts: $0.facts, by: $0.factsBy) }
        // Added on another device and merged by a save: listed with those not opened here. Left out, the
        // next save took it for one removed on this Mac.
        heldSourceIDs.formUnion(kept.map(\.id) + projectMissing.map(\.id))
        let arrived = base.sources.filter { heldSourceIDs.insert($0.id).inserted }
        if !arrived.isEmpty { projectMissing += arrived }
        kept += projectMissing
        // Units by what they are, never by their label (plan 59 Q6).
        let view = SpecProject.View(spectralUnit: workspace.display.spectralUnit?.id, fluxUnit: workspace.display.fluxUnit?.machine,
                                    selected: workspace.selectedID.flatMap { projectSourceIDs[$0] }, redshift: workspace.display.redshift,
                                    lineLists: workspace.display.lineLists, lineMedium: workspace.display.lineMedium)
        // Its runs are the store's, kept as each finishes: the viewer only carries them.
        var project = base
        project.sources = kept
        project.view = view
        project.runs = projects.open?.project.runs ?? base.runs
        return project
    }

    /// The open project is saved once the edits settle — not on every
    /// zoom: what it keeps did not change, and the store writes nothing.
    func projectMayHaveChanged() {
        guard !loadingProject, let open = projects.open else { return }
        projectSave?.cancel()
        let delay = saveDelay
        projectSave = Task { [weak self] in
            try? await Task.sleep(for: delay)
            // The project as it is then: a title or notes changed meanwhile are not taken back.
            guard let self, !Task.isCancelled, let now = self.projects.open, now.entry == open.entry else { return }
            let snapshot = self.projectSnapshot(of: now.project)
            // Its own task, so leaving the project never cuts the write off half way (P4).
            let write = Task { await self.projects.save(snapshot) }
            self.projectWrite = write
            await write.value
        }
    }

    /// `open`'s project as the workspace has it; as kept while a project is
    /// loading, when the workspace does not hold it whole.
    private func current(_ open: SpecProjectStore.Open) -> SpecProject {
        loadingProject ? open.project : projectSnapshot(of: open.project)
    }

    /// No save waits any longer; a write on its way has landed.
    func settleWrites() async {
        projectSave?.cancel()
        await projectWrite?.value
        await projects.settleSaves()
    }

    /// The edits still settling, notes typed with them, saved now to the
    /// project they were made in, before it is left: for another, a new one,
    /// or closed (plan 95 O3, P3 and P6: a file opened, or notes typed, in
    /// the 0.8 s before were lost to it). The store writes nothing when
    /// nothing changed.
    func saveSettling() async {
        await saveTypedNotes()
        await settleWrites()
        guard !loadingProject, let open = projects.open else { return }
        await projects.save(projectSnapshot(of: open.project))
    }

    /// Makes a project in `place` and opens it (plan 67 4b decision 1): of
    /// what is open when the person says `adding`, else empty — what was
    /// open closed, its files where they are.
    func createProject(named name: String, in place: SpecProjectPlace, adding: Bool) async throws {
        // Refused before anything closes: a taken title leaves the quick look as it was.
        if let why = SpecProjectStore.problem(with: name) { throw Problem(.refused, why, retry: false) }
        await projects.refresh()
        if let why = await projects.titleTaken(name, in: place) { throw Problem(.refused, why, retry: false) }
        // Settled last: what was done while storage was asked goes with it.
        await saveSettling()
        // Nothing done from here is saved to the project still open. Starting empty closes what is
        // open, and the close settled into a save of that project; a project made in storage takes
        // seconds, longer than the save waits, so the save wrote the project still open with
        // nothing in it — 16293-2422 lost its eight sources (QA 81).
        loads += 1
        defer { loads -= 1 }
        // An opening still reading stops; what it had not read yet stays listed with what is added.
        openGeneration += 1
        if adding { projectMissing += projectOpening }
        projectOpening = []
        let kept = (ids: projectSourceIDs, missing: projectMissing)
        if !adding { closeAll() }
        projectSourceIDs = [:]
        projectMissing = []
        heldSourceIDs = []
        assistantNote = nil
        pendingAdd = nil
        // Its own runs, none yet: the project still open is the one it is made from, and its runs
        // were carried into it — an empty project listed another's failed run, and deleting it
        // would have deleted that run (QA 79, 79-P-2).
        var made = projectSnapshot(of: SpecProject(title: name, created: Date()))
        made.runs = []
        do {
            try await projects.create(made, in: place, preflighted: true)
        } catch {
            if adding {
                // Still open, as it was: its sources keep their ids.
                (projectSourceIDs, projectMissing) = kept
            } else {
                // What was open is closed, as asked: never saved as the empty screen.
                projects.close()
            }
            throw error
        }
        projectSave?.cancel()
        onProjectChanged?()
        if workspace.isEmpty { tile?.detailPane = .project }
    }

    /// Gives the open project a new title — refused when another project
    /// has it (D6); its folder stays as made (D1). With `entry`, only when
    /// it is still the one open: a title typed for one is never another's.
    /// `notes` given with it are kept in the same save.
    func retitleProject(_ title: String, notes: String? = nil, of entry: SpecProjectStore.Entry? = nil) async throws {
        guard let open = projects.open else { throw Problem(.refused, String(localized: "No project is open"), retry: false) }
        if let entry, open.entry != entry { return }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let why = SpecProjectStore.problem(with: title) { throw Problem(.refused, why, retry: false) }
        if let why = await projects.titleTaken(title, in: open.entry.place, except: open.entry) { throw Problem(.refused, why, retry: false) }
        await settleWrites()
        guard let now = projects.open, now.entry == open.entry else { return }
        var project = current(now)
        project.title = title
        if let notes { project.notes = notes }
        await projects.save(project)
    }

    /// Notes the person types in the Project tab for `entry`: saved once
    /// they stop typing, not on every key.
    func typeNotes(_ notes: String, of entry: SpecProjectStore.Entry?) {
        // The notes shown being filled from the project is not typing: kept as typed, they would be
        // written over a change made to it meanwhile.
        if let entry, typedNotes?.entry != entry, projects.open?.entry == entry, projects.open?.project.notes == notes { return }
        notesSave?.cancel()
        typedNotes = entry.map { (notes, $0) }
        guard entry != nil else { return }
        let delay = saveDelay
        notesSave = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.saveTypedNotes()
        }
    }

    /// The notes typed last, saved now to the project they were typed in.
    /// Kept until saved: a project left meanwhile saves them first.
    func saveTypedNotes() async {
        notesSave?.cancel()
        guard let typed = typedNotes else { return }
        await setProjectNotes(typed.notes, of: typed.entry)
        if let now = typedNotes, now == typed { typedNotes = nil }
    }

    /// The open project's notes, as the person wrote them; with `entry`,
    /// only when it is still the one open.
    func setProjectNotes(_ notes: String, of entry: SpecProjectStore.Entry? = nil) async {
        guard let open = projects.open, open.project.notes != notes, entry == nil || open.entry == entry else { return }
        // The save it stops is made here, with the notes: an edit settling is never dropped.
        await settleWrites()
        guard let now = projects.open, now.entry == open.entry else { return }
        var project = current(now)
        project.notes = notes
        await projects.save(project)
    }

    /// Opens `entry` in place of what is open: each source found by
    /// `locate` (storage, Research, or this Mac), shown as it was. Answers
    /// the sources this Mac could not open — kept in the project.
    @discardableResult
    func openProject(_ entry: SpecProjectStore.Entry, locate: (SpecProject.Source) async -> URL?) async throws -> [SpecProject.Source] {
        await saveSettling()
        loads += 1
        defer { loads -= 1 }
        let project = try await projects.open(entry)
        guard projects.open?.entry == entry else { throw ProjectOpenSuperseded() }
        openGeneration += 1
        let generation = openGeneration
        closeAll()
        heldSourceIDs = Set(project.sources.map(\.id))
        // Every source listed at once, until its file is read (the person,
        // 2026-11-28), and the selection set once: the project's own, the
        // first file read standing in until that one is. Each file read is
        // selected by openItem; the list no longer follows it down.
        projectOpening = project.sources
        defer { if generation == openGeneration { projectOpening = [] } }
        // Without one, the list's first: its spectra come before its images and photometry.
        let chosen = project.view.selected
            ?? (project.sources.first { ($0.kind ?? .spectrum) == .spectrum } ?? project.sources.first)?.id
        var held: UUID?
        var missing: [SpecProject.Source] = []
        for source in project.sources {
            let url = await locate(source)
            guard generation == openGeneration else { throw ProjectOpenSuperseded() }
            let id = UUID()
            var found: SpecItem?
            if let url { found = await workspace.openItem(url, id: id) }
            guard generation == openGeneration else {
                // Read for a project no longer the one opening: taken out again, when this read put it there.
                if found?.id == id { workspace.close(id) }
                throw ProjectOpenSuperseded()
            }
            projectOpening.removeAll { $0.id == source.id }
            guard let opened = found else { missing.append(source); continue }
            show(source, as: opened)
            if held == nil || source.id == chosen { held = opened.id }
            workspace.selectedID = held
        }
        projectMissing = missing
        if workspace.isEmpty { tile?.detailPane = .project }
        var shown = workspace.display
        shown.spectralUnit = project.view.spectralUnit.flatMap(SpectralUnit.kept)
        shown.fluxUnit = project.view.fluxUnit.flatMap(FluxUnit.kept)
        shown.redshift = project.view.redshift
        shown.lineLists = project.view.lineLists
        shown.lineMedium = project.view.lineMedium
        workspace.display = shown
        workspace.selectedID = held
        workspace.refreshPlot()
        return missing
    }

    /// Copies the project `name` on this Mac to the person's storage: as
    /// the viewer shows it, when it is the one open.
    func copyProjectToStorage(_ name: String) async throws {
        var shown: SpecProject?
        // Notes just typed are saved first: the copy is what the person sees.
        await saveTypedNotes()
        await settleWrites()
        if let open = projects.open, open.entry == .init(name: name, place: .mac) {
            shown = current(open)
        }
        try await projects.copyToStorage(name, as: shown)
    }

    /// Asks the person before the open project is deleted, saying what goes
    /// — read from where it is kept: never offline.
    func askToDeleteProject() async throws {
        guard let entry = projects.open?.entry else { return }
        deletionAsked = try await projects.deletion(of: entry)
    }

    /// Deletes the project `entry` (plan 67 D2): storage asked first — never
    /// offline — then closed when it is the one open, then deleted. The
    /// files it refers to stay where they are, with their marks.
    func deleteProject(_ entry: SpecProjectStore.Entry) async throws {
        let planned = try await projects.deletion(of: entry)
        if projects.open?.entry == entry { closeProject() }
        try await projects.delete(entry, planned: planned)
    }

    /// Leaves the open project, its edits still settling saved to it first,
    /// and closes it and the spectra it opened: the person's Close Project.
    func leaveProject() async {
        await saveSettling()
        closeProject()
    }

    /// Closes the project and the spectra it opened, saving nothing: a
    /// project being deleted, or one already saved.
    func closeProject() {
        projectSave?.cancel()
        notesSave?.cancel()
        typedNotes = nil
        deletionAsked = nil
        fileDeletionAsked = nil
        openGeneration += 1
        projectOpening = []
        projects.close()
        closeAll()
        if tile?.detailPane == .project { tile?.detailPane = .spectrum }
    }

    private func closeAll() {
        for file in workspace.openFiles { workspace.close(file.id) }
        projectSourceIDs = [:]
        projectMissing = []
        heldSourceIDs = []
        assistantNote = nil
        pendingAdd = nil
        onProjectChanged?()
    }
}
