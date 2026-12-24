// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit
import MCPCore

/// The FITS viewer's blink comparison.
extension AppState {
    func makeStartBlinkTool() -> StartBlinkTool {
        let activity = agentsService.activityStore
        return StartBlinkTool(start: { [weak self] args in
            guard let self else { return .rejected("App state unavailable") }
            return await MainActor.run {
                let host = self.fitsTabHost
                let tabA = args.tabA ?? 0
                let tabB = args.tabB ?? 1
                if let why = self.beginBlink(tabA: tabA, tabB: tabB, interval: args.intervalSeconds) { return .rejected(why) }
                activity.append(.live(
                    kind: "start_blink",
                    summary: "Started blink: tab \(tabA) vs tab \(tabB)",
                    origin: .external(clientID: "start_blink")))
                return .started(.init(
                    tabA: tabA, tabB: tabB,
                    alignedWithWCS: host.blink.transform != nil))
            }
        })
    }

    func makeSetBlinkTool() -> SetBlinkTool {
        let activity = agentsService.activityStore
        return SetBlinkTool(apply: { [weak self] args in
            guard let self else { return "App state unavailable" }
            return await MainActor.run {
                let host = self.fitsTabHost
                guard host.blink.isOn else {
                    return "No blink session is running — call start_blink first"
                }
                if let interval = args.intervalSeconds { host.blink.interval = interval }
                if let show = args.show {
                    if show == "a" { host.blink.showA() } else { host.blink.showB() }
                }
                // Applied after `show` so an explicit paused value wins
                // over show's implicit pause.
                if let paused = args.paused, paused != host.blink.isPaused {
                    host.blink.togglePause()
                }
                activity.append(.live(
                    kind: "set_blink",
                    summary: "Adjusted the blink session",
                    origin: .external(clientID: "set_blink")))
                return nil
            }
        })
    }

    func makeStopBlinkTool() -> StopBlinkTool {
        let activity = agentsService.activityStore
        return StopBlinkTool(stop: { [weak self] in
            guard let self else { return "App state unavailable" }
            return await MainActor.run {
                let host = self.fitsTabHost
                guard host.blink.isOn else { return "No blink session is running" }
                host.blink.stop()
                activity.append(.live(
                    kind: "stop_blink",
                    summary: "Stopped the blink session",
                    origin: .external(clientID: "stop_blink")))
                return nil
            }
        })
    }

    func makeBlinkFITSTabsTool() -> BlinkFITSTabsTool {
        let activity = agentsService.activityStore
        return BlinkFITSTabsTool(apply: { [weak self] args in
            guard let self else { return .rejected("App state unavailable") }
            return await MainActor.run {
                let host = self.fitsTabHost
                let action = args.action ?? "start"
                if let interval = args.intervalSeconds, !(0.5...5).contains(interval) {
                    return .rejected("intervalSeconds must be 0.5–5")
                }
                switch action {
                case "stop", "pause", "resume":
                    guard host.blink.isOn else { return .rejected("No blink session is running") }
                    if let interval = args.intervalSeconds { host.blink.interval = interval }
                    if action == "stop" {
                        host.blink.stop()
                    } else if host.blink.isPaused != (action == "pause") {
                        host.blink.togglePause()
                    }
                case "start":
                    let partner = args.partnerTab ?? (host.activeTabIndex == 0 ? 1 : 0)
                    if let why = self.beginBlink(tabA: host.activeTabIndex, tabB: partner, interval: args.intervalSeconds) {
                        return .rejected(why)
                    }
                default: return .rejected("Unknown action '\(action)'")
                }
                activity.append(.live(kind: "blink_fits_tabs", summary: "Blink: \(action)",
                                      origin: .external(clientID: "blink_fits_tabs")))
                return .applied(.init(applied: true, isBlinking: host.blink.isOn, paused: host.blink.isPaused, state: host.blink.state.rawValue))
            }
        })
    }

    /// Starts blinking `tabA` against `tabB`; why not, or nil. Nothing changes when refused.
    private func beginBlink(tabA: Int, tabB: Int, interval: Double?) -> String? {
        let host = fitsTabHost
        guard host.tabs.count >= 2 else { return "Blink needs at least 2 open FITS tabs" }
        guard host.tabs.indices.contains(tabA), host.tabs.indices.contains(tabB) else {
            return "tab index out of range 0…\(host.tabs.count - 1)"
        }
        guard tabA != tabB else { return "The two tabs to blink must differ" }
        if let interval { host.blink.interval = interval }
        if currentMode != .fitsViewer { navigateTo(.fitsViewer) }
        host.startBlink(tabA: tabA, tabB: tabB)
        return host.blink.isOn ? nil : "Blink failed to start"
    }
}
