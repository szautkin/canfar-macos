// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

/// What Spec Viewer shows: the sources open in it, the one selected, and
/// how a file is being read (plan 55 tier 1). App-owned, like the other
/// viewers' models, so it survives leaving the screen and the tools steer
/// the same state the person sees.
@Observable
@MainActor
final class SpecViewerModel {
    private(set) var sources: [SpecSource] = []
    var selectedID: SpecSource.ID?
    /// The file being read now: one at a time, as the viewers do.
    let document = Machine<DocumentMachine>(.empty)
    @ObservationIgnored let recentFiles: RecentFiles
    /// Says which file a source is, for marks, projects and tools.
    @ObservationIgnored private let identity: @MainActor (URL) -> String

    /// `recentFiles` nil: the viewer's own list. (A default argument is read
    /// outside the main actor, where `RecentFiles.spectra` is not.)
    init(recentFiles: RecentFiles? = nil,
         identity: (@MainActor (URL) -> String)? = nil) {
        self.recentFiles = recentFiles ?? .spectra
        self.identity = identity ?? { FileOrigins.shared.identity(of: $0) }
    }

    var selected: SpecSource? { sources.first { $0.id == selectedID } ?? sources.first }

    /// Files Spec Viewer offers to open.
    static let fileExtensions = ["fits", "fit", "fts", "csv", "ecsv", "txt", "dat"]

    // MARK: - Opening

    /// Reads `url` off the main actor and adds what it holds; the file
    /// stays open in the viewer when it was already. Answers the source,
    /// or nil when the file holds no spectrum (the document says why).
    @discardableResult
    func open(_ url: URL) async -> SpecSource? {
        if let open = sources.first(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
            selectedID = open.id
            return open
        }
        document.send(.begin)
        document.send(.stage(String(localized: "Reading \(url.lastPathComponent)")))
        let choices = await Self.read(url)
        switch choices {
        case .failure(let problem):
            document.send(.failed(problem))
            return nil
        case .success(let choices):
            let source = SpecSource(url: url, identity: identity(url), choices: choices)
            sources.append(source)
            selectedID = source.id
            recentFiles.add(url)
            document.send(.opened)
            return source
        }
    }

    /// The spectra in the file, read where the main actor is not.
    nonisolated static func read(_ url: URL) async -> Result<[SpectrumChoice], Problem> {
        await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                return .failure(Problem(.other, String(localized: "Could not read \(url.lastPathComponent)")))
            }
            let choices = SpectrumFile.read(data: data, url: url)
            guard !choices.isEmpty else {
                return .failure(Problem(.other, String(localized: "\(url.lastPathComponent) holds no spectrum Spec Viewer can read")))
            }
            return .success(choices)
        }.value
    }

    func openRecent(_ recent: RecentFile) {
        guard let url = recentFiles.resolve(recent) else {
            document.send(.begin)
            document.send(.failed(Problem(.other, String(localized: "“\(recent.name)” is no longer available."))))
            return
        }
        Task { await open(url) }
    }

    #if os(macOS)
    func openWithPicker() async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = Self.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = String(localized: "Choose a spectrum: a FITS file, or a CSV or ECSV table")
        guard await UIPresentations.shared.runModal(panel, "Open Spectrum") == .OK, let url = panel.url else { return }
        await open(url)
    }
    #endif

    // MARK: - Sources

    /// Shows another of a source's spectra (an ESPaDOnS variant).
    func choose(_ choiceID: String, of sourceID: SpecSource.ID) {
        guard let index = sources.firstIndex(where: { $0.id == sourceID }),
              sources[index].choices.contains(where: { $0.id == choiceID }) else { return }
        sources[index].chosen = choiceID
    }

    func close(_ sourceID: SpecSource.ID) {
        sources.removeAll { $0.id == sourceID }
        if selectedID == sourceID { selectedID = sources.last?.id }
        if sources.isEmpty { document.send(.close) }
    }
}
