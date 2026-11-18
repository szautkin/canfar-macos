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
    /// What storage answered for each folder Show in Storage would open.
    @State private var found: [String: Found] = [:]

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
        .task(id: currentFolder) {
            // Only an answer is kept: a check cut short — the sheet's task
            // cancelled as it settles — is asked again, never left "could
            // not look" (seen live, 2026-11-12, on a folder that was there).
            guard let folder = currentFolder, found[folder] != .there, found[folder] != .notThere else { return }
            found[folder] = .looking
            let exists = await appState.storageFolderExists(folder)
            guard !Task.isCancelled else {
                found[folder] = nil
                return
            }
            found[folder] = Found(exists)
        }
    }

    /// The folder Show in Storage would open for the page on show.
    private var currentFolder: String? { code.flatMap(storageFolder) }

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
                    if let folder = currentFolder, found[folder] == .notThere {
                        Text(Self.showInStorage(.notThere, recipe: true, signedIn: true).help)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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
                let show = Self.showInStorage(found[folder] ?? .looking, recipe: tab == .recipe, signedIn: !appState.username.isEmpty)
                Button("Show in Storage") {
                    appState.showStorageFolder(folder)
                    close()
                }
                .disabled(!show.active)
                .help(show.help)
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

    /// What storage answered for a folder, as last asked.
    enum Found: Equatable {
        case looking, there, notThere
        /// It could not be asked.
        case unknown

        init(_ exists: Bool?) {
            self = switch exists { case true?: .there; case false?: .notThere; case nil: .unknown }
        }
    }

    /// Show in Storage: active for a folder storage has, or one it could
    /// not be asked about; never for one it does not have — the recipe's
    /// before Verbinal first puts its code there (2026-11-12) — and why.
    static func showInStorage(_ found: Found, recipe: Bool, signedIn: Bool) -> (active: Bool, help: String) {
        guard signedIn else { return (false, String(localized: "Sign in to read your CANFAR storage")) }
        switch found {
        case .looking: return (false, String(localized: "Looking in your storage…"))
        case .there: return (true, String(localized: "Opens this folder in Storage"))
        case .unknown: return (true, String(localized: "Could not look in your storage: it may not be there."))
        case .notThere:
            return (false, recipe
                ? String(localized: "Not in your storage yet: Verbinal puts its analysis code there at the first CANFAR analysis, or with Get Ready for Analyses.")
                : String(localized: "This run's folder is not in your storage."))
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
