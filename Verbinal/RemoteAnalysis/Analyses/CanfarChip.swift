// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Remote Analysis's CANFAR chip (plan 55 2.4): where the compute environment
/// stands for its CANFAR analyses, in a word, the same state as Settings ▸
/// AI Compute ▸ Analyses; a click opens Get Ready for Analyses. Signed out,
/// it is not there: CANFAR is not advertised to someone who cannot use it
/// (D15).
struct CanfarChip: View {
    @Environment(AppState.self) private var appState
    let open: () -> Void

    var body: some View {
        if !appState.username.isEmpty {
            let (symbol, word, tint, help) = look
            Button(action: open) {
                HStack(spacing: 4) {
                    if symbol.isEmpty {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: symbol).foregroundStyle(tint)
                    }
                    Text(verbatim: "CANFAR")
                        .fontWeight(.semibold)
                    // Which image analyses run on, always in sight (plan 62).
                    if let image { Text(verbatim: image).lineLimit(1).truncationMode(.middle) }
                    Text(word)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(help)
            .pointable("analysis.canfar", opens: "Get Ready for Analyses")
            .task {
                if !appState.remoteComputeModel.hasRead { await appState.remoteComputeModel.refresh(quiet: true) }
            }
            // A session started or stopped, by anyone, and while one starts or
            // a run waits: looked at again, so the image and runner said hold.
            .onChange(of: appState.remoteCompute.sessionChanges) { _, _ in
                Task { await appState.remoteComputeModel.sessionChanged() }
            }
            .task {
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                    await appState.remoteComputeModel.tick()
                }
            }
        }
    }

    /// The image analyses run on now, as a person reads it; nil with none set.
    private var image: String? {
        let image = appState.analysisImageNow
        return image.isEmpty ? nil : ComputeImageHistory.shortName(image)
    }

    private var state: ComputeEnvironment.State {
        let analyses = appState.analyses
        return Self.state(known: appState.analysisImageKnown, of: appState.analysisImageNow, analyses.environment,
                          manifest: analyses.canfar.deployer?.manifestHash)
    }

    /// Until the session is read, which image readiness is about is not
    /// known, so nothing is said of any (seen live, 2026-11-10: "check again"
    /// at launch, of the image in Settings, with a session ready on another).
    static func state(known: Bool, of image: String, _ environment: ComputeEnvironment,
                      manifest: String?) -> ComputeEnvironment.State {
        known ? environment.state(of: image, manifest: manifest) : .checking
    }

    /// Its symbol, word, colour and sentence.
    private var look: (String, String, Color, String) {
        guard appState.remoteCompute.current.isConfigured else {
            return ("shippingbox", String(localized: "choose an image"), .secondary,
                    String(localized: "CANFAR analyses run on a compute image you choose: Get Ready for Analyses"))
        }
        // A session on which no runner answers runs nothing, whatever a check said of its image.
        if appState.remoteComputeModel.runner == .silent, let said = appState.remoteComputeModel.snapshot?.runnerSaid {
            return ("exclamationmark.triangle.fill", String(localized: "no runner"), .orange, said)
        }
        switch state {
        case .unverified:
            return ("questionmark.circle", String(localized: "not checked"), .secondary,
                    String(localized: "The compute image is not checked yet: the first CANFAR analysis checks it, or Get Ready now"))
        case .checking:
            return ("", String(localized: "checking…"), .secondary, String(localized: "Checking the compute image on your session"))
        case .verified(let report):
            let blocked = report.blocked(appState.analyses.runner.catalog.analyses(.canfar))
            if blocked.analyses == 0 {
                return ("checkmark.circle.fill", String(localized: "ready"), .green,
                        String(localized: "Ready for CANFAR analyses — verified \(ComputeAnalysesSection.when(report.verifiedAt))"))
            }
            let word = blocked.packages.isEmpty ? String(localized: "known answer wrong")
                : String(localized: "needs \(blocked.packages.joined(separator: ", "))")
            return ("exclamationmark.triangle.fill", word, .orange,
                    String(localized: "Some CANFAR analyses are blocked: \(ComputeAnalysesSection.blockedSaid(blocked)). Get Ready for Analyses"))
        case .stale(_, let why):
            return ("clock.arrow.circlepath", String(localized: "check again"), .orange,
                    String(localized: "Checked, but \(ComputeAnalysesSection.said(why)): the next analysis checks again"))
        }
    }
}
