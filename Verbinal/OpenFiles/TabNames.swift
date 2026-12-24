// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the tabs are called: each its file's name, and of several files of
/// one name, the folder too that tells them apart — `image.fits — night1`.
enum TabNames {
    /// One name per tab, in their order; a tab with no file is "Untitled".
    static func names(of files: [URL?]) -> [String] {
        let paths = files.map { $0?.standardizedFileURL }
        let sharing = Dictionary(grouping: Set(paths.compactMap { $0 }), by: \.lastPathComponent)
        return paths.map { file in
            guard let file else { return String(localized: "Untitled") }
            let name = file.lastPathComponent
            guard let alike = sharing[name], alike.count > 1 else { return name }
            return "\(name) — \(folder(telling: file, among: alike))"
        }
    }

    /// The nearest folder above `file` whose name no other of them has at
    /// that height; its whole path when no one folder does.
    private static func folder(telling file: URL, among alike: [URL]) -> String {
        let folders = { (url: URL) in Array(url.deletingLastPathComponent().pathComponents.reversed()) }
        let own = folders(file)
        let others = alike.filter { $0 != file }.map(folders)
        let height = own.indices.first { height in
            others.allSatisfy { height >= $0.count || $0[height] != own[height] }
        }
        return height.map { own[$0] } ?? file.deletingLastPathComponent().path
    }
}

extension ViewerTabHosting {
    var tabNames: [String] { TabNames.names(of: tabs.map(\.fileURL)) }
}
