// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Pure, view-agnostic decisions for what the toolbars should render.
///
/// Extracted so the conditional-rendering rules (omit empty status text)
/// can be unit-tested without a SwiftUI view host. The toolbars call these
/// directly, so the tests exercise the real rule.
enum ToolbarContent {

    /// Whether the toolbar status caption should be rendered at all.
    /// Empty status text is omitted so it reserves no layout space.
    static func showsStatusMessage(_ statusMessage: String) -> Bool {
        !statusMessage.isEmpty
    }

    /// The account menu's name: the person's names, else the username.
    static func accountName(_ info: UserInfo?, username: String) -> String {
        let name = [info?.firstName, info?.lastName]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return name.isEmpty ? username : name
    }
}

#if os(macOS)
extension ContentView {

    /// The persistent toolbar, chosen by `currentMode`. It lives above the
    /// transitioning body, so it does not fade with it, and it is one view for
    /// every mode, so a switch keeps it: only the subtitle cross-fades. Home
    /// and Portal carry the app's tagline and the status; every other screen
    /// its own title, and every screen but Home the back arrow.
    var modeToolbar: some View {
        let mode = appState.currentMode
        let isTagline = mode == .landing || mode == .portal
        // The mode's own title, in the person's language (`AppMode.toolbarTitle`).
        let title = isTagline ? nil : mode.toolbarTitle ?? ""
        return HStack(spacing: 12) {
            if mode != .landing {
                Button {
                    appState.navigateBack()
                } label: {
                    Image(systemName: "chevron.left").hitArea()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Go back")
                .help("Go back")
            }

            Image("VerbinalIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)
            Text("Verbinal")
                .font(.headline)
            (title.map { Text($0) } ?? Text("- a CANFAR Science Platform Companion"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
                .appAnimation(AppMotion.quick, value: title)

            Spacer()

            if isTagline {
                if ToolbarContent.showsStatusMessage(appState.statusMessage) {
                    Text(appState.statusMessage)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        // One line, always — a long "Cannot connect: …" must
                        // truncate, not wrap and change the toolbar height.
                        .lineLimit(1)
                }

                Spacer()
            }

            agentProposalsToolbarItem

            fileBrowserToolbarItem

            settingsToolbarItem

            Button {
                appState.activeSheet = .about
            } label: {
                Image(systemName: "info.circle").hitArea()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("About Verbinal")
            .help("About Verbinal")

            if appState.isSigningIn {
                ProgressView().scaleEffect(0.7)
            }

            accountToolbarItem
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    /// Settings cog, shared by every toolbar — landing, mode, and Portal —
    /// so the affordance never disappears when the user navigates into a
    /// module. `SettingsLink` (macOS 14+) opens the Settings scene.
    private var settingsToolbarItem: some View {
        SettingsLink {
            Image(systemName: "gearshape").hitArea()
        }
        .buttonStyle(.borderless)
        .help("Open Settings (⌘,)")
        .accessibilityLabel("Settings")
    }

    /// File-browser toggle, shared by every mode toolbar. The panel itself
    /// renders in ALL modes (it sits beside `mainContent`), so the toggle —
    /// and its ⌘B shortcut — must be reachable from every mode too;
    /// previously Portal had neither, leaving a panel opened elsewhere
    /// impossible to close without navigating away.
    private var fileBrowserToolbarItem: some View {
        Button {
            appState.fileBrowserShown.toggle()
        } label: {
            Image(systemName: "sidebar.left").hitArea()
        }
        .buttonStyle(.borderless)
        .keyboardShortcut("b", modifiers: [.command])
        .help("Toggle file browser (⌘B)")
        .accessibilityLabel(Text(appState.fileBrowserShown ? "Hide file browser" : "Show file browser"))
    }

    /// Profile / login control, shared by every toolbar — landing, Portal
    /// and every screen's — so signing in or out is one click away wherever
    /// the person is, and looks the same everywhere (same icon, same menu,
    /// same sign-in style).
    @ViewBuilder
    private var accountToolbarItem: some View {
        if appState.isAuthenticated {
            Menu {
                if let info = appState.userInfo {
                    Section {
                        if let email = info.email { Text(email) }
                        if let inst = info.institute { Text(inst) }
                    }
                }
                Divider()
                Button("Sign Out") {
                    Task { await appState.logout() }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "person.crop.circle.fill")
                    Text(verbatim: ToolbarContent.accountName(appState.userInfo, username: appState.username))
                }
            }
            .help("Your CADC account")
        } else {
            Button {
                appState.showLoginSheet = true
            } label: {
                Label("Sign In", systemImage: "person.crop.circle")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .help("Sign in to CADC to use Portal, Storage, and other authenticated services")
        }
    }

    /// Pending changes — what assistants proposed that waits for the
    /// person, by the kinds they ask to approve — one click away in every toolbar,
    /// Landing and Portal included, whether or not agents are on now (a
    /// change can wait from before). A badge counts what is waiting.
    @ViewBuilder
    private var agentProposalsToolbarItem: some View {
        let count = appState.agentsService.pendingProposals.count
        Button {
            appState.activeSheet = .agentProposals
        } label: {
            ZStack(alignment: .topTrailing) {
                Image.agentRobot
                    // One-shot bounce when the count arrives/changes — the
                    // app's "an agent did something" heartbeat. `value:`
                    // fires it exactly once per change (never repeating).
                    // RM nils the value (no glyph motion) but keeps a static
                    // glyph.
                    .symbolEffect(.bounce, value: reduceMotion ? 0 : count)
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .bold))
                        // Tween the digits instead of a hard swap.
                        .contentTransition(.numericText())
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.red, in: Capsule())
                        .foregroundStyle(.white)
                        .offset(x: 8, y: -6)
                        // Scale+fade the badge in/out. RM collapses to a
                        // plain cross-fade via `.appFade`.
                        .transition(
                            reduceMotion
                                ? .appFade
                                : .scale.combined(with: .opacity)
                        )
                }
            }
            // Drive the count/badge changes through the RM-aware quick
            // settle so the numericText tween + insert/remove animate.
            .appAnimation(AppMotion.quick, value: count)
            // Round icon and badge together, so the badge stays on the icon's corner.
            .hitArea()
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Pending changes")
        .accessibilityValue(Text(verbatim: count > 0 ? "\(count)" : ""))
        .help("Pending changes — what your assistant proposed that waits for your approval")
        .pointable("agent.pending")
    }
}
#endif
