// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
@testable import Verbinal

/// The one Research record the sync's tests keep on two devices, and a VOSpace that keeps them.
enum SyncFixtures {
    static let key = "ivo://cadc.nrc.ca/CFHT?1525350/1525350p"
    static var path: String { ".verbinal/research/" + ResearchItem.fileName(for: key) }

    static func remote() async -> StorageSyncTests.FakeVOSpace {
        let remote = StorageSyncTests.FakeVOSpace()
        let manifest = #"{ "format": "verbinal.vospace-manifest", "version": 1, "kinds": { "research": { "folder": ".verbinal/research", "format": 1, "since": "2026-10-17T12:00:00Z" } } }"#
        await remote.put(StorageManifest.path, Data(manifest.utf8))
        return remote
    }

    static func item(note: String = "first", rating: Int = 3, tags: [String] = ["usable"], target: String = "M31",
                     at seconds: TimeInterval = 100) -> ResearchItem {
        ResearchItem(recordKey: key, changedAt: Date(timeIntervalSince1970: seconds),
                     details: .init(publisherID: key, collection: "CFHT", observationID: "1525350", targetName: target,
                                    instrument: "MegaPrime", filter: "r", ra: "", dec: "", startDate: "", calLevel: "2"),
                     note: .init(text: note, rating: rating, tags: tags))
    }
}
