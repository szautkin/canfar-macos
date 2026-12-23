// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

extension View {
    /// Remote Analysis's sheets and questions (plan 69): Get Ready, the
    /// analysis's code and export, New Project, and the project's and its
    /// files' questions — each named for `ui_presented`.
    func remoteAnalysisSheets(session: SpecProjectSession, tile: RemoteAnalysisModel, problem: Binding<String?>,
                              confirmingCopy: Binding<Bool>, confirmingRemoval: Binding<Bool>) -> some View {
        modifier(RemoteAnalysisSheets(session: session, tile: tile, problem: problem,
                                      confirmingCopy: confirmingCopy, confirmingRemoval: confirmingRemoval))
    }
}

private struct RemoteAnalysisSheets: ViewModifier {
    @Environment(AppState.self) private var appState
    @Bindable var session: SpecProjectSession
    @Bindable var tile: RemoteAnalysisModel
    @Binding var problem: String?
    @Binding var confirmingCopy: Bool
    @Binding var confirmingRemoval: Bool

    func body(content: Content) -> some View {
        content
            .uiPresented("Add to the Project?", .confirmation, item: $session.pendingAdd)
            // The question each button answers is the one shown (`presenting`): the dialog's dismissal clears
            // what is asked before a button's action runs — Add found nothing to add (seen live, 2026-11-13).
            .confirmationDialog(addQuestion, isPresented: Binding(get: { session.pendingAdd != nil }, set: { if !$0 { session.cancelAdd() } }),
                                titleVisibility: .visible, presenting: session.pendingAdd) { pending in
                Button("Add") { Task { await session.confirm(pending) } }
                Button("Cancel", role: .cancel) { session.cancelAdd() }
            } message: { _ in
                Text("The project refers to the file where it is: nothing is moved or copied.")
            }
            .uiPresented("Get Ready for Analyses", .sheet, isPresented: $tile.getReadyPresented)
            .sheet(isPresented: $tile.getReadyPresented) { GetReadySheet { tile.getReadyPresented = false } }
            .uiPresented("Analysis Code", .sheet, isPresented: Binding(get: { appState.analyses.inspector.code != nil },
                                                                        set: { if !$0 { appState.analyses.inspector.code = nil } }))
            .sheet(item: Bindable(appState.analyses.inspector).code) { request in
                AnalysisCodeSheet(request: request) { appState.analyses.inspector.code = nil }
            }
            .uiPresented("Export Result", .sheet, isPresented: Binding(get: { appState.analyses.inspector.exporting != nil },
                                                                        set: { if !$0 { appState.analyses.inspector.exporting = nil } }))
            .sheet(item: Bindable(appState.analyses.inspector).exporting) { run in
                if let descriptor = appState.analyses.runner.catalog[run.analysis] {
                    AnalysisExportView(run: run, descriptor: descriptor) { appState.analyses.inspector.exporting = nil }
                } else {
                    // A run kept from an analysis this version no longer has: a sheet that says so and closes.
                    VStack(spacing: 12) {
                        Text("This version of Verbinal does not have the analysis that made this result, so it cannot be exported.")
                            .multilineTextAlignment(.center)
                        Button("Close") { appState.analyses.inspector.exporting = nil }
                            .keyboardShortcut(.cancelAction)
                    }
                    .padding(24)
                    .frame(width: 320)
                }
            }
            .uiPresented("New Project", .sheet, isPresented: $tile.newProjectPresented)
            .sheet(isPresented: $tile.newProjectPresented) { SpecNewProjectSheet(session: session) { tile.newProjectPresented = false } }
            .uiPresented("Copy the Project to Your CANFAR Storage?", .confirmation, isPresented: $confirmingCopy)
            .confirmationDialog(String(localized: "Copy the Project to Your CANFAR Storage?"), isPresented: $confirmingCopy) {
                Button("Copy") { projectTask { try await session.copyProjectToStorage($0) } }
            } message: {
                Text("It is copied to \(StorageProjectPlace.folder)/\(SpecProjectStore.keptName(session.projects.open?.entry.name ?? ""))/ and opened from there, on any Mac you sign in on. The copy on this Mac stays until you remove it.")
            }
            .uiPresented("Delete the Project?", .confirmation, item: $session.deletionAsked)
            .confirmationDialog(session.deletionAsked.map { String(localized: "Delete the Project “\($0.title)”?") } ?? "",
                                isPresented: Binding(get: { session.deletionAsked != nil }, set: { if !$0 { session.deletionAsked = nil } }),
                                titleVisibility: .visible, presenting: session.deletionAsked) { deletion in
                Button(deletion.runs == 0 ? String(localized: "Delete Project") : String(localized: "Delete Project and Its Runs"), role: .destructive) {
                    Task {
                        do { try await session.deleteProject(deletion.entry) } catch { problem = Problem(error).message }
                    }
                }
            } message: { deletion in
                Text(Self.deletionSaid(deletion))
            }
            .uiPresented("Delete the File?", .confirmation, item: $session.fileDeletionAsked)
            .confirmationDialog(session.fileDeletionAsked.map { String(localized: "Delete \($0.name)?") } ?? "",
                                isPresented: Binding(get: { session.fileDeletionAsked != nil }, set: { if !$0 { session.fileDeletionAsked = nil } }),
                                titleVisibility: .visible, presenting: session.fileDeletionAsked) { deletion in
                switch deletion.owner {
                case .mac:
                    Button("Move to Trash", role: .destructive) {
                        Task {
                            do { try await session.trash(deletion) } catch { problem = Problem(error).message }
                        }
                    }
                case .research(let key):
                    Button("Show in Research") { appState.showResearchRecord(key) }
                case .storage(let path):
                    Button("Show in Storage") { appState.showStorageFolder((path as NSString).deletingLastPathComponent) }
                }
            } message: { deletion in
                Text(Self.fileDeletionSaid(deletion))
            }
            .uiPresented("Remove the Copy on This Mac?", .confirmation, isPresented: $confirmingRemoval)
            .confirmationDialog(String(localized: "Remove the Copy on This Mac?"), isPresented: $confirmingRemoval) {
                Button("Remove", role: .destructive) {
                    // The copy's own name: one named before names were kept as storage takes them differs.
                    projectTask { _ in
                        guard let copy = session.projects.macCopyOfOpen else { return }
                        try await session.projects.removeFromMac(copy.name)
                    }
                }
            } message: {
                Text("The project stays in your CANFAR storage, and opens from there.")
            }
    }

