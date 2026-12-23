// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI

/// Settings ▸ Image Discovery — registry credentials + inspector
/// image override.
///
/// Layout: three sections matching the three knobs on
/// `ImageDiscoverySettings`. Secret is a one-way write (SecureField
/// + Save button); we deliberately don't surface the stored value
/// for read-back so the Keychain stays the only authoritative
/// place the secret lives.
struct ImageDiscoverySettingsTab: View {
    @Environment(AppState.self) private var appState

    /// What is typed, kept by Save or Return, not by each keystroke.
    @State private var credentials = RegistryCredentialsForm()
    @State private var inspectorImage: String = ""
    @State private var resetConfirmShown: Bool = false

    private var service: ImageDiscoverySettingsService {
        appState.imageDiscoverySettings
    }

    var body: some View {
        Form {
            RegistryCredentialsSection(form: credentials, store: service.credentials)
            inspectorSection
            cacheSection
            footerSection
        }
        .formStyle(.grouped)
        .onAppear { hydrateFromService() }
        .onDisappear { credentials.dropTest() }
        .uiPresented("Reset Image Discovery Settings?", .alert, isPresented: $resetConfirmShown)
        .alert("Reset Image Discovery settings?", isPresented: $resetConfirmShown) {
            Button("Reset", role: .destructive) { resetAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears the registry host, username, stored secret, and inspector-image override. Cached manifests on disk are not affected.")
        }
    }

    // MARK: - Sections

    /// Image Discovery package-manifest cache. Moved here from the AI
    /// Agent tab (it's a Discovery control). Shown only when the agent
    /// server is running and a discovery coordinator is alive — the
    /// same `isRunning` gating it had on the AI Agent tab, since probe
    /// jobs only run while the server is up.
    @ViewBuilder
    private var cacheSection: some View {
        if appState.agentsService.isRunning, let coord = appState.imageDiscoveryCoordinator {
            Section {
                ImageDiscoveryCacheRow(coordinator: coord)
            } header: {
                Text("Image Discovery Cache")
            } footer: {
                Text("Per-image package manifests learned by running small probe jobs inside Skaha containers. Stored at Application Support/Verbinal/ImageDiscovery/manifests/. Clearing wipes the local cache; in-flight probes will repopulate when they complete.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var inspectorSection: some View {
        Section {
            HStack {
                TextField(
                    "Inspector image",
                    text: $inspectorImage,
                    prompt: Text(ImageDiscoverySettings.defaultInspectorImage)
                )
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .onSubmit { saveInspectorImage() }
                Button("Save") { saveInspectorImage() }
                    .controlSize(.small)
                    .disabled(inspectorImage == service.settings.inspectorImage)
            }
        } header: {
            Text("Inspector Image")
        } footer: {
            Text("Container image used as the host for inspector-mode probing. Must be headless-launchable and ship bash + python3 + curl. See docs/inspector-image.md for build requirements. Empty field reverts to the built-in default.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var footerSection: some View {
        Section {
            HStack {
                Spacer()
                Button("Reset to Defaults", role: .destructive) {
                    resetConfirmShown = true
                }
                .controlSize(.small)
                .disabled(service.settings.isAllDefaults)
            }
        } header: {
            Text("Reset")
        }
    }

    // MARK: - Actions

    private func hydrateFromService() {
        credentials.show(service.credentials)
        inspectorImage = service.settings.inspectorImage
    }

    private func saveInspectorImage() {
        service.setInspectorImage(inspectorImage)
        inspectorImage = service.settings.inspectorImage
    }

    private func resetAll() {
        do {
            try service.resetToDefaults()
            hydrateFromService()
        } catch {
            credentials.problem = error.localizedDescription
        }
    }
}

/// Live cache count + a destructive Clear button for the Image
/// Discovery manifest cache. Moved here from the AI Agent tab (QW5) so
/// all Discovery controls live together. Loading state surfaces on the
/// initial fetch of `cacheCount()` so the user doesn't see "0 entries"
/// while the actor is hydrating.
fileprivate struct ImageDiscoveryCacheRow: View {
    let coordinator: ImageDiscoveryCoordinator
    @State private var count: Int? = nil
    @State private var clearing: Bool = false
    @State private var clearError: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Label(label, systemImage: "shippingbox")
                    .font(.callout)
                if let clearError {
                    Text(clearError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            Spacer()
            Button("Clear", role: .destructive) {
                // Explicitly hop back to the main actor after each
                // await on the non-MainActor coordinator. Under
                // Swift 5.9 + SwiftUI the enclosing Task already
                // inherits MainActor isolation, so this is a no-op
                // today — but making it explicit documents the
                // contract and keeps the @State writes correct if
                // this closure is ever refactored out of the View
                // or the project enables Swift 6 strict concurrency.
                Task { @MainActor in
                    clearing = true
                    do {
                        try await coordinator.clearCache()
                        clearError = nil
                    } catch {
                        clearError = error.localizedDescription
                    }
                    count = await coordinator.cacheCount()
                    clearing = false
                }
            }
            .controlSize(.small)
            .help("Drop every cached image manifest; in-flight probes keep running")
            .disabled(clearing || (count ?? 0) == 0)
        }
        // Counted each time the tab shows: probes add to the cache meanwhile.
        .task { @MainActor in
            count = await coordinator.cacheCount()
        }
    }

    private var label: String {
        switch count {
        case nil: return String(localized: "Loading…")
        case .some(let n): return String(localized: "\(n) entries")
        }
    }
}
#endif
