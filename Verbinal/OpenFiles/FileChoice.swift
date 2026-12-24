// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// How a viewer's Open asks for files on this Mac.
@MainActor
struct FileChoice {
    /// The panel's name: its button `opens` it by this name.
    let name: String
    var title: String?
    let message: String
    let types: [UTType]

    static var fits: FileChoice { FileChoice(name: "Open FITS File", title: String(localized: "Open FITS File"),
                                 // The message names them: macOS has no type for FITS.
                                 message: String(localized: "Select a FITS file (.fits, .fit, .fts, .fz, .fits.gz)"),
                                 types: [.data]) }
    static var cube: FileChoice { FileChoice(name: "Open Cube", message: String(localized: "Choose a FITS spectral cube"),
                                 // gz: a .fits.gz (QA 76 V2)
                                 types: ["fits", "fit", "fts", "gz"].compactMap { UTType(filenameExtension: $0) }) }

    /// The files the person chose, none when they cancelled.
    func ask() async -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = types
        if let title { panel.title = title }
        panel.message = message
        return await UIPresentations.shared.runModal(panel, name) == .OK ? panel.urls : []
    }
}

extension ViewerTabHosting {
    /// Each file in a tab of its own, one after another; the last is in front.
    func openFiles(_ urls: [URL]) async {
        for url in urls { await openFile(url: url) }
    }
}

extension View {
    /// Files dropped here open as the viewer's Open would.
    func opensDroppedFiles(_ open: @escaping @MainActor ([URL]) async -> Void) -> some View {
        dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            Task { await open(files) }
            return true
        }
    }
}
