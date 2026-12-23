// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Transient top-of-window banner shown whenever an MCP agent invokes a
/// tool (reads included), mirroring the Windows client's robot-icon
/// snackbar. Bursts coalesce into a running count; the banner
/// auto-dismisses shortly after the last call.
///
/// Hosted once on `ContentView`'s root ZStack so it floats above every
/// mode and survives mode cross-fades. Driven by
/// ``AgentLiveActivity`` (which lives on `AgentsService`).
struct AgentActivitySnackbar: View {
    var live: AgentLiveActivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            if let banner = live.banner {
                content(banner)
                    .id(banner.id)
                    .transition(reduceMotion ? .appFade : .move(edge: .top).combined(with: .opacity))
                Spacer()
            }
        }
        // A burst comes and goes with a spring; a call in it changes the words in
        // place. Animated on every call, the last tool's name faded out over the
        // new one's, and a capture_view, a call itself, caught it so each time
        // (QA 84, 84-H-3).
        .appAnimation(.spring(response: 0.35, dampingFraction: 0.85), value: live.banner?.id)
        .allowsHitTesting(live.banner != nil)
    }

    @ViewBuilder
    private func content(_ banner: AgentLiveActivity.Banner) -> some View {
        HStack(spacing: 10) {
            // What it says is one element, and its button another: combined, the banner
            // was a button named "AI agent used get_saved_query" (plan 74 track A).
            HStack(spacing: 10) {
                Image.agentRobot
                    .foregroundStyle(.tint)
                    .font(.callout.weight(.semibold))
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)

                VStack(alignment: .leading, spacing: 1) {
                    // Generic on purpose (Windows `MainWindow_AgentWorking`
                    // parity) — the user cares that *an AI agent* is driving
                    // the app, not which client binary. The specific client
                    // stays available in the proposals history / audit log.
                    Text("AI agent is working…")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(subtitle(banner))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.identity)
                }
            }
            // A text, as it reads: a group with a label was not listed at all (75-FIX-3).
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(String(
                format: String(localized: "AI agent used %@"), banner.latestTool))

            Button {
                live.dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss agent activity")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.quaternary))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
    }

    private func subtitle(_ banner: AgentLiveActivity.Banner) -> String {
        if banner.count > 1 {
            return String(localized: "\(banner.count) tool calls · \(banner.latestTool)")
        }
        return banner.latestTool
    }
}
