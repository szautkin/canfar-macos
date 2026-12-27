// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the tabs are called: each its file's name, and of several files of
/// one name, the folder too that tells them apart — `image.fits — night1`.
@MainActor
enum TabNames {
    /// One name per tab, in their order; a tab with no file is "Untitled".
    static func names(of files: [URL?]) -> [String] {
        let places = files.map { $0.map(FileOrigins.shared.place(of:)) }
        let sharing = Dictionary(grouping: Set(places.compactMap { $0 }), by: name)
        return places.map { place in
            guard let place else { return String(localized: "Untitled") }
            let title = name(of: place)
            guard let alike = sharing[title], alike.count > 1 else { return title }
            return "\(title) — \(folder(telling: place, among: alike))"
        }
    }

    private static func name(of place: String) -> String { (place as NSString).lastPathComponent }

    /// The nearest folder above `place` whose name no other of them has at
    /// that height; its whole path when no one folder does.
    private static func folder(telling place: String, among alike: [String]) -> String {
        let path = { (place: String) in (place as NSString).deletingLastPathComponent }
        let folders = { (place: String) in Array((path(place) as NSString).pathComponents.reversed()) }
        let own = folders(place)
        let others = alike.filter { $0 != place }.map(folders)
        let height = own.indices.first { height in
            others.allSatisfy { height >= $0.count || $0[height] != own[height] }
        }
        return height.map { own[$0] } ?? path(place)
    }
}

extension ViewerTabHosting {
    var tabNames: [String] { TabNames.names(of: tabs.map(\.fileURL)) }
}
