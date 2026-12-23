// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// The open project's runs, newest first (plan 55 2.6, 2.9.3c): one picked
/// shows its result; each has its actions in sight, behind its ⋯ — its
/// result, its code, its values copied, Export…, its folder, Delete Run…;
/// Export All Runs… writes them side by side. With no project, where runs
/// would be kept, and the way to one.
struct AnalysisRunsSection: View {
    @Environment(AppState.self) private var appState
    let model: AnalysisInspectorModel
    @State private var deleting: AnalysisRunRemoval?
    @State private var exportingAll = false
    @State private var problem: String?

    var body: some View {
        let projects = appState.projectSession.projects
        // Once a pass, not once a row.
        let sources = Self.openSources(in: appState.analysisWorkspace)
        return VStack(alignment: .leading, spacing: 6) {
            if let open = projects.open {
                HStack {
                    Text(String(localized: "Runs in “\(open.entry.name)”")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if open.project.runs.contains(where: { $0.failure == nil }) {
                        Button("Export All Runs…") { exportingAll = true }
                            .controlSize(.small)
                            .help("Every finished run of an analysis side by side, one row each: to compare lines or epochs")
                            .pointable("analysis.runs.exportAll", opens: "Export All Runs")
                    }
                }
                if open.project.runs.isEmpty {
                    Text("None yet. Each run is kept here, its record in runs/<id>/run.json.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(open.project.runs.reversed()) { entry in row(entry, sources) }
                }
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Runs are kept in a project: create or open one to run an analysis.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("New Project…") { appState.remoteAnalysis.newProjectPresented = true }
                    .controlSize(.small)
                    .opens("New Project")
            }
        }
        .uiPresented("Delete the Run?", .confirmation, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }))
        .confirmationDialog(String(localized: "Delete the Run?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { removal in
            Button("Delete", role: .destructive) { delete(removal) }
        } message: { removal in
            Text(removal.place == "storage"
                 ? String(localized: "The run \(removal.run) is taken off the list, and these are removed from your CANFAR storage: \(removal.said). This cannot be undone.")
                 : String(localized: "The run \(removal.run) is taken off the list, and these are removed from this Mac: \(removal.said). This cannot be undone."))
        }
        .uiPresented("Export All Runs", .sheet, isPresented: $exportingAll)
        .sheet(isPresented: $exportingAll) { AnalysisRunsExportView { exportingAll = false } }
    }

    /// The robot beside an assistant's run: it is the run's author, even when
    /// it follows the person's guides (the person, 2026-11-12).
    @ViewBuilder
    static func author(_ entry: SpecProject.Run) -> some View {
        if entry.by == .assistant {
            Image.agentRobot
                .foregroundStyle(.tint)
                .help(Text("Run by an assistant"))
                .accessibilityLabel(Text("Run by an assistant"))
        }
    }

    @ViewBuilder
    private func row(_ entry: SpecProject.Run, _ sources: [AppState.OpenSource]) -> some View {
        if entry.failure != nil { failedRow(entry, sources) } else { finishedRow(entry, sources) }
    }

    private var catalog: AnalysisCatalog { appState.analyses.runner.catalog }

    /// A run that gave no result, marked, its request a press away from the
    /// form (plan 59 2.6, U7).
    private func failedRow(_ entry: SpecProject.Run, _ sources: [AppState.OpenSource]) -> some View {
        HStack(spacing: 6) {
            Button {
                problem = Self.loaded(AnalysisRunLoading.load(entry, into: appState))
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Label(catalog[entry.analysis].map { Analyses.said($0.title) } ?? entry.analysis,
                              systemImage: "exclamationmark.octagon")
                            .foregroundStyle(.orange)
                        Self.author(entry)
                        Spacer()
                        Text(entry.finishedAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    Text(Self.told(entry, among: sources, catalog: catalog)).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ChoiceRowStyle(chosen: false))
            .help("It failed: press to put its request in the form, to change and run again")
            .pointableItem(entry.id, whole: true) { problem = Self.loaded(AnalysisRunLoading.load(entry, into: appState)) }
            Menu {
                Button("Change and Run Again") { problem = Self.loaded(AnalysisRunLoading.load(entry, into: appState)) }
                Divider()
                Button("Remove from the List") { Task { await appState.projectSession.projects.forget(run: entry.id) } }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .iconMenu()
            .accessibilityLabel(Text("Actions of this run"))
            .pointable("analysis.runs.actions.\(entry.id)")
        }
    }

    /// What loading said, for the list: the sources it could not put back.
    static func loaded(_ loaded: AnalysisRunLoading.Loaded?) -> String? { loaded?.message }

    private func finishedRow(_ entry: SpecProject.Run, _ sources: [AppState.OpenSource]) -> some View {
        let projects = appState.projectSession.projects
        return HStack(spacing: 6) {
            Button {
                withRun(entry) { model.show($0) }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(catalog[entry.analysis].map { Analyses.said($0.title) } ?? entry.analysis)
                            .fontWeight(model.shown?.id == entry.id ? .semibold : .regular)
                        Self.author(entry)
                        Spacer()
                        Text(entry.finishedAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    // What tells it from the others: its sources and one value (plan 59 2.9, U9).
                    let told = Self.told(entry, among: sources, catalog: catalog)
                    if !told.isEmpty {
                        Text(told).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(ChoiceRowStyle(chosen: model.shown?.id == entry.id))
            .accessibilityAddTraits(model.shown?.id == entry.id ? .isSelected : [])
            .pointableItem(entry.id, whole: true) { withRun(entry) { model.show($0) } }
            Menu {
                Button("Show Result") { withRun(entry) { model.show($0) } }
                if catalog[entry.analysis]?.engine.kind == .canfar {
                    Button("Show Code") { withRun(entry) { model.showCode($0.analysis, run: $0, at: .python) } }
                }
                Button("Copy Values") { withRun(entry) { appState.copyValues(of: $0) } }
                Button("Export…") { withRun(entry) { model.exporting = $0 } }
                Button(projects.open?.entry.place == .storage ? LocalizedStringKey("Show in Storage") : LocalizedStringKey("Show in Finder")) {
                    withRun(entry) { appState.show(of: $0) }
                }
                Divider()
                Button("Delete Run…", role: .destructive) {
                    Task {
                        do { deleting = try await appState.removal(ofRun: entry.id) } catch { problem = Problem(error).message }
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .iconMenu()
            .help("This run: its result, its code, its values, Export…, its folder, Delete Run…")
            .accessibilityLabel(Text("Actions of this run"))
            .pointable("analysis.runs.actions.\(entry.id)")
        }
    }

    /// A run as its row tells it: "Betelgeuse · 2012-09-26 — Centre 656.32512 ± 0.00002 nm",
    /// its sources by their open titles, else their files; a run kept before
    /// plan 59 by its sources alone.
    @MainActor
    static func told(_ entry: SpecProject.Run, in viewer: SpecViewerModel) -> String {
        told(entry, among: openSources(in: viewer))
    }

    @MainActor
    private static func openSources(in viewer: SpecViewerModel) -> [AppState.OpenSource] {
        AnalysisDescriptor.DataKind.allCases.flatMap { AppState.openSources(of: $0, in: viewer) }
    }

    @MainActor
    private static func told(_ entry: SpecProject.Run, among open: [AppState.OpenSource],
                             catalog: AnalysisCatalog = .standard) -> String {
        let names = entry.sources.enumerated().map { index, identity in
            open.first { $0.identity == identity }?.said ?? entry.names?[safe: index] ?? (identity as NSString).lastPathComponent
        }
        var told = names.joined(separator: "; ")
        if let failure = entry.failure {
            return told + " — " + String(localized: "failed: \(failure.text)")
        }
        if let telling = entry.telling, let descriptor = catalog[entry.analysis],
           let output = descriptor.tellingOutput {
            let unit = MeasuredText.unit(telling.measured.unit)
            told += " — \(Analyses.said(output.title)) \(MeasuredText.said(telling.measured.value, sigma: telling.measured.sigma, redshift: output.kind == .value(.redshift)))"
                + (unit.isEmpty ? "" : " \(unit)")
        }
        return told
    }

    private func withRun(_ entry: SpecProject.Run, _ act: @escaping @MainActor (AnalysisRun) -> Void) {
        Task {
            if let run = await appState.projectSession.projects.run(id: entry.id) {
                act(run)
            } else {
                problem = String(localized: "The run \(entry.id) could not be read from its project")
            }
        }
    }

    private func delete(_ removal: AnalysisRunRemoval) {
        Task {
            do {
                try await appState.deleteAnalysisRun(removal.run)
                problem = nil
            } catch {
                problem = Problem(error).message
            }
        }
    }
}

/// Export All Runs (plan 55 2.9.3c): every run of one analysis in the open
/// project, one row each — its band, the values it ran with, each value
/// with its σ and unit — as ECSV or CSV, previewed; into the project or
/// onto this Mac.
struct AnalysisRunsExportView: View {
    @Environment(AppState.self) private var appState
    let close: () -> Void
    @State private var analysis = ""
    @AppStorage("analysisRunsExport.format") private var formatRaw = "ecsv"
    @State private var destination = AnalysisExportRequest.Destination.project
    @State private var runs: [AnalysisRun] = []
    @State private var message: String?
    @State private var saving = false

    private var analyses: [String] {
        var seen: [String] = []
        for entry in appState.projectSession.projects.open?.project.runs ?? []
        where entry.failure == nil && !seen.contains(entry.analysis) {
            seen.append(entry.analysis)
        }
        return seen
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Export All Runs").font(.title2.bold())
                Spacer()
                Button("Done", action: close)
            }
            if analyses.count > 1 {
                Picker("Analysis", selection: $analysis) {
                    ForEach(analyses, id: \.self) { id in
                        Text(appState.analyses.runner.catalog[id].map { Analyses.said($0.title) } ?? id).tag(id)
                    }
                }
                .pointable("analysisRunsExport.analysis")
            }
            Picker("Format", selection: $formatRaw) {
                Text("ECSV — astropy reads it").tag("ecsv")
                Text("CSV").tag("csv")
            }
            .pointable("analysisRunsExport.format")
            Picker("Save to", selection: $destination) {
                Text(appState.projectSession.projects.open?.entry.place == .storage
                     ? String(localized: "The project, in your CANFAR storage (products)") : String(localized: "The project, on this Mac (products)"))
                    .tag(AnalysisExportRequest.Destination.project)
                Text("Downloads, on this Mac").tag(AnalysisExportRequest.Destination.mac)
            }
            .pointable("analysisRunsExport.destination")
            Text(String(localized: "\(runs.count) runs, one row each")).font(.caption).foregroundStyle(.secondary)
            ScrollView([.vertical, .horizontal]) {
                Text(preview.isEmpty ? " " : preview)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 220)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            HStack {
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(runs.isEmpty || saving)
                    .pointable("analysisRunsExport.save")
                Spacer()
            }
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 600)
        .task(id: analysis) {
            let found = await appState.analysisRuns(of: analysis)
            if !Task.isCancelled { runs = found }
        }
        .onAppear { if analysis.isEmpty { analysis = analyses.first ?? "" } }
    }

    /// The first lines of the table, in the format chosen.
    private var preview: String {
        guard let descriptor = appState.analyses.runner.catalog[analysis], !runs.isEmpty else { return "" }
        let text = AnalysisResultTable.runs(runs, descriptor, format: AnalysisResultTable.Format(rawValue: formatRaw) ?? .ecsv)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.prefix(30).joined(separator: "\n") + (lines.count > 31 ? "\n…" : "")
    }

    private func save() {
        guard let place = appState.projectSession.projects.open?.entry.place else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let at = try await appState.exportAnalysisTable(.init(analysis: analysis, format: formatRaw, to: destination,
                                                                      place: destination == .mac ? "mac" : place.rawValue))
                message = String(localized: "Saved, at \(at)")
            } catch {
                message = Problem(error).message
            }
        }
    }
}
