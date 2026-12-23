// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension AppState {
    /// What an assistant may open by its name: the presentations that need
    /// nothing chosen first, each through its one owner (plan 30 T3). Those
    /// that need a choice open from their control or their tool —
    /// `show_launch_form`'s image, `show_cutout_editor`'s observation.
    func registerOpenablePresentations() {
        let presentations = UIPresentations.shared
        presentations.register(openable: .init(name: "Launch Session", screen: AppMode.portal.rawValue) { [weak self] in
            self?.launchFormPresented = true
        })
        presentations.register(openable: .init(name: "Image Content Discovery", screen: AppMode.portal.rawValue) { [weak self] in
            self?.showImageDiscoverySheet = true
        })
        presentations.register(openable: .init(name: "Batch Jobs", screen: AppMode.portal.rawValue, unavailable: { [weak self] in
            self?.headlessMonitor == nil ? "Batch Jobs needs the person signed in to CANFAR" : nil
        }) { [weak self] in
            self?.headlessMonitor?.detailPresented = true
        })
        presentations.register(openable: .init(name: "New Project", screen: AppMode.remoteAnalysis.rawValue) { [weak self] in
            self?.remoteAnalysis.newProjectPresented = true
        })
        presentations.register(openable: .init(name: "Get Ready for Analyses", screen: AppMode.remoteAnalysis.rawValue) { [weak self] in
            self?.remoteAnalysis.getReadyPresented = true
        })
        // Show Code: the analysis chosen in the Inspector, else the first; the run shown with it.
        let shownAnalysis: @MainActor @Sendable () -> String? = { [weak self] in
            self?.analyses.inspector.chosen ?? self?.analyses.runner.catalog.analyses(.canfar).first?.id
        }
        presentations.register(openable: .init(name: "Analysis Code", screen: AppMode.remoteAnalysis.rawValue, unavailable: {
            shownAnalysis() == nil ? "there is no analysis whose code to show" : nil
        }) { [weak self] in
            guard let analysis = shownAnalysis() else { return }
            self?.analyses.inspector.showCode(analysis)
        })
        // The main window, when none shows: closed, minimized or hidden (plan 30 T2).
        presentations.register(openable: .init(name: "Main Window", screen: nil) { [weak self] in
            self?.appWindows?.showMain()
        })
        for sheet in [ActiveSheet.about, .export, .agentProposals, .features, .mcpSetupWizard] {
            presentations.register(openable: .init(name: sheet.title, screen: nil) { [weak self] in
                // As Settings ▸ About ▸ Features… opens it: Settings closes, the
                // sheet on the main window in front (plan 84 D7). Opened by
                // name, it showed behind Settings (QA 84).
                if sheet == .features { self?.appWindows?.leaveSettings() }
                self?.activeSheet = sheet
            })
        }
    }
}
