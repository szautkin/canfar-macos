// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the window shows and what Settings say, as far as assistants are told its changes (plan 96
/// tier 4, D5 (a): screens and viewers, not selections, typing or scrolling). The app reads one now and
/// then; `moves` says what changed since the last.
struct AppSurface: Equatable {
    var mode: AppMode
    /// Each viewer's tabs, in order, by id; nil for an empty one, which is
    /// told as opened once a file opens in it.
    var tabs: [AppHappening.Viewer: [UUID?]]
    /// Nil: not known yet.
    var online: Bool?
    var interface: String
    /// What each section of Settings says, as one text: a change is any difference.
    var settings: [AppHappening.SettingsSection: String]

    /// What moved from `before` to here, in a fixed order: the screen, the viewers' tabs (closed, then
    /// opened), Settings, the network. Nothing without a `before`: the first look is no news.
    func moves(from before: AppSurface?) -> [AppHappening] {
        guard let before else { return [] }
        var told: [AppHappening] = []
        if mode != before.mode { told.append(.screenChanged(mode: mode)) }
        for viewer in AppHappening.Viewer.allCases {
            let was = before.tabs[viewer] ?? [], now = tabs[viewer] ?? []
            for case let tab? in was where !now.contains(tab) { told.append(.viewerClosed(viewer, tab: tab)) }
            for case let (index, tab?) in now.enumerated() where !was.contains(tab) {
                told.append(.viewerOpened(viewer, tab: tab, index: index))
            }
        }
        for section in AppHappening.SettingsSection.allCases where settings[section] != before.settings[section] {
            told.append(.settingsChanged(section))
        }
        if online != before.online || interface != before.interface {
            told.append(.networkChanged(online: online, interface: interface))
        }
        return told
    }
}

/// The surface last told, and the look for idle ends coming (plan 96 tier 4): the app's, one.
@MainActor
final class SurfaceWatch {
    var told: AppSurface?
    /// Ends with the app: it holds the app weakly.
    var ending: Task<Void, Never>?
    /// The windows' comings and goings (plan 97 tier 3).
    var window: WindowWatch?

    /// Not left to sleep out its wait; the window watch lets go by itself.
    deinit {
        ending?.cancel()
    }
}
