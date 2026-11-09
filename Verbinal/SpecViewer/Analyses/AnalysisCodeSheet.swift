// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// What Show Code asks for: an analysis, and the run shown with it.
struct AnalysisCodeRequest: Identifiable, Equatable {
    let analysis: String
    let run: AnalysisRun?
    let tab: AnalysisCodeSheet.Tab
    var id: String { "\(analysis)/\(run?.id ?? "")" }
}

/// Show Code (plan 55 2.9.2): an analysis's recipe as it runs, read-only;
/// a run's record and what started it; the run as Python, to copy or to
/// put in Remote Compute's editor (D20). Verbinal's recipe itself is never
/// edited (D19): the Python is the person's own copy.
struct AnalysisCodeSheet: View {
    @Environment(AppState.self) private var appState
    let request: AnalysisCodeRequest
    let close: () -> Void
    @State private var code: AnalysisCode?
    @State private var tab: Tab = .recipe
    @State private var file = ""
    @State private var copied = false

    enum Tab: String, CaseIterable, Identifiable {
        case recipe, run, python
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .recipe: "Recipe"
            case .run: "This Run"
            case .python: "As Python"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let code {
                header(code)
                Picker("Show", selection: $tab) {
                    ForEach(Tab.allCases) { tab in
                        Text(tab.title).tag(tab).disabled(tab != .recipe && code.run == nil)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .pointable("analysisCode.tab")
                page(code)
                footer(code)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(18)
        .frame(minWidth: 640, idealWidth: 760, minHeight: 520, idealHeight: 640)
        .task(id: request) {
            code = await appState.analysisCode(request.analysis, run: request.run)
            tab = code?.run == nil ? .recipe : request.tab
            file = code?.recipe?.path ?? ""
        }
    }

    private func header(_ code: AnalysisCode) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(String(localized: "Code of “\(Analyses.said(code.title))”")).font(.title3.weight(.semibold))
            Text(String(localized: "Verbinal's recipe \(code.version), in its package \(code.package). Read-only: each run checks every file against the package's manifest, and deploys it again if one was changed."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func page(_ code: AnalysisCode) -> some View {
        switch (tab, code.run) {
        case (.run, let run?):
            VStack(alignment: .leading, spacing: 8) {
                Text(run.recordAt).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                if !run.environment.isEmpty {
                    Text(String(localized: "Ran with \(Self.environment(run.environment))"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Text("Started on your compute session by").font(.caption.weight(.semibold))
                CodeText(text: run.started).frame(height: 80)
                Text("Its record, run.json").font(.caption.weight(.semibold))
                CodeText(text: run.record)
            }
        case (.python, let run?):
            VStack(alignment: .leading, spacing: 8) {
                Text("The recipe's function on this run's spectrum, with its values and its seed: it gives the run's numbers. It is your copy to change; Verbinal's recipe stays as it is.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                CodeText(text: run.python ?? "")
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("File", selection: $file) {
                        ForEach(code.files) { Text(verbatim: $0.path).tag($0.path) }
                    }
                    .frame(maxWidth: 420)
                    .pointable("analysisCode.file")
                    Spacer()
                }
                if let shown = code.files.first(where: { $0.path == file }) {
                    Text(verbatim: "~/\(code.packageFolder)/\(shown.path) · SHA-256 \(shown.sha256.prefix(12))…")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    CodeText(text: shown.text)
                }
                if code.run == nil {
                    Text("Run it, and This Run and As Python show the run's request and its code.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func footer(_ code: AnalysisCode) -> some View {
        HStack(spacing: 10) {
            Button(copied ? "Copied" : "Copy") {
                copied = PlatformClipboard.copy(shownText(code))
            }
            .disabled(shownText(code).isEmpty)
            .pointable("analysisCode.copy")
            if let folder = storageFolder(code) {
                Button("Show in Storage") {
                    appState.showStorageFolder(folder)
                    close()
                }
                .disabled(appState.username.isEmpty)
                .pointable("analysisCode.showInStorage")
            }
            if tab == .python, let python = code.run?.python {
                Button("Open in Remote Compute") {
                    appState.remoteComputeModel.setSnippet(code: python, language: "python",
                                                           timeoutSeconds: RunCodeContract.defaultTimeoutSeconds)
                    appState.navigateTo(.remoteCompute)
                    close()
                }
                .disabled(appState.username.isEmpty)
                .help("Puts it in Remote Compute's Run code box, without running it")
                .pointable("analysisCode.openInRemoteCompute")
            }
            Spacer()
            Button("Done", action: close).keyboardShortcut(.defaultAction)
        }
        .onChange(of: tab) { _, _ in copied = false }
        .onChange(of: file) { _, _ in copied = false }
    }

    /// The text on the page now: what Copy copies.
    private func shownText(_ code: AnalysisCode) -> String {
        switch tab {
        case .recipe: code.files.first { $0.path == file }?.text ?? ""
        case .run: code.run?.record ?? ""
        case .python: code.run?.python ?? ""
        }
    }

    /// The folder Show in Storage opens: the recipe's, or the run's.
    private func storageFolder(_ code: AnalysisCode) -> String? {
        switch tab {
        case .recipe: "\(code.packageFolder)/\((file as NSString).deletingLastPathComponent)"
        case .run, .python: code.run?.folder
        }
    }

    /// "Python 3.11.15, numpy 2.4.6, …", Python first.
    static func environment(_ versions: [String: String]) -> String {
        let python = versions["python"].map { ["Python \($0)"] } ?? []
        return (python + versions.filter { $0.key != "python" }.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" })
            .joined(separator: ", ")
    }
}

/// Code, as it is: monospaced, selectable, scrolled both ways.
private struct CodeText: View {
    let text: String

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(verbatim: text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize()
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityLabel(Text("Code"))
    }
}
