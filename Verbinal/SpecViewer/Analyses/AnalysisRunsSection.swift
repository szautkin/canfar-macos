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
        let projects = appState.specViewer.projects
        VStack(alignment: .leading, spacing: 6) {
            if let open = projects.open {
                HStack {
                    Text(String(localized: "Runs in “\(open.entry.name)”")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if !open.project.runs.isEmpty {
                        Button("Export All Runs…") { exportingAll = true }
                            .controlSize(.small)
                            .help("Every run of an analysis side by side, one row each: to compare lines or epochs")
                            .pointable("spec.analyses.runs.exportAll", opens: "Export All Runs")
                    }
                }
                if open.project.runs.isEmpty {
                    Text("None yet. Each run is kept here, its record in runs/<id>/run.json.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(open.project.runs.reversed()) { entry in row(entry) }
                }
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Runs are kept in a project. With none open, a run on CANFAR makes one, named after the spectrum's target.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("New Project…") { appState.specViewer.newProjectPresented = true }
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

    private func row(_ entry: SpecProject.Run) -> some View {
        let projects = appState.specViewer.projects
        return HStack(spacing: 6) {
            Button {
                Task { if let run = await projects.run(id: entry.id) { model.show(run) } }
            } label: {
                HStack {
                    Text(AnalysisCatalog.standard[entry.analysis].map { Analyses.said($0.title) } ?? entry.analysis)
                    Spacer()
                    Text(entry.finishedAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                }
                .font(.callout)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(model.shown?.id == entry.id ? .isSelected : [])
            .pointableItem(entry.id, whole: true) {
                Task { if let run = await projects.run(id: entry.id) { model.show(run) } }
            }
            Menu {
                Button("Show Result") { withRun(entry) { model.show($0) } }
                Button("Show Code") { withRun(entry) { model.showCode($0.analysis, run: $0, at: .python) } }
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
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("This run: its result, its code, its values, Export…, its folder, Delete Run…")
            .accessibilityLabel(Text("Actions of this run"))
            .pointable("spec.analyses.runs.actions.\(entry.id)")
        }
    }

    private func withRun(_ entry: SpecProject.Run, _ act: @escaping @MainActor (AnalysisRun) -> Void) {
        Task {
            if let run = await appState.specViewer.projects.run(id: entry.id) {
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
    @State private var preview = ""
    @State private var count = 0
    @State private var message: String?
    @State private var saving = false

    private var analyses: [String] {
        var seen: [String] = []
        for entry in appState.specViewer.projects.open?.project.runs ?? [] where !seen.contains(entry.analysis) {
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
                        Text(AnalysisCatalog.standard[id].map { Analyses.said($0.title) } ?? id).tag(id)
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
                Text(appState.specViewer.projects.open?.entry.place == .storage
                     ? String(localized: "The project, in your CANFAR storage (products)") : String(localized: "The project, on this Mac (products)"))
                    .tag(AnalysisExportRequest.Destination.project)
                Text("Downloads, on this Mac").tag(AnalysisExportRequest.Destination.mac)
            }
            .pointable("analysisRunsExport.destination")
            Text(String(localized: "\(count) runs, one row each")).font(.caption).foregroundStyle(.secondary)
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
                    .disabled(count == 0 || saving)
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
        .task(id: "\(analysis)/\(formatRaw)") { await refresh() }
        .onAppear { if analysis.isEmpty { analysis = analyses.first ?? "" } }
    }

    private func refresh() async {
        guard let descriptor = appState.analyses.runner.catalog[analysis] else { return }
        let runs = await appState.analysisRuns(of: analysis)
        count = runs.count
        let text = AnalysisResultTable.runs(runs, descriptor, format: AnalysisResultTable.Format(rawValue: formatRaw) ?? .ecsv)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        preview = lines.prefix(30).joined(separator: "\n") + (lines.count > 31 ? "\n…" : "")
    }

    private func save() {
        guard let place = appState.specViewer.projects.open?.entry.place else { return }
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
