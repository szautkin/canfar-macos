// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Spec Viewer's CANFAR chip (plan 55 2.4): where the compute environment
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
                    if case .checking = state {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: symbol).foregroundStyle(tint)
                    }
                    Text(verbatim: "CANFAR")
                        .fontWeight(.semibold)
                    Text(word)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(help)
            .pointable("spec.canfar", opens: "Get Ready for Analyses")
            .task {
                if !appState.remoteComputeModel.hasRead { await appState.remoteComputeModel.refresh(quiet: true) }
            }
        }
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
        switch state {
        case .unverified:
            return ("questionmark.circle", String(localized: "not checked"), .secondary,
                    String(localized: "The compute image is not checked yet: the first CANFAR analysis checks it, or Get Ready now"))
        case .checking:
            return ("", String(localized: "checking…"), .secondary, String(localized: "Checking the compute image on your session"))
        case .verified(let report):
            let lacking = Set(appState.analyses.runner.catalog.analyses(.canfar).flatMap { report.unusable($0.engine.needs) }).sorted()
            if lacking.isEmpty {
                return ("checkmark.circle.fill", String(localized: "ready"), .green,
                        String(localized: "Ready for CANFAR analyses — verified \(ComputeAnalysesSection.when(report.verifiedAt))"))
            }
            return ("exclamationmark.triangle.fill", String(localized: "needs \(lacking.joined(separator: ", "))"), .orange,
                    String(localized: "Some CANFAR analyses are blocked: the image needs \(lacking.joined(separator: ", ")). Get Ready for Analyses"))
        case .stale(_, let why):
            return ("clock.arrow.circlepath", String(localized: "check again"), .orange,
                    String(localized: "Checked, but \(ComputeAnalysesSection.said(why)): the next analysis checks again"))
        }
    }
}
