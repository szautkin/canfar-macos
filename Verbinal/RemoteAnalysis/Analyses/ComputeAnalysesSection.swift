// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Settings ▸ AI Compute ▸ Analyses (plan 55 2.4): whether the image chosen
/// is ready for the CANFAR analyses — verified when, or what it
/// lacks — each package as the check found it, and Verify Now. Never a
/// silent pass: "not checked yet" until a check says otherwise.
struct ComputeAnalysesSection: View {
    @Environment(AppState.self) private var appState
    @State private var verifying: Phase<ComputeEnvReport> = .idle
    @State private var showsPackages = false

    var body: some View {
        let analyses = appState.analyses
        let config = appState.remoteCompute.current
        let manifest = analyses.canfar.deployer?.manifestHash
        let image = appState.analysisImageNow
        let state = analyses.environment.state(of: image, manifest: manifest)
        Section {
            if !appState.analysisImageKnown {
                Self.lookingAtSession
            } else {
                if config.isConfigured, image != config.image {
                    Text(Self.aboutNow(image)).font(.caption).foregroundStyle(.secondary)
                }
                summary(state, signedIn: !appState.username.isEmpty, configured: config.isConfigured)
            }
            if let report = Self.report(of: state) {
                DisclosureGroup(isExpanded: $showsPackages) {
                    ForEach(report.requirements, id: \.name) { requirement in
                        packageRow(requirement)
                    }
                    Text(String(localized: "Known answers: \(report.knownAnswersPassed) of \(report.knownAnswers.count) right"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } label: {
                    Text("Packages")
                }
                .pointable("aiCompute.analyses.packages")
            }
            AnalysisPackageRows()
            HStack {
                if let problem = verifying.problem {
                    InlineErrorLabel(message: problem.message, retry: problem.retry ? { verify() } : nil)
                }
                Spacer()
                Button("Get Ready for Analyses…") {
                    // The sheet is Remote Analysis's: the main window shows it.
                    appState.appWindows?.showMain()
                    appState.navigateTo(.remoteAnalysis)
                    appState.remoteAnalysis.getReadyPresented = true
                }
                .disabled(appState.username.isEmpty)
                .help("Images suggested for the analyses, what each lacks, and one button to get ready — in Remote Analysis")
                .pointable("aiCompute.analyses.getReady", opens: "Get Ready for Analyses")
                Button("Verify Now") { verify() }
                    .disabled(verifying.isWorking || state == .checking || !config.isConfigured || appState.username.isEmpty)
                    .help("Checks the image's packages on your compute session and computes a known answer with each. Starts the session when it is stopped (about 1–2 min).")
                    .pointable("aiCompute.analyses.verify")
            }
        } header: {
            Text("Analyses")
        } footer: {
            Text("Remote Analysis's CANFAR analyses run on this image, with your allocation. The first one checks it too, in the same request. The analyses on this Mac need none of this.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        // Said here, not only at the next run: a check the user site has changed since no longer holds.
        .task(id: "\(appState.username)|\(image)") {
            guard !appState.username.isEmpty, config.isConfigured else { return }
            await analyses.canfar.noteUserSiteChange(on: image, as: appState.username)
        }
    }

    // MARK: - Words

    @ViewBuilder
    private func summary(_ state: ComputeEnvironment.State, signedIn: Bool, configured: Bool) -> some View {
        if !signedIn {
            Label("Sign in to run CANFAR analyses.", systemImage: "person.crop.circle.badge.questionmark")
                .foregroundStyle(.secondary)
        } else if !configured {
            Label("Choose a compute image above for the CANFAR analyses.", systemImage: "shippingbox")
                .foregroundStyle(.secondary)
        } else if appState.remoteComputeModel.runner == .silent, let said = appState.remoteComputeModel.snapshot?.runnerSaid {
            // A session on which no runner answers runs nothing, whatever a check said of its image.
            Label(said, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else {
            switch state {
            case .unverified:
                Label("Not checked yet: the first analysis checks it, or Verify Now.", systemImage: "questionmark.circle")
                    .foregroundStyle(.secondary)
            case .checking:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Checking on your compute session…")
                }
            case .verified(let report):
                let catalog = appState.analyses.runner.catalog
                let blocked = report.blocked(catalog.analyses(.canfar))
                if blocked.analyses == 0 {
                    Label(String(localized: "Ready for CANFAR analyses — verified \(Self.when(report.verifiedAt))"),
                          systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label(String(localized: "CANFAR analyses blocked: \(blocked.analyses) of \(catalog.analyses(.canfar).count) · \(Self.blockedSaid(blocked))"),
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            case .stale(let report, let why):
                Label(String(localized: "Verified \(Self.when(report.verifiedAt)), but \(Self.said(why)): the next analysis checks it again."),
                      systemImage: "clock.arrow.circlepath")
                    .foregroundStyle(.orange)
            }
        }
    }

    private func packageRow(_ requirement: ComputeEnvReport.Requirement) -> some View {
        HStack {
            Image(systemName: requirement.isUsable ? "checkmark.circle" : "xmark.circle")
                .foregroundStyle(requirement.status == .ok ? .green : .orange)
                .accessibilityHidden(true)
            Text(requirement.name)
            Text(requirement.version ?? "—").foregroundStyle(.secondary)
            Spacer()
            Text(Self.said(requirement)).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    static func said(_ requirement: ComputeEnvReport.Requirement) -> String {
        switch requirement.status {
        case .ok:
            switch requirement.origin {
            case "verbinal": return String(localized: "Verbinal's packages")
            case "userSite": return String(localized: "your ~/.local")
            default: return String(localized: "the image")
            }
        case .missing: return String(localized: "missing")
        case .tooOld: return String(localized: "needs \(requirement.minimum ?? "") or newer")
        case .broken: return String(localized: "does not import")
        case .shadowed: return String(localized: "your ~/.local hides the image's \(requirement.shadows ?? "")")
        }
    }

    /// Said while the session is read, before readiness can name its image.
    static var lookingAtSession: some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.small)
            Text("Looking at your compute session…")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    /// Said above readiness when it is the session's image's, not the one
    /// chosen: the analyses run on it while it runs.
    static func aboutNow(_ image: String) -> String {
        String(localized: "About \(ComputeImageHistory.shortName(image)), the image your compute session runs now.")
    }

    static func said(_ why: ComputeEnvironment.Staleness) -> String {
        switch why {
        case .packageUpdated: String(localized: "Verbinal's analysis package has changed since")
        case .importFailed: String(localized: "a run failed to import a package since")
        case .userSiteChanged: String(localized: "the packages in your ~/.local changed since")
        case .imageUnsure: String(localized: "it may have been of another image")
        }
    }

    static func when(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }

    static func report(of state: ComputeEnvironment.State) -> ComputeEnvReport? {
        switch state {
        case .verified(let report), .stale(let report, _): report
        case .unverified, .checking: nil
        }
    }

    /// What blocks the CANFAR analyses, said: the packages missing or not
    /// working, and the analyses whose known answer came out wrong.
    static func blockedSaid(_ blocked: ComputeEnvReport.Blocked) -> String {
        var parts: [String] = []
        if !blocked.packages.isEmpty {
            parts.append(String(localized: "\(blocked.packages.joined(separator: ", ")) missing or not working"))
        }
        if !blocked.wrong.isEmpty {
            parts.append(String(localized: "known answer wrong: \(blocked.wrong.map(Analyses.said).joined(separator: ", "))"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Verify Now

    private func verify() {
        let attempt = verifying.begin()
        let canfar = appState.analyses.canfar
        Task {
            _ = verifying.finish(attempt, with: await canfar.verified())
        }
    }
}
