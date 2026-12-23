// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The app's menu, behind the button with the person's initials (plan 48,
/// D1): who is signed in, then the files — on this device and in storage —
/// the settings, help, and Sign Out. The five places keep the tab bar.
/// Signed out (plan 49), Sign In comes first and what needs the account is
/// locked.
struct iOSMenuSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var reminders: ExpiryReminderScheduler
    var sessions: [PortalAttention.SessionFacts]
    var library: DeviceLibrary
    /// The quota's numbers; nil signed out.
    var storage: StorageModel?
    /// Opens a file in FITS or Cube; the shell closes the menu.
    var onOpen: (FileRef) -> Void
    /// Closes the viewers showing these files.
    var onClose: ([URL]) -> Void
    /// The shell closes the menu, then shows the sign-in sheet.
    var onSignIn: () -> Void
    /// The shell closes the menu, then shows the welcome again (plan 50).
    var onShowWelcome: () -> Void
    /// Signs out; `true` deletes Downloads too (D3).
    var onSignOut: (_ deleteDownloads: Bool) -> Void

    @State private var showAbout = false
    @State private var showTerms = false
    @State private var confirmingSignOut = false

    private var signedIn: Bool { appState.isAuthenticated }

    var body: some View {
        NavigationStack {
            List {
                if signedIn { profile }
                ForEach(iOSMenuEntry.layout(signedIn: signedIn), id: \.section) { group in
                    Section {
                        ForEach(group.entries) { entry in
                            if entry.needsAccount && !signedIn { locked(entry) } else { row(entry) }
                        }
                    } header: {
                        header(group.section)
                    } footer: {
                        footer(group.section)
                    }
                }
            }
            .navigationTitle("Verbinal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showAbout) {
                AboutSheet()
                    .iosSheetChrome()
            }
            .sheet(isPresented: $showTerms) {
                LegalDocumentSheet()
                    .iosSheetChrome()
            }
            .confirmationDialog("Sign Out?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                Button("Sign Out") { onSignOut(false) }
                if library.bytes(.downloads) > 0 {
                    Button("Sign Out and Delete Downloads (\(FilesWording.bytes(library.bytes(.downloads))))",
                           role: .destructive) { onSignOut(true) }
                }
            } message: {
                Text("FITS, Cube, Spec and the files on this device stay. Downloads are copies of files in your storage; kept files stay either way.")
            }
            .task { await library.reload() }
            // Notifications may have been turned off or on in Settings.
            .task(id: scenePhase) {
                if scenePhase == .active { await reminders.reschedule(sessions) }
            }
        }
        .iosSheetChrome()
    }

    // MARK: - Who

    private var profile: some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: displayName).font(.headline)
                Text(verbatim: [appState.username, appState.userInfo?.institute].filled.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
                if let email = [appState.userInfo?.email].filled.first {
                    Text(verbatim: email).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var displayName: String {
        let name = [appState.userInfo?.firstName, appState.userInfo?.lastName].filled.joined(separator: " ")
        return name.isEmpty ? appState.username : name
    }

    // MARK: - The entries

    @ViewBuilder
    private func row(_ entry: iOSMenuEntry) -> some View {
        switch entry {
        case .onThisDevice:
            NavigationLink {
                iOSDeviceFilesView(library: library, onOpen: onOpen, onClose: onClose)
            } label: {
                LabeledContent {
                    Text(verbatim: FilesWording.bytes(library.bytes()))
                } label: {
                    label(entry)
                }
            }
        case .yourStorage:
            NavigationLink {
                iOSYourStorageView(storage: storage, library: library, onOpen: onOpen)
            } label: {
                LabeledContent {
                    if let storage, storage.hasData {
                        Text(verbatim: (storage.usagePercent / 100).formatted(.percent.precision(.fractionLength(0))))
                    }
                } label: {
                    label(entry)
                }
            }
        case .reminders:
            Toggle(isOn: remindersOn) { label(entry) }
                .disabled(reminders.isChanging)
        case .downloadsCap:
            Picker(selection: Bindable(library).capGB) {
                ForEach(FilesRules.capChoices, id: \.self) { Text(verbatim: "\($0) GB").tag($0) }
            } label: {
                label(entry)
            }
        case .language:
            // iOS keeps an app's language in Settings (per-app language); the
            // row says which is in use and opens Verbinal's page there.
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                LabeledContent {
                    HStack(spacing: 4) {
                        Text(verbatim: Self.languageName)
                        Image(systemName: "arrow.up.forward").font(.caption)
                    }
                    .foregroundStyle(Color.secondary)
                } label: {
                    label(entry)
                }
            }
            .accessibilityHint(Text("Opens Verbinal's page in Settings, where its language is chosen"))
        case .aiCompute:
            NavigationLink {
                iOSAIComputeSettingsView(settings: appState.aiComputeSettings, model: appState.remoteComputeModel)
            } label: {
                label(entry)
            }
        case .help:
            Link(destination: AppLinks.help()) { label(entry) }
                .accessibilityHint(Text("Opens the user manual in Safari"))
        case .welcome:
            Button { onShowWelcome() } label: { label(entry) }
        case .about:
            Button { showAbout = true } label: { label(entry) }
        case .terms:
            Button { showTerms = true } label: { label(entry) }
        case .signIn:
            Button { onSignIn() } label: { label(entry).font(.headline) }
        case .signOut:
            Button("Sign Out", role: .destructive) { confirmingSignOut = true }
        }
    }

    /// An entry that needs the account, signed out: grey, a lock, and a tap
    /// that asks to sign in. Grey as a colour: in a button, `.secondary`
    /// would be the tint's lighter shade.
    private func locked(_ entry: iOSMenuEntry) -> some View {
        Button { onSignIn() } label: {
            HStack {
                label(entry)
                Spacer()
                Image(systemName: "lock.fill").font(.footnote)
            }
            .foregroundStyle(Color.secondary)
        }
        .accessibilityValue(Text("Locked"))
        .accessibilityHint(Text("Sign in to use it"))
    }

    /// Each entry's name and symbol, in one place.
    @ViewBuilder
    private func label(_ entry: iOSMenuEntry) -> some View {
        switch entry {
        case .onThisDevice: Label(iOSDeviceFilesView.deviceTitle, systemImage: iOSDeviceFilesView.deviceIcon)
        case .yourStorage: Label("Your Storage", systemImage: "externaldrive")
        case .reminders: Label("Session Reminders", systemImage: "bell")
        case .downloadsCap: Label("Downloads Kept Up To", systemImage: "arrow.down.circle")
        case .language: Label("Language", systemImage: "globe")
        case .aiCompute: Label("AI Compute", systemImage: "cpu")
        case .help: Label("Verbinal Help", systemImage: "questionmark.circle")
        case .welcome: Label("Welcome to Verbinal", systemImage: "hand.wave")
        case .about: Label("About Verbinal", systemImage: "info.circle")
        case .terms: Label(LegalText.document(for: locale).termsLink, systemImage: "doc.text")
        case .signIn: Label("Sign In", systemImage: "person.crop.circle")
        case .signOut: Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
        }
    }

    @ViewBuilder
    private func header(_ section: iOSMenuEntry.Section) -> some View {
        switch section {
        case .files: Text("Files")
        case .settings: Text("Settings")
        case .help: Text("Help")
        case .account: EmptyView()
        }
    }

    @ViewBuilder
    private func footer(_ section: iOSMenuEntry.Section) -> some View {
        switch section {
        case .account where !signedIn:
            Text("Sign in with your CADC account for the Portal, Compute and your storage. FITS, Cube, Spec and the files on this device need no account.")
        case .settings where signedIn:
            if reminders.isDenied {
                Text("Notifications are off for Verbinal. Turn them on in Settings ▸ Notifications.")
            } else {
                Text("Session reminders come thirty minutes before a session ends, even when Verbinal is closed.")
            }
        default:
            EmptyView()
        }
    }

    /// The language the app is shown in, in itself: "English", "Français".
    static var languageName: String {
        let code = Bundle.main.preferredLocalizations.first ?? "en"
        return Locale(identifier: code).localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }

    private var remindersOn: Binding<Bool> {
        Binding(
            get: { reminders.isEnabled },
            set: { on in Task { await reminders.setEnabled(on, sessions: sessions) } }
        )
    }
}

/// The person's initials in a circle: the menu's button, in the same place
/// on every screen; a person symbol while signed out.
struct iOSMenuButton: View {
    @Environment(AppState.self) private var appState
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let initials {
                    Text(verbatim: initials).font(.caption.weight(.semibold))
                } else {
                    Image(systemName: "person.fill").font(.caption)
                }
            }
            .frame(width: 30, height: 30)
            .background(Color.accentColor.opacity(0.15), in: Circle())
            .foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Menu"))
        .accessibilityHint(Text("Files, settings, help and your account"))
    }

    private var initials: String? {
        guard appState.isAuthenticated else { return nil }
        var names = [appState.userInfo?.firstName, appState.userInfo?.lastName].filled
        if names.isEmpty { names = [appState.username].filled }
        let letters = names.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? nil : letters.uppercased()
    }
}

private extension [String?] {
    /// Those that say something, without the spaces round them.
    var filled: [String] {
        compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}
