// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct FITSViewerRootView: View {
    @Environment(AppState.self) private var appState
    @State private var toastManager = ToastManager()

    /// App-owned (see `AppState.fitsTabHost`): tabs survive navigating away
    /// and back, and the agent viewer-control tools steer the same model.
    private var tabHost: FITSTabHostModel { appState.fitsTabHost }

    var body: some View {
        // With no tab, the tabs' own empty state: its recent files and its Open
        // button. A second one here offered no recent file (QA 80, 80-Z-9).
        FITSTabView(tabHost: tabHost)
        .environment(\.fitsToast, toastManager)
        .toast(toastManager)
        // `initial`: one may have been left before this view appeared.
        .onChange(of: tabHost.activeTab?.pendingToast, initial: true) { _, message in
            guard let message else { return }
            toastManager.show(message)
            tabHost.activeTab?.pendingToast = nil
        }
        // Wire "Search at Position" callback for every tab so the FITS viewer
        // crosshair button and context menu can dispatch to the Search module.
        // By the tabs, not their number: one closed and one opened leaves it the same.
        .onChange(of: tabHost.tabs.map(\.id)) { _, _ in
            wireSearchCallbacks()
        }
        .onAppear { wireSearchCallbacks() }
    }

    /// Wire `onSearchAtPosition` on all tabs so the FITS viewer can dispatch
    /// coordinate searches through AppState → Search module.
    private func wireSearchCallbacks() {
        for tab in tabHost.tabs where tab.onSearchAtPosition == nil {
            tab.onSearchAtPosition = { [weak appState] ra, dec in
                appState?.dispatch(.searchCoordinates(ra: ra, dec: dec))
            }
        }
    }
}

// MARK: - Environment Key

private struct FITSToastKey: EnvironmentKey {
    static let defaultValue: ToastManager? = nil
}

extension EnvironmentValues {
    /// Optional ToastManager for FITS viewer components. Injected at FITSViewerRootView.
    var fitsToast: ToastManager? {
        get { self[FITSToastKey.self] }
        set { self[FITSToastKey.self] = newValue }
    }
}