    /// What would be added to the project open, asked (plan 67 4b decision 3).
    private var addQuestion: String {
        guard let pending = session.pendingAdd, let open = session.projects.open else { return "" }
        return String(localized: "Add \(pending.name) to “\(open.project.title)”?")
    }

    /// `work` on the open project's name; what went wrong, said in the bar.
    private func projectTask(_ work: @escaping (String) async throws -> Void) {
        guard let name = session.projects.open?.entry.name else { return }
        problem = nil
        Task {
            do { try await work(name) } catch { problem = Problem(error).message }
        }
    }

    /// What Delete Project… says goes, and what stays: one sentence each way.
    static func deletionSaid(_ deletion: SpecProjectStore.Deletion) -> String {
        if deletion.places.count > 1 {
            return String(localized: "It goes from your CANFAR storage and this Mac, with its runs and their results (\(deletion.runs)). The files it refers to (\(deletion.references)) stay where they are, with their marks. This cannot be undone.")
        }
        if deletion.entry.place == .storage {
            return String(localized: "It goes from your CANFAR storage, with its runs and their results (\(deletion.runs)). The files it refers to (\(deletion.references)) stay where they are, with their marks. This cannot be undone.")
        }
        return String(localized: "It goes from this Mac, with its runs and their results (\(deletion.runs)). The files it refers to (\(deletion.references)) stay where they are, with their marks. This cannot be undone.")
    }

    /// Who deletes a file, and which other projects refer to it (plan 67 D2).
    static func fileDeletionSaid(_ deletion: SpecProjectSession.FileDeletion) -> String {
        let who: String = switch deletion.owner {
        case .mac: String(localized: "Only this Mac has it: it goes to the Trash, and out of this project.")
        case .research: String(localized: "Research keeps it: it is deleted there, by Research's rules — never its last copy without asking.")
        case .storage: String(localized: "It is in your CANFAR storage: it is deleted there, in Storage, which asks first.")
        }
        let others = deletion.otherProjects.isEmpty ? String(localized: "No other project refers to it.")
            : String(localized: "These projects refer to it too, and keep it, shown as not found: \(deletion.otherProjects.joined(separator: ", ")).")
        return who + " " + others
    }
}
