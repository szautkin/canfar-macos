// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Settings ▸ AI Compute ▸ Analyses ▸ Verbinal's analysis code (plan 55
/// 2.9.4): which version this Verbinal runs, where it is in the person's
/// storage, whether it is there as deployed, and older versions left by
/// earlier Verbinals — shown in Storage, or removed, the person confirming.
struct AnalysisPackageRows: View {
    @Environment(AppState.self) private var appState
    @State private var survey: Phase<AnalysisDeployer.Survey>
    @State private var removing: [String]?
    /// Versions being removed from storage: nothing else is asked of it meanwhile.
    @State private var isRemoving = false

    /// `survey`: what is known already — idle until the storage is looked in.
    init(survey: Phase<AnalysisDeployer.Survey> = .idle) {
        _survey = State(initialValue: survey)
    }

    var body: some View {
        if let deployer = appState.analyses.canfar.deployer {
            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("Verbinal's analysis code") {
                    Text(verbatim: deployer.version).monospacedDigit()
                }
                Text(verbatim: "~/\(deployer.folder)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                state(deployer)
                HStack {
                    Button("Show in Storage") {
                        // Settings closes, as Settings ▸ Storage's Show in Storage does.
                        appState.appWindows?.leaveSettings()
                        appState.showStorageFolder(deployer.folder)
                    }
                    .disabled(appState.username.isEmpty)
                    .pointable("aiCompute.analyses.code.showInStorage")
                    Button("Show Code…") {
                        // The sheet is Remote Analysis's: the main window shows it.
                        guard let analysis = appState.analyses.runner.catalog.analyses(.canfar).first?.id else { return }
                        appState.appWindows?.showMain()
                        appState.navigateTo(.remoteAnalysis)
                        appState.analyses.inspector.showCode(analysis)
                    }
                    .help("The recipe as it runs, and every file of the package, read-only — in Remote Analysis")
                    .pointable("aiCompute.analyses.code.show", opens: "Analysis Code")
                    if let found = survey.value, found.here != .none {
                        Button("Remove…") { removing = [deployer.version] }
                            .disabled(appState.username.isEmpty || isRemoving)
                            .help("Removes it from your CANFAR storage; the next analysis puts it back")
                            .pointable("aiCompute.analyses.code.remove")
                    }
                    if let found = survey.value, !found.others.isEmpty {
                        Button("Remove Older Versions…") { removing = found.others }
                            .disabled(appState.username.isEmpty || isRemoving)
                            .pointable("aiCompute.analyses.code.removeOlder")
                    }
                    Spacer()
                    Button("Check Again") { check() }
                        .disabled(survey.isWorking || isRemoving || appState.username.isEmpty)
                        .pointable("aiCompute.analyses.code.check")
                }
                .controlSize(.small)
            }
            .task(id: appState.username) { if !appState.username.isEmpty { check() } }
            // What was found is the last account's; a look still out for it is dropped.
            .onChange(of: appState.username) { old, _ in if !old.isEmpty { survey = .idle } }
            .uiPresented("Remove Verbinal's Analysis Code?", .confirmation,
                         isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }))
            .confirmationDialog(String(localized: "Remove Verbinal's Analysis Code?"),
                                isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                                presenting: removing) { versions in
                Button("Remove", role: .destructive) { remove(versions) }
            } message: { versions in
                Text(versions == [deployer.version]
                     ? String(localized: "~/\(deployer.folder) is removed from your CANFAR storage. The next analysis puts it back, in a few seconds.")
                     : String(localized: "\(Self.folders(versions)) are removed from your CANFAR storage. This Verbinal does not use them."))
            }
        }
    }

    @ViewBuilder
    private func state(_ deployer: AnalysisDeployer) -> some View {
        switch survey {
        case .idle where appState.username.isEmpty:
            Label("Sign in to see what is in your CANFAR storage.", systemImage: "person.crop.circle.badge.questionmark")
                .font(.caption).foregroundStyle(.secondary)
        case .idle, .working:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Looking in your storage…").font(.caption)
            }
        case .ready(let found):
            switch found.here {
            case .deployed:
                Label("In your storage, as this Verbinal has it. Each run checks every file against its manifest.",
                      systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            case .different:
                Label("A different copy is there: the next analysis puts this Verbinal's back.", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption).foregroundStyle(.orange)
            case .none:
                Label("Not in your storage yet: the first analysis puts it there.", systemImage: "tray")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !found.others.isEmpty {
                Text(String(localized: "Older versions in your storage: \(found.others.joined(separator: ", "))"))
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .failed(let problem, _):
            InlineErrorLabel(message: problem.message, retry: problem.retry ? { check() } : nil)
        }
    }

    static func folders(_ versions: [String]) -> String {
        versions.map { "~/\(AnalysisPackage.home)/\($0)" }.joined(separator: ", ")
    }

    private func check() {
        guard let deployer = appState.analyses.canfar.deployer else { return }
        let user = appState.username
        let attempt = survey.begin()
        Task {
            let result: Result<AnalysisDeployer.Survey, any Error>
            do { result = .success(try await deployer.survey(user)) } catch { result = .failure(Problem(error)) }
            _ = survey.finish(attempt, with: result)
        }
    }

    private func remove(_ versions: [String]) {
        guard let deployer = appState.analyses.canfar.deployer else { return }
        let user = appState.username
        isRemoving = true
        Task {
            defer { isRemoving = false }
            do {
                for version in versions { try await deployer.remove(user, version: version) }
            } catch {
                if appState.username == user { survey.fail(Problem(error)) }
                return
            }
            if appState.username == user { check() }
        }
    }
}
