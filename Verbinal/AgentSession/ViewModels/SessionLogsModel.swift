// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers

/// The person's Session Logs: the list, one session's lines, export and
/// delete (plan 23 L4) — over the same reader, store and writer as the
/// assistant's tools.
@Observable
@MainActor
final class SessionLogsModel: Identifiable {
    /// Which entries the lines show.
    enum Show: String, CaseIterable, Identifiable {
        case all, actions, failures, decisions, calls
        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: String(localized: "All")
            case .actions: String(localized: "Changes")
            case .failures: String(localized: "Failures")
            case .decisions: String(localized: "Decisions")
            case .calls: String(localized: "Calls")
            }
        }
    }

    private let query: SessionLogQuery
    private(set) var logs: [StoredSessionLog] = []
    private(set) var open: Set<UUID> = []
    var selection: Set<UUID> = [] {
        didSet {
            guard selection != oldValue else { return }
            Task { await loadSelected() }
        }
    }
    private(set) var header: SessionLogHeader?
    private(set) var entries: [SessionLogEntry] = [] {
        didSet { refold() }
    }
    var show: Show = .all {
        didSet { refold() }
    }
    /// The lines, as the tools fold and filter them.
    private(set) var shown: [SessionLogEntry] = []
    /// What the last export or delete came to.
    private(set) var message: String?

    /// Whose sessions the person may end (plan 34 S); nil offers none.
    private let approvals: SessionApprovals?

    init(query: SessionLogQuery, approvals: SessionApprovals? = nil) {
        self.query = query
        self.approvals = approvals
    }

    /// The sessions allowed now.
    var allowed: Set<UUID> { approvals?.allowedSessions ?? [] }

    /// One allowed session selected: the person may end it.
    var canEndSelection: Bool { selection.count == 1 && selection.isSubset(of: allowed) }

    /// Ends the selected session: its assistant's next call is refused until
    /// the person allows it again.
    func endSelection() {
        guard canEndSelection, let session = selection.first else { return }
        approvals?.end(session, .byPerson)
        message = String(localized: "Ended the session.")
    }

    var totalBytes: Int { logs.map(\.bytes).reduce(0, +) }

    private func refold() {
        let folded = SessionLogQuery.folded(entries)
        shown = show == .all ? folded : SessionLogQuery.filter(folded, .init(only: show.rawValue))
    }

    /// Only closed sessions can be deleted.
    var canDeleteSelection: Bool { !selection.isEmpty && selection.isDisjoint(with: open) }
    var closedCount: Int { logs.filter { !open.contains($0.header.session) }.count }

    func reload() async {
        open = await query.hub.openSessions
        logs = await Self.list(query.store)
        selection = selection.filter { id in logs.contains { $0.header.session == id } }
        await loadSelected()
    }

    private func loadSelected() async {
        guard selection.count == 1, let id = selection.first else {
            header = nil
            entries = []
            return
        }
        let log = await query.log(of: id)
        // Another session may be selected by now: its own load shows it.
        guard selection == [id] else { return }
        header = log?.header
        entries = log?.entries ?? []
    }

    // The files are read, written and removed off the main actor.

    nonisolated private static func list(_ store: SessionLogStore) async -> [StoredSessionLog] {
        store.list()
    }

    nonisolated private static func remove(_ ids: Set<UUID>, open: Set<UUID>, from store: SessionLogStore) async -> [UUID] {
        store.delete(ids, open: open)
    }

    nonisolated private static func write(_ logs: [SessionLogExport.Log], as format: SessionLogExport.Format, to url: URL) async throws {
        try SessionLogExport.write(logs, as: format, to: url)
    }

    // MARK: - Export

    /// Asks where, then writes the selected logs — or all, when none is selected.
    func export(as format: SessionLogExport.Format) async {
        let ids = selection.isEmpty ? logs.map(\.header.session) : logs.map(\.header.session).filter(selection.contains)
        guard !ids.isEmpty else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(SessionLogExport.name(for: ids.count)).\(format.fileExtension)"
        panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .plainText]
        guard await UIPresentations.shared.runModal(panel, "Export Session Logs") == .OK, let url = panel.url else { return }
        var picked: [SessionLogExport.Log] = []
        for id in ids {
            if let log = await query.log(of: id) { picked.append((log.header, log.entries)) }
        }
        do {
            try await Self.write(picked, as: format, to: url)
            message = String(localized: "Exported \(picked.count) session logs to \(url.lastPathComponent).")
        } catch {
            message = String(localized: "Could not export: \(error.localizedDescription)")
        }
    }

    // MARK: - Delete

    func deleteSelection() async {
        await delete(selection)
    }

    func deleteAllClosed() async {
        await delete(Set(logs.map(\.header.session)))
    }

    private func delete(_ ids: Set<UUID>) async {
        let open = await query.hub.openSessions
        let deleted = await Self.remove(ids, open: open, from: query.store)
        message = String(localized: "Deleted \(deleted.count) session logs.")
        selection = []
        await reload()
    }

    func showInFinder() {
        let selected = logs.filter { selection.contains($0.header.session) }.map(\.url)
        NSWorkspace.shared.activateFileViewerSelecting(selected.isEmpty ? [logs.first?.url ?? query.store.directory] : selected)
    }
}
