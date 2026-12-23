// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

/// One note a publisher ID, in one sync item.
@MainActor
final class ResearchSyncNoteTests: XCTestCase {

    private func make() throws -> (ResearchSyncAdapter, ObservationStore, ObservationNoteStore) {
        let database = try AppDatabase.makeInMemory()
        let store = ObservationStore(fileName: "sync-note-\(UUID().uuidString).json", spotlight: nil, changes: ChangeLog(),
                                     database: database)
        addTeardownBlock { @MainActor in store.clear() }
        let notes = ObservationNoteStore(database: database, legacyNotesSource: nil, changes: ChangeLog())
        return (ResearchSyncAdapter(store: store, notes: notes), store, notes)
    }

    private func record(cutout: Bool) -> DownloadedObservation {
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/CFHT?1", collection: "CFHT",
                                           observationID: "1", targetName: "", instrument: "", filter: "",
                                           ra: "", dec: "", startDate: "", calLevel: "", localPath: "")
        if cutout { record.cutout = CutoutSpec(artifactID: "cadc:CFHT/1.fits", cutBy: .soda) }
        return record
    }

    func testOnlyTheWholeObservationCarriesTheNote() async throws {
        let (sync, store, notes) = try make()
        store.save(record(cutout: false))
        store.save(record(cutout: true))
        notes.save(ObservationNote(publisherID: record(cutout: false).publisherID, text: "mine"))

        let items = await sync.items()
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.compactMap(\.note).count, 1)
        XCTAssertNil(items.first { $0.details.cutout != nil }?.note)

        // An old copy of the cutout's item does not bring back what was said before.
        var stale = try XCTUnwrap(items.first { $0.details.cutout != nil })
        stale.note = .init(text: "old", rating: 0, tags: [])
        await sync.apply(stale)
        XCTAssertEqual(notes.note(for: record(cutout: false).publisherID)?.text, "mine")
    }

    func testAnAppliedNoteKeepsWhenItWasChanged() async throws {
        let (sync, store, notes) = try make()
        store.save(record(cutout: false))
        var item = try await XCTUnwrapFirst(sync.items())
        item.note = .init(text: "from elsewhere", rating: 0, tags: [])
        item.changedAt = Date(timeIntervalSince1970: 1_700_000_000)
        await sync.apply(item)
        XCTAssertEqual(notes.note(for: item.details.publisherID)?.modifiedAt, item.changedAt)
    }

    private func XCTUnwrapFirst(_ items: [ResearchItem]) throws -> ResearchItem {
        try XCTUnwrap(items.first)
    }
}
