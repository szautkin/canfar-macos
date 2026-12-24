// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import VerbinalKit
import MCPCore

/// Tools for the window and for whichever viewer's tabs.
extension AppState {
    /// `capture_view`: the front window — its sheet when one is open — as on screen.
    func makeCaptureViewTool() -> ViewerImageTool {
        ViewerImageTool.window { @MainActor [weak self] maxSide in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            guard let front = WindowCapture.frontWindow else {
                throw ToolFailureReason.notOpen("No Verbinal window is showing to capture")
            }
            let shown = WindowCapture.shown(front)
            guard let seen = await WindowCapture.seen(front, maxSide: maxSide), let view = seen.window.contentView else {
                throw ToolFailureReason.notOpen("No Verbinal window is showing to capture")
            }
            return ViewerPicture(image: seen.image, caption: [
                "window": .string(shown.title.isEmpty ? front.title : shown.title),
                "points": .object(["width": .double(view.bounds.width), "height": .double(view.bounds.height)]),
                "mode": .string(self.currentMode.key),
                "drawnBy": .string(seen.byScreen ? "screen" : "layers"),
                "hints": .bool(seen.hints),
            ])
        }
    }

    func makeListOpenTabsTool() -> ListOpenTabsTool {
        ListOpenTabsTool(snapshot: { [weak self] in
            guard let self else {
                return ListOpenTabsTool.Output(
                    fitsTabs: [], activeFITSTabIndex: nil, cubeOpen: false, cubeFileName: nil,
                    cubeTabs: [], activeCubeTabIndex: nil)
            }
            return await MainActor.run {
                let host = self.fitsTabHost
                let cube = self.cubeViewer
                return ListOpenTabsTool.Output(
                    fitsTabs: Self.openTabs(of: host),
                    activeFITSTabIndex: host.tabs.isEmpty ? nil : host.activeTabIndex,
                    cubeOpen: cube.hasData,
                    cubeFileName: cube.hasData ? cube.fileName : nil,
                    cubeTabs: Self.openTabs(of: self.cubeTabHost),
                    activeCubeTabIndex: self.cubeTabHost.activeTabIndex)
            }
        })
    }

    func makeCloseTabTool() -> LiveActionTool<ViewerTabActions.CloseArgs> {
        let activity = agentsService.activityStore
        return ViewerTabActions.closeTab { [weak self] args in
            guard let self else { return "App state unavailable" }
            return await MainActor.run {
                let reason: String?
                switch args.kind {
                case "fits": reason = Self.closeTab(in: self.fitsTabHost, at: args.index)
                case "cube": reason = Self.closeTab(in: self.cubeTabHost, at: args.index)
                default: return "kind must be \"fits\" or \"cube\""
                }
                if reason == nil {
                    activity.append(.live(kind: "close_tab", summary: "Closed a \(args.kind) tab",
                                          origin: .external(clientID: "close_tab")))
                }
                return reason
            }
        }
    }

    /// One entry per tab, index-aligned; a tab nothing was opened in has no path and no identity.
    @MainActor
    private static func openTabs<Host: ViewerTabHosting>(of host: Host) -> [ListOpenTabsTool.Output.Tab] {
        host.tabs.enumerated().map { index, tab in
            .init(index: index, path: tab.fileURL?.path ?? "",
                  identity: tab.fileURL.flatMap { FileOrigins.shared.sharedIdentity(of: $0) },
                  isActive: index == host.activeTabIndex,
                  state: tab.document.state.stateName, problem: tab.document.state.problem?.message)
        }
    }

    /// Closes the tab at `index` (or the active one); why not, or nil. By the tab: a last cube closed is a new, empty tab.
    @MainActor
    private static func closeTab<Host: ViewerTabHosting>(in host: Host, at index: Int?) -> String? {
        let target = index ?? host.activeTabIndex
        guard host.tabs.indices.contains(target) else {
            return host.tabs.isEmpty ? "No tabs are open" : "No tab \(target) — list_open_tabs gives 0…\(host.tabs.count - 1)"
        }
        let closing = host.tabs[target]
        host.closeTab(at: target)
        return host.tabs.contains { $0 === closing } ? "That tab is empty: the Cube Viewer keeps one, with nothing open in it" : nil
    }
}
