// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct WorkflowsView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedID: String?
    /// What the editor opens with; its typing is its own.
    @State private var editorText = ""
    /// `nil` while browsing; set while creating or editing markdown.
    @State private var editorMode: EditorMode?
    @State private var workflowPendingDelete: WorkflowInfo?
    /// Why the last change to a workflow could not be made.
    @State private var failure: String?

    private enum EditorMode: Hashable {
        case creating
        case editing(id: String)
    }

    private var store: WorkflowStore { appState.workflowStore }
    private var selected: WorkflowInfo? { selectedID.flatMap(store.get) }

    var body: some View {
        // Touch changeID so check-off / save / delete refresh the split view.
        let _ = store.changeID
        // A split of its own, as every screen has, with its actions in its
        // own bar: a NavigationSplitView brought the window a native toolbar
        // over Verbinal's, which this macOS lays over the screen — the
        // workflow's title blurred under it, the sidebar's heading cut.
        HSplitView { panes }
        // Deleted elsewhere — an assistant, the sync — and no longer selected.
        .onChange(of: store.changeID) {
            if let id = selectedID, store.get(id) == nil { selectedID = nil }
        }
        .uiPresented("Workflow Error", .alert, item: $failure)
        .alert(String(localized: "Couldn't change the workflow"),
               isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: failure ?? "")
        }
        .uiPresented("Delete the Workflow?", .confirmation, item: $workflowPendingDelete)
        .confirmationDialog(
            String(localized: "Wf_DeleteConfirmTitle"),
            isPresented: Binding(
                get: { workflowPendingDelete != nil },
                set: { if !$0 { workflowPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(String(localized: "Wf_Delete"), role: .destructive) {
                guard let item = workflowPendingDelete else { return }
                attempt {
                    try store.delete(item.id)
                    if selectedID == item.id { selectedID = nil }
                }
                workflowPendingDelete = nil
            }
            Button(String(localized: "Wf_Cancel"), role: .cancel) {
                workflowPendingDelete = nil
            }
        } message: {
            if let item = workflowPendingDelete {
                Text(
                    String(
                        format: String(localized: "Wf_DeleteConfirmMessage"),
                        item.document.title
                    )
                )
            }
        }
    }

    @ViewBuilder
    private var panes: some View {
        VStack(spacing: 0) {
            actionBar
            Divider()
            workflowList
        }
        .frame(minWidth: 200, idealWidth: 240, maxWidth: 340)
        Group {
            if let editorMode {
                WorkflowEditor(creating: editorMode == .creating, initialText: editorText,
                               save: { save($0, mode: editorMode) },
                               cancel: { self.editorMode = nil })
                    .id(editorMode)
            } else if let item = selected {
                workflowDetail(item)
            } else {
                emptyOverview
            }
        }
        .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
    }

    /// New Workflow and Clear Selection, in the screen's own bar above its list.
    private var actionBar: some View {
        HStack(spacing: 10) {
            Text(String(localized: "Wf_PageTitle"))
                .font(.headline)
            Spacer()
            Button {
                startCreating()
            } label: {
                Label(String(localized: "Wf_New"), systemImage: "plus")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Wf_New"))
            .pointable("workflows.new")
            // It would replace what is being written.
            .disabled(editorMode != nil)
            Button {
                selectedID = nil
            } label: {
                Label(String(localized: "Wf_ClearSelection"), systemImage: "sidebar.squares.left")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Wf_ClearSelection"))
            .disabled(selectedID == nil || editorMode != nil)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    private var workflowList: some View {
        // While editing, the list keeps the workflow the editor is on.
        List(selection: editorMode == nil ? $selectedID : .constant(selectedID)) {
                // Each section's header, tagged: its title as the person reads it (plan 95 U4).
                Section {
                    ForEach(store.listBuiltIn()) { item in
                        Text(verbatim: item.shownTitle).tag(item.id)
                    }
                } header: {
                    Text(String(localized: "Wf_TemplatesHeader"))
                        .pointable("workflows.templates")
                }
                Section {
                    ForEach(store.listLocal()) { item in
                        HStack(spacing: 5) {
                            if let attribution = item.agentAttribution {
                                AgentAttributionBadge(attribution: attribution)
                            }
                            Text("\(item.document.title) (\(item.document.doneCount)/\(item.document.steps.count))")
                        }
                        .tag(item.id)
                    }
                } header: {
                    Text(String(localized: "Wf_MyWorkflowsHeader"))
                        .pointable("workflows.mine")
                }
        }
        .listStyle(.sidebar)
    }

    private var emptyOverview: some View {
        ContentUnavailableView {
            Label(String(localized: "Wf_EmptyState"), systemImage: "checklist")
        } description: {
            Text(String(localized: "Wf_EmptyStateDescription"))
        } actions: {
            Button {
                startCreating()
            } label: {
                Label(String(localized: "Wf_New"), systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
    }

    /// Opens the create editor from overview intent: clear list selection so
    /// Cancel returns to the empty workarea, not a previously selected detail.
    private func startCreating() {
        selectedID = nil
        editorText = WorkflowFormat.skeleton(String(localized: "Wf_NewWorkflowTitle"))
        editorMode = .creating
    }

    /// Saves what was written; the editor stays up, with its text, when it
    /// cannot.
    private func save(_ text: String, mode: EditorMode) {
        attempt {
            switch mode {
            case .creating:
                selectedID = try store.saveNew(name: WorkflowFormat.parse(text).title, text: text)
            case .editing(let id):
                try store.updateText(id, text: text)
                selectedID = id
            }
            editorMode = nil
        }
    }

    /// Makes a change, and says why when it could not be made.
    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func workflowDetail(_ item: WorkflowInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Text(verbatim: item.shownTitle).font(.title.bold())
                    if let attribution = item.agentAttribution {
                        AgentAttributionBadge(attribution: attribution)
                    }
                    Spacer(minLength: 8)
                    Button {
                        selectedID = nil
                    } label: {
                        Text(String(localized: "Wf_ClearSelection"))
                    }
                    .help(String(localized: "Wf_ClearSelection"))
                    if item.source == .local {
                        Button(String(localized: "Wf_Edit")) {
                            editorText = item.rawText
                            editorMode = .editing(id: item.id)
                        }
                        Button(String(localized: "Wf_Delete"), role: .destructive) {
                            workflowPendingDelete = item
                        }
                    }
                }
                if !item.document.description.isEmpty {
                    Text(verbatim: item.shownDescription).foregroundStyle(.secondary)
                }
                ProgressView(
                    value: Double(item.document.doneCount),
                    total: Double(max(1, item.document.steps.count))
                )
                let addons = Set(appState.installedAddons.map(\.manifest.addonID))
                ForEach(item.document.steps) { step in
                    if item.source == .local {
                        Button {
                            attempt { try store.setStepDone(item.id, index: step.index, done: !step.done) }
                        } label: {
                            stepCard(step, tools: step.toolsHere(installed: addons))
                        }
                        .buttonStyle(.plain)
                    } else {
                        // A template keeps no progress: nothing to press.
                        stepCard(step, tools: step.toolsHere(installed: addons))
                    }
                }
                if item.source == .builtIn {
                    Button(String(localized: "Wf_Use")) {
                        attempt { selectedID = try store.useWorkflow(item.id) }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
        }
    }

    /// One step: its mark, its words, and the tools it names that are here.
    private func stepCard(_ step: WorkflowStep, tools: [String]) -> some View {
        HStack(alignment: .top) {
            Image(systemName: step.done ? "checkmark.circle.fill" : "circle")
            VStack(alignment: .leading) {
                Text(step.title).strikethrough(step.done)
                if !step.body.isEmpty {
                    Text(step.body)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if let note = step.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if !tools.isEmpty {
                    Text(tools.joined(separator: ", "))
                        .font(.caption.monospaced())
                        .foregroundStyle(.tint)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }
}

/// The markdown editor. It holds what is typed, so a keystroke draws this
/// and not the list beside it.
private struct WorkflowEditor: View {
    let creating: Bool
    let save: (String) -> Void
    let cancel: () -> Void
    @State private var text: String

    init(creating: Bool, initialText: String, save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        self.creating = creating
        self.save = save
        self.cancel = cancel
        _text = State(initialValue: initialText)
    }

    /// Advisory parse issues (localized; not hard-blocks).
    private var warnings: [String] {
        let doc = WorkflowFormat.parse(text)
        var messages: [String] = []
        if !doc.hasTitle {
            messages.append(String(localized: "Wf_Warn_NoTitle"))
        }
        if doc.steps.isEmpty {
            messages.append(String(localized: "Wf_Warn_NoSteps"))
        }
        return messages
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(
                    creating
                        ? String(localized: "Wf_EditorCreatingTitle")
                        : String(localized: "Wf_EditorEditingTitle")
                )
                .font(.headline)

                Text(String(localized: "Wf_FormatHint_Intro"))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 2) {
                    formatHintRow(String(localized: "Wf_FormatHint_Title"))
                    formatHintRow(String(localized: "Wf_FormatHint_Description"))
                    formatHintRow(String(localized: "Wf_FormatHint_Steps"))
                    formatHintRow(String(localized: "Wf_FormatHint_Attachments"))
                }
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))

                let warnings = warnings
                if !warnings.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(warnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }

            TextEditor(text: $text)
                .textEditorName(String(localized: "Workflow text"))
                .fontDesign(.monospaced)
            HStack {
                Button(String(localized: "Wf_Save")) {
                    save(text)
                }
                .keyboardShortcut(.defaultAction)
                Button(String(localized: "Wf_Cancel")) {
                    cancel()
                }
            }
        }
        .padding()
    }

    private func formatHintRow(_ text: String) -> some View {
        Text("• \(text)")
    }
}
