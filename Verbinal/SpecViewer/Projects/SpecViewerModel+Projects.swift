// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The viewer and its project (plan 55 tier 1.3): what a project keeps of
/// the viewer, saved when the edits settle; a project opened into the
/// viewer, each of its files found where it is.
extension SpecViewerModel {
    /// How long edits settle before the project is saved.
    static let projectSaveDelay: Duration = .milliseconds(800)

    /// `base` as the viewer has it now: its sources — those this Mac could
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
        var kept: [SpecProject.Source] = sources.map {
            keep($0.id, $0.url, $0.identity, choice: $0.chosen, kind: nil, facts: $0.facts, by: $0.factsBy)
        }
        kept += images.map { keep($0.id, $0.url, $0.identity, choice: "", kind: .image) }
        kept += photometry.map { keep($0.id, $0.url, $0.identity, choice: "", kind: .photometry, facts: $0.facts, by: $0.factsBy) }
        kept += projectMissing
        // Units by what they are, never by their label (plan 59 Q6).
        let view = SpecProject.View(spectralUnit: display.spectralUnit?.id, fluxUnit: display.fluxUnit?.machine,
                                    selected: selectedID.flatMap { projectSourceIDs[$0] }, redshift: display.redshift,
                                    lineLists: display.lineLists, lineMedium: display.lineMedium)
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
        projectSave = Task { [weak self] in
            try? await Task.sleep(for: Self.projectSaveDelay)
            guard let self, !Task.isCancelled, self.projects.open?.entry == open.entry else { return }
            await self.projects.save(self.projectSnapshot(of: open.project))
        }
    }

    /// Makes a project of what is open, in `place`.
    func createProject(named name: String, in place: SpecProjectPlace) async throws {
        projectSave?.cancel()
        projectSourceIDs = [:]
        projectMissing = []
        try await projects.create(projectSnapshot(of: SpecProject(title: name, created: Date())), in: place)
    }

    /// Opens `entry` in place of what is open: each source found by
    /// `locate` (storage, Research, or this Mac), shown as it was. Answers
    /// the sources this Mac could not open — kept in the project.
    @discardableResult
    func openProject(_ entry: SpecProjectStore.Entry, locate: (SpecProject.Source) async -> URL?) async throws -> [SpecProject.Source] {
        projectSave?.cancel()
        loadingProject = true
        defer { loadingProject = false }
        let project = try await projects.open(entry)
        closeAll()
        var missing: [SpecProject.Source] = []
        for source in project.sources {
            guard let url = await locate(source), let opened = await openItem(url) else { missing.append(source); continue }
            projectSourceIDs[opened.id] = source.id
            if case .spectrum(let spectrum) = opened, spectrum.choices.contains(where: { $0.id == source.choice }) {
                choose(source.choice, of: spectrum.id)
            }
            // What was said of it comes back with it, and who said each (plan 59 M4; 2026-11-12):
            // a fact kept before its author was is the person's.
            if let facts = source.facts {
                setFacts(facts, of: opened.id, authors: SourceFacts.authors(source.authors, from: facts, to: facts, by: .person))
            }
        }
        projectMissing = missing
        var shown = display
        shown.spectralUnit = project.view.spectralUnit.flatMap(SpectralUnit.kept)
        shown.fluxUnit = project.view.fluxUnit.flatMap(FluxUnit.kept)
        shown.redshift = project.view.redshift
        shown.lineLists = project.view.lineLists
        shown.lineMedium = project.view.lineMedium
        display = shown
        selectedID = project.view.selected.flatMap { id in projectSourceIDs.first { $0.value == id }?.key } ?? sources.first?.id
        refreshPlot()
        return missing
    }

    /// Copies the project `name` on this Mac to the person's storage: as
    /// the viewer shows it, when it is the one open.
    func copyProjectToStorage(_ name: String) async throws {
        var shown: SpecProject?
        if let open = projects.open, open.entry == .init(name: name, place: .mac) {
            projectSave?.cancel()
            shown = projectSnapshot(of: open.project)
        }
        try await projects.copyToStorage(name, as: shown)
    }

    /// Closes the project and the spectra it opened.
    func closeProject() {
        projectSave?.cancel()
        projects.close()
        closeAll()
    }

    private func closeAll() {
        for id in sources.map(\.id) + images.map(\.id) + photometry.map(\.id) { close(id) }
        projectSourceIDs = [:]
        projectMissing = []
    }
}
