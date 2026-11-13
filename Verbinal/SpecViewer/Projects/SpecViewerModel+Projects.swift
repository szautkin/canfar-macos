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

    /// What the open project keeps of the viewer now: its sources — those
    /// this Mac could not open too — and how they are shown.
    func projectSnapshot(name: String, created: Date) -> SpecProject {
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
        return SpecProject(name: name, created: created, sources: kept, view: view, runs: projects.open?.project.runs ?? [])
    }

    /// The open project is saved once the edits settle — not on every
    /// zoom: what it keeps did not change, and the store writes nothing.
    func projectMayHaveChanged() {
        guard !loadingProject, let open = projects.open else { return }
        projectSave?.cancel()
        projectSave = Task { [weak self] in
            try? await Task.sleep(for: Self.projectSaveDelay)
            guard let self, !Task.isCancelled, self.projects.open?.entry == open.entry else { return }
            await self.projects.save(self.projectSnapshot(name: open.project.name, created: open.project.created))
        }
    }

    /// Makes a project of what is open, in `place`.
    func createProject(named name: String, in place: SpecProjectPlace) async throws {
        projectSave?.cancel()
        projectSourceIDs = [:]
        projectMissing = []
        try await projects.create(projectSnapshot(name: name, created: Date()), in: place)
    }

    /// The project a run on CANFAR is kept in when none is open (plan 55
    /// D18): one named after the spectrum's target, made of what is open —
    /// in storage when it can be reached, else on this Mac — and opened, so
    /// the runs after it go there too. Nil when a project is open. A name
    /// already taken gets a number: an existing project is never written
    /// over, nor opened under the person's spectra. While the account has
    /// not said whether it has storage, it waits for that a little first.
    func projectForRun(of source: SpecSource?) async throws -> SpecProjectStore.Entry? {
        guard projects.open == nil else { return nil }
        await projects.storageAnswer()
        await projects.refresh()
        let place = projects.defaultPlace
        // Taken in either place: a name like another's would read as its copy.
        let taken = projects.entries.map { SpecProjectStore.keptName($0.name) }
        try await createProject(named: Self.runProjectName(source?.title ?? "", taken: taken), in: place)
        return projects.open?.entry
    }

    /// A project's name from a spectrum's target — its file's name without
    /// extensions when it names none — as storage takes it ("NGC 6720
    /// North" is "NGC_6720_North"), free among `taken`.
    nonisolated static func runProjectName(_ title: String, taken: [String]) -> String {
        var name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [".gz", ".fz", ".fits", ".fit", ".fts", ".csv", ".ecsv", ".txt", ".dat"] where name.lowercased().hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        name = SpecProjectStore.keptName(name)
        if name.isEmpty { name = SpecProjectStore.keptName(String(localized: "Spectrum")) }
        let lowered = Set(taken.map { $0.lowercased() })
        guard lowered.contains(name.lowercased()) else { return name }
        var number = 2
        while lowered.contains("\(name)_\(number)".lowercased()) { number += 1 }
        return "\(name)_\(number)"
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
            shown = projectSnapshot(name: open.project.name, created: open.project.created)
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
