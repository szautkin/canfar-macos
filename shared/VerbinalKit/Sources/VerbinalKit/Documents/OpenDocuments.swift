// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// The documents open in one viewer (plan 99): their order, the one in
/// front, and which were in front before it.
///
/// By identity, not position: a document closed elsewhere in the row moves
/// nothing, so nobody renumbers. It knows no view and no file; a host hears
/// of a change by watching the property it keeps this in.
public struct OpenDocuments<Document: Identifiable> {
    /// In the order they were opened, as the tabs show them.
    public private(set) var all: [Document] = []
    private var used = RecentlyUsed<Document.ID>()

    /// The first of `documents` is in front.
    public init(_ documents: [Document] = []) {
        replace(with: documents)
    }

    /// The one in front: always one of `all`, and nil only with none open.
    public var front: Document? { used.latest.flatMap(document) }
    public var frontIndex: Int? { used.latest.flatMap(index) }

    public func contains(_ id: Document.ID) -> Bool { index(of: id) != nil }

    /// Opens `document` at the end of the row, in front.
    public mutating func add(_ document: Document) {
        if !contains(document.id) { all.append(document) }
        used.use(document.id)
    }

    /// Brings one to the front; one that is not open changes nothing.
    public mutating func show(_ id: Document.ID) {
        guard contains(id) else { return }
        used.use(id)
    }

    /// Closes one. When it was in front, the one used last before it comes
    /// back; else the front stays as it is.
    public mutating func close(_ id: Document.ID) {
        all.removeAll { $0.id == id }
        used.forget(id)
    }

    /// Leaves `id` alone open.
    public mutating func closeOthers(than id: Document.ID) {
        guard contains(id) else { return }
        for document in all where document.id != id { close(document.id) }
    }

    /// Opens these instead. The one in front stays there while it is among
    /// them; those new to the row were used longest ago, the first of them last.
    public mutating func replace(with documents: [Document]) {
        let gone = all.filter { old in !documents.contains { $0.id == old.id } }
        all = documents
        for document in gone { used.forget(document.id) }
        for document in documents { used.noticed(document.id) }
    }

    /// The one `step` places after the front, round the row; nil when there
    /// is no other to go to.
    public func neighbour(_ step: Int) -> Document? {
        guard all.count > 1, let here = frontIndex else { return nil }
        let there = (here + step) % all.count
        return all[there < 0 ? there + all.count : there]
    }

    private func document(_ id: Document.ID) -> Document? { all.first { $0.id == id } }
    private func index(of id: Document.ID) -> Int? { all.firstIndex { $0.id == id } }
}

/// Things in the order they were used, the latest first: what comes back
/// when one goes.
public struct RecentlyUsed<ID: Hashable> {
    private var ids: [ID] = []

    public init() {}

    public var latest: ID? { ids.first }

    public mutating func use(_ id: ID) {
        forget(id)
        ids.insert(id, at: 0)
    }

    /// There, but not used yet: after all that were.
    public mutating func noticed(_ id: ID) {
        guard !ids.contains(id) else { return }
        ids.append(id)
    }

    public mutating func forget(_ id: ID) {
        ids.removeAll { $0 == id }
    }

    /// The one used last of those `among`.
    public func latest(where among: (ID) -> Bool) -> ID? { ids.first(where: among) }
}

/// Whoever keeps open documents, with the row by position: what the
/// assistants' tools and the tests go by. The position is read from the
/// documents each time, never kept.
@MainActor
public protocol DocumentRow: AnyObject {
    associatedtype Document: Identifiable
    var documents: OpenDocuments<Document> { get set }
}

public extension DocumentRow {
    var tabs: [Document] {
        get { documents.all }
        set { documents.replace(with: newValue) }
    }

    /// 0 with none open. A position that is not in the row changes nothing.
    var activeTabIndex: Int {
        get { documents.frontIndex ?? 0 }
        set {
            guard tabs.indices.contains(newValue) else { return }
            documents.show(tabs[newValue].id)
        }
    }
}
