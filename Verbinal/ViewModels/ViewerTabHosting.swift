// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A document a viewer tab can hold (FITS image, spectral cube).
@MainActor
protocol ViewerDocument: AnyObject, Identifiable {
    /// Noun for the generic failure message ("FITS file", "cube").
    static var documentKind: String { get }
    /// Empty, opening, failed, or open (plan 38): the one place a tab's
    /// document state is kept.
    var document: Machine<DocumentMachine> { get }
    /// The file this tab shows (set when the open starts).
    var fileURL: URL? { get }
    /// Says it is opening, and which file, before it first waits.
    func open(url: URL) async
    /// Empties it: no file, nothing of one.
    func close()
}

extension ViewerDocument {
    /// True once the open produced data the viewer can show.
    var isLoaded: Bool { document.state.isOpen }

    /// An empty tab: nothing was opened in it, nor is being.
    var isBlank: Bool { fileURL == nil && !document.state.isOpening }

    /// Why the last open left no usable document, or nil when it loaded.
    var loadFailure: String? {
        if let problem = document.state.problem { return problem.message }
        return isLoaded ? nil : "\(Self.documentKind) did not load"
    }
}

/// A viewer that keeps its files in tabs, the FITS and the Cube Viewer:
/// how a file is opened and closed, once for both (plan 99). Which tab is
/// in front, and which comes back when it closes, is `OpenDocuments`'s; a
/// host does what is its own when `documents` changes.
@MainActor
protocol ViewerTabHosting: DocumentRow where Document: ViewerDocument {
    /// An empty document that tells this host what it needs to hear.
    func makeDocument() -> Document
    /// Whether there are tabs to show.
    var showsTabs: Bool { get }
}

extension ViewerTabHosting {
    var showsTabs: Bool { !tabs.isEmpty }

    // MARK: - Tabs

    @discardableResult
    func addTab() -> Document {
        let tab = makeDocument()
        documents.add(tab)
        return tab
    }

    /// New Tab: the empty tab there is already, else another.
    func newTab() {
        if let blankTab { show(blankTab) } else { addTab() }
    }

    func show(_ tab: Document) { documents.show(tab.id) }

    func closeTab(_ tab: Document) { documents.close(tab.id) }

    func closeTab(at index: Int) {
        guard tabs.indices.contains(index) else { return }
        closeTab(tabs[index])
    }

    func closeActiveTab() {
        if let front = documents.front { closeTab(front) }
    }

    /// One path per tab, index-aligned with `activeTabIndex` (a tab whose
    /// load failed still has its path; a tab never opened has "").
    var tabPaths: [String] { tabs.map { $0.fileURL?.path ?? "" } }

    // MARK: - Opening

    /// Opens `url`, in front, and waits for the load — unless a tab already
    /// shows it, loaded or still loading: that tab is focused (and awaited)
    /// instead of a duplicate being added. A tab whose open failed does not
    /// count; the file is opened afresh.
    ///
    /// It opens in the empty tab when there is one, else in a new one: an
    /// empty tab beside the one loading was a ghost of it (QA N6; the person,
    /// 2026-12-24: "Untitled" beside the file for as long as it loaded).
    ///
    /// The UI keeps a tab that failed, so its error and Retry stay in sight;
    /// assistants use `openFileDiscardingFailure(url:)`.
    @discardableResult
    func openFile(url: URL) async -> Document {
        guard let existing = tab(showing: url) else {
            let tab = blankTab ?? addTab()
            show(tab)
            await tab.open(url: url)
            return tab
        }
        show(existing)
        // Waits on the state, not a poll; a second at a time, so a cancel lands.
        while existing.document.state.isOpening, !Task.isCancelled {
            _ = await existing.document.until({ !$0.isOpening }, timeout: .seconds(1))
        }
        return existing
    }

    /// The empty tab a file opens in: the one in front, else the first.
    private var blankTab: Document? {
        if let front = documents.front, front.isBlank { return front }
        return tabs.first(where: \.isBlank)
    }

    /// The tab showing `url`, when it loaded or is loading.
    func tab(showing url: URL) -> Document? {
        let wanted = FileIdentity.key(url)
        return tabs.first { tab in
            guard let open = tab.fileURL, FileIdentity.key(open) == wanted else { return false }
            return tab.isLoaded || tab.document.state.isOpening
        }
    }

    /// Agent path: like ``openFile(url:)``, but a failed load is rolled
    /// back: its tab goes — an empty one it opened in is empty again — and
    /// the tab in front before it is there again, so a dead document never
    /// stays active.
    /// - Returns: the failure reason, or `nil` when the document loaded.
    func openFileDiscardingFailure(url: URL) async -> String? {
        let existing = tab(showing: url)
        let (before, front) = (tabs, documents.front)
        let tab = await openFile(url: url)
        guard let failure = tab.loadFailure else { return nil }
        // A tab that already showed it is the person's, and one still opening
        // (the wait was cancelled) has not failed: neither is touched.
        guard tab !== existing, !tab.document.state.isOpening else { return failure }
        guard before.contains(where: { $0 === tab }) else {
            closeTab(tab)
            return failure
        }
        // The person's empty tab. Gone to another meanwhile, they stay there.
        tab.close()
        if let front, documents.front === tab { show(front) }
        return failure
    }
}
