// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI

/// What the setup wizard and Settings ▸ MCP Clients both offer for a client:
/// one of each, so the two say and do the same.

/// Claude Desktop's configuration by hand, and what the last change left to do.
struct ClaudeDesktopConfigActions: View {
    let settings: MCPIntegrationSettingsService
    let didUpdate: Bool

    var body: some View {
        HStack {
            Button("Copy Snippet") { settings.copyConfigSnippet() }
            Button("Reveal Config") { settings.revealConfigInFinder() }
            Button("Open Claude") { settings.openClaude() }
        }
        .controlSize(.small)
        if didUpdate {
            Label("Config updated — restart Claude Desktop to apply.", systemImage: "arrow.clockwise.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// The command that registers Verbinal with Claude Code, whole, with Copy.
struct ClaudeCodeCommand: View {
    let settings: MCPIntegrationSettingsService

    var body: some View {
        HStack(alignment: .top) {
            Text(settings.claudeCodeAddCommand())
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Copy Command") { settings.copyClaudeCodeAddCommand() }
                .controlSize(.small)
        }
    }
}

/// Claude Code's configuration by hand.
struct ClaudeCodeConfigActions: View {
    let settings: MCPIntegrationSettingsService

    var body: some View {
        HStack {
            Button("Copy JSON Snippet") { settings.copyClaudeCodeSnippet() }
            Button("Reveal Config") { settings.revealClaudeCodeConfig() }
        }
        .controlSize(.small)
    }
}

/// The server's self-test: its button, and what the last one found.
struct MCPSelfTestView: View {
    let title: LocalizedStringKey
    let model: MCPDiagnosticsModel?
    /// The step's main button, as in the wizard.
    var isMain = false

    private var isRunning: Bool { model?.isRunningSelfTest == true }

    var body: some View {
        if isMain {
            button.buttonStyle(.borderedProminent).controlSize(.large)
        } else {
            button.controlSize(.small)
        }
        if let test = model?.selfTest {
            MCPDiagnosticRow(check: test) { model?.applyFix($0) }
        }
    }

    private var button: some View {
        Button {
            Task { await model?.runSelfTest() }
        } label: {
            if isRunning {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Running self-test…")
                }
            } else {
                Label(title, systemImage: "stethoscope")
            }
        }
        .disabled(isRunning)
    }
}
#endif
