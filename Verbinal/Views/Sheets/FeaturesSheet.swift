// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI
import VerbinalKit

/// B1 — the "What Verbinal Can Do" index. A scrollable grouped list of the
/// real capabilities, each with an icon, one honest line (copy lifted from
/// the existing Settings footers / landing subtitles, not rewritten), and an
/// Open / Set-Up action. The single missing cross-feature discovery surface
/// that the Welcome card, Help menu, and About all link into.
///
/// macOS-only: every capability listed here (FITS, Storage, Image Discovery,
/// the MCP agent) is macOS-only or routes through a macOS-only sheet, and the
/// action verbs (`navigateTo`, `activeSheet`, `openSettings`) target the
/// desktop shell. The iOS ContentView switch routes `.features` to EmptyView.
struct FeaturesSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 20) {
                    section("Explore & organize") {
                        FeatureRow(
                            icon: "scope",
                            title: "Search",
                            line: "Explore the CADC archive — query observations and refine with constraints.",
                            actionLabel: "Open"
                        ) { open(.search) }

                        FeatureRow(
                            icon: "tray.full.fill",
                            title: "Research",
                            line: "Your downloaded observations and notes, in one searchable place.",
                            actionLabel: "Open"
                        ) { open(.research) }

                        FeatureRow(
                            icon: "externaldrive.fill",
                            title: "Storage",
                            line: "Browse VOSpace files. macOS only.",
                            actionLabel: "Open"
                        ) { open(.storage) }

                        FeatureRow(
                            icon: "star.circle.fill",
                            title: "FITS Viewer",
                            line: "View astronomical images, Metal-accelerated. macOS only.",
                            actionLabel: "Open"
                        ) { open(.fitsViewer) }
                    }

                    section("On the platform") {
                        FeatureRow(
                            icon: "shippingbox.and.arrow.backward",
                            title: "Image Discovery",
                            line: "See what's inside a session image — probe-job-driven, locally cached package introspection. macOS only.",
                            actionLabel: "Open"
                        ) { openImageDiscovery() }
                    }

                    section("AI") {
                        FeatureRow(
                            icon: "robot",
                            title: "AI Agent / MCP",
                            line: "MCP-compatible AI clients (Claude Desktop, Claude Code) can drive Verbinal, which runs as a local MCP server. macOS only.",
                            actionLabel: "Set Up"
                        ) { appState.activeSheet = .mcpSetupWizard }

                        FeatureRow(
                            icon: "wand.and.stars",
                            title: "AI Guide",
                            line: "Re-tune the descriptions the MCP server advertises for each tool, and author your own read-only instruction tools. macOS only.",
                            actionLabel: "Open"
                        ) { open(.aiGuide) }

                        FeatureRow(
                            icon: "cpu",
                            title: "AI Compute",
                            line: "Let the agent run code on a contributed session via the run_code tool. Configure the compute image in Settings. macOS only.",
                            actionLabel: "Open Settings"
                        ) {
                            // Closed first: Settings would open behind a modal.
                            dismiss()
                            openSettings()
                        }
                    }
                }
                .padding(24)
            }
            Divider()
            footer
        }
        .frame(width: 560, height: 560)
        .onEscape { dismiss() }
    }

    // MARK: - Chrome

    private var header: some View {
        HStack(spacing: 10) {
            Image("VerbinalIcon")
                .resizable()
                .scaledToFit()
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("What Verbinal Can Do")
                    .font(.headline)
                Text("Everything in one place — open a feature or set up the AI assistant.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(20)
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(20)
    }

    // MARK: - Sections

    @ViewBuilder
    private func section<Content: View>(_ title: LocalizedStringKey,
                                        @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            GroupBox {
                VStack(spacing: 0) {
                    content()
                }
            }
        }
    }

    // MARK: - Actions

    // Where sign-in is needed, the login sheet takes this one's place: no
    // dismiss() first, which would drop it.

    private func open(_ mode: AppMode) {
        if mode.requiresAuthentication && !appState.isAuthenticated {
            appState.navigateOrPromptLogin(mode)
        } else {
            dismiss()
            appState.navigateTo(mode)
        }
    }

    private func openImageDiscovery() {
        if appState.isAuthenticated { dismiss() }
        appState.openImageDiscovery()
    }
}

// MARK: - Feature row

/// One capability row: icon + title + one honest line + a trailing action.
private struct FeatureRow: View {
    let icon: String
    let title: LocalizedStringKey
    let line: LocalizedStringKey
    let actionLabel: LocalizedStringKey
    let perform: () -> Void

    init(icon: String, title: LocalizedStringKey, line: LocalizedStringKey,
         actionLabel: LocalizedStringKey, perform: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.line = line
        self.actionLabel = actionLabel
        self.perform = perform
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(symbol: icon)
                .font(.title3)
                .foregroundStyle(.tint)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.bold())
                Text(line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(actionLabel, action: perform)
                .controlSize(.small)
        }
        .padding(.vertical, 8)
    }
}
#endif
