// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

@MainActor
final class ObservationStoreTests: XCTestCase {

    private func makeStore() -> ObservationStore {
        // Disable Spotlight so the test suite never touches the real index.
        ObservationStore(fileName: temporaryStoreName("observations"), spotlight: nil)
    }

    private func makeObservation(
        publisherID: String = "ivo://cadc.nrc.ca/JWST?obs1/prod1",
        collection: String = "JWST",
        target: String = "M31"
    ) -> DownloadedObservation {
        DownloadedObservation(
            publisherID: publisherID,
            collection: collection,
            observationID: "obs1",
            targetName: target,
            instrument: "NIRCam",
            filter: "F200W",
            ra: "10.68",
            dec: "41.27",
            startDate: "59000.0",
            calLevel: "2",
            localPath: "\(collection)/prod1"
        )
    }

    /// Plan 15 O4 (QA L9): newest first, and a re-download comes to the top.
    func testResearchIsNewestFirst() {
        let store = makeStore()
        var old = makeObservation(publisherID: "ivo://cadc.nrc.ca/A?1/1", collection: "A")
        old.downloadedAt = Date(timeIntervalSince1970: 100)
        var older = makeObservation(publisherID: "ivo://cadc.nrc.ca/B?1/1", collection: "B")
        older.downloadedAt = Date(timeIntervalSince1970: 50)
        store.save(older)
        store.save(old)
        var new = makeObservation(publisherID: "ivo://cadc.nrc.ca/C?1/1", collection: "C")
        new.downloadedAt = Date(timeIntervalSince1970: 200)
        store.save(new)
        XCTAssertEqual(store.observations.map(\.collection), ["C", "A", "B"])

        older.downloadedAt = Date(timeIntervalSince1970: 300)
        store.save(older)
        XCTAssertEqual(store.observations.map(\.collection), ["B", "C", "A"], "downloaded again, at the top")
    }

    func testSaveAndRetrieve() {
        let store = makeStore()
        let obs = makeObservation()
        store.save(obs)

        XCTAssertEqual(store.observations.count, 1)
        XCTAssertEqual(store.observations[0].publisherID, "ivo://cadc.nrc.ca/JWST?obs1/prod1")
        XCTAssertEqual(store.observations[0].collection, "JWST")
        XCTAssertEqual(store.observations[0].targetName, "M31")
    }

    // MARK: - Bookmark sandbox compatibility

    func testBookmarkDataDefaultsToNil() {
        // Legacy callers and the existing test fixture don't pass a bookmark —
        // the field must default to nil so the memberwise init keeps working.
        let obs = makeObservation()
        XCTAssertNil(obs.bookmarkData)
    }

    func testBookmarkDataRoundTripsThroughCodable() throws {
        // The bookmark blob is just `Data` from the system; a synthetic
        // payload is enough to verify the Codable wiring without depending
        // on a real filesystem URL.
        let bookmark = Data([0x42, 0x4F, 0x4F, 0x4B, 0xCA, 0xFE])
        var obs = makeObservation()
        obs.bookmarkData = bookmark

        let encoded = try JSONEncoder().encode(obs)
        let decoded = try JSONDecoder().decode(DownloadedObservation.self, from: encoded)
        XCTAssertEqual(decoded.bookmarkData, bookmark)
    }

    func testLegacyJSONWithoutBookmarkDecodes() throws {
        // Files saved before the bookmarkData field existed must still
        // decode cleanly. Codable's default behaviour synthesises `nil`
        // for missing optional keys; this test pins that contract so a
        // future refactor can't accidentally break compatibility.
        let legacy: [String: Any] = [
            "id": UUID().uuidString,
            "publisherID": "ivo://cadc.nrc.ca/JWST?legacy",
            "collection": "JWST",
            "observationID": "legacy",
            "targetName": "Legacy",
            "instrument": "NIRCam",
            "filter": "F200W",
            "ra": "10.0",
            "dec": "20.0",
            "startDate": "59000.0",
            "calLevel": "2",
            "localPath": "JWST/legacy",
            "downloadedAt": "2024-05-06T07:08:09Z",
        ]
        let data = try JSONSerialization.data(withJSONObject: legacy)
        // As the file is read: ISO 8601 dates.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(DownloadedObservation.self, from: data)
        XCTAssertNil(decoded.bookmarkData)
        XCTAssertEqual(decoded.publisherID, "ivo://cadc.nrc.ca/JWST?legacy")
        XCTAssertEqual(decoded.observationID, "legacy")
        XCTAssertEqual(decoded.targetName, "Legacy")
        XCTAssertEqual(decoded.localPath, "JWST/legacy")
        XCTAssertEqual(decoded.downloadedAt, Date(timeIntervalSince1970: 1_714_979_289))
    }

    func testRemove() {
        let store = makeStore()
        var a = makeObservation(publisherID: "ivo://a", collection: "A")
        a.downloadedAt = Date(timeIntervalSince1970: 100)
        var b = makeObservation(publisherID: "ivo://b", collection: "B")
        b.downloadedAt = Date(timeIntervalSince1970: 200)
        store.save(a)
        store.save(b)
        XCTAssertEqual(store.observations.count, 2)

        store.remove(store.observations[0])
        XCTAssertEqual(store.observations.count, 1)
        XCTAssertEqual(store.observations[0].collection, "A")
    }

    func testClear() {
        let store = makeStore()
        store.save(makeObservation())
        store.save(makeObservation(publisherID: "ivo://other"))
        store.clear()
        XCTAssertEqual(store.observations.count, 0)
    }

    func testDeduplicateByPublisherID() {
        let store = makeStore()
        store.save(makeObservation(publisherID: "ivo://same", target: "M31"))
        store.save(makeObservation(publisherID: "ivo://same", target: "M51"))

        XCTAssertEqual(store.observations.count, 1)
        XCTAssertEqual(store.observations[0].targetName, "M51", "Should update to latest")
    }

    func testContains() {
        let store = makeStore()
        store.save(makeObservation(publisherID: "ivo://test"))

        XCTAssertTrue(store.contains(publisherID: "ivo://test"))
        XCTAssertFalse(store.contains(publisherID: "ivo://other"))
    }

    func testDiskPersistence() {
        let fileName = temporaryStoreName("observations-persist")

        let store1 = ObservationStore(fileName: fileName, spotlight: nil)
        store1.save(makeObservation(publisherID: "ivo://persist", target: "Persisted"))

        // Nothing is pruned on load, though its file is not there.
        let store2 = ObservationStore(fileName: fileName, spotlight: nil)
        XCTAssertEqual(store2.observations.count, 1)
        XCTAssertEqual(store2.observations.first?.publisherID, "ivo://persist")
        XCTAssertEqual(store2.observations.first?.targetName, "Persisted")
    }

    func testObservationLookupReloadsFromDiskOnMiss() {
        let fileName = temporaryStoreName("observations")
        let stale = ObservationStore(fileName: fileName, spotlight: nil)
        XCTAssertTrue(stale.observations.isEmpty)

        let writer = ObservationStore(fileName: fileName, spotlight: nil)
        let obs = makeObservation(publisherID: "ivo://cadc.nrc.ca/CFHT?reload")
        writer.save(obs)

        XCTAssertEqual(stale.observation(id: obs.id)?.publisherID, obs.publisherID)
    }

    func testObservationMatchingAcceptsHyphenlessUUIDAndUniquePrefix() {
        let store = makeStore()
        let obs = makeObservation(publisherID: "ivo://cadc.nrc.ca/CFHT?prefix")
        store.save(obs)
        let compact = obs.id.uuidString.replacingOccurrences(of: "-", with: "")
        XCTAssertEqual(store.observation(matching: compact)?.id, obs.id)
        XCTAssertEqual(store.observation(matching: String(compact.prefix(8)))?.id, obs.id)
        XCTAssertEqual(store.observation(matching: "  \(obs.id.uuidString)  ")?.id, obs.id)
        XCTAssertNil(store.observation(matching: "not-an-id"))
    }

    func testFileExistsFollowsTildeAndExistingPath() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("verbinal-obs-\(UUID().uuidString).fits")
        FileManager.default.createFile(atPath: url.path, contents: Data([0x53]), attributes: nil)
        defer { try? FileManager.default.removeItem(at: url) }
        var obs = makeObservation()
        obs.localPath = url.path
        XCTAssertTrue(obs.fileExists)
        XCTAssertEqual(obs.resolvedReadableURL?.standardizedFileURL.path, url.standardizedFileURL.path)
        // "~" is the person's home, not the sandbox's.
        XCTAssertEqual(LocalFolderAccessStore.expandedPath("~/x.fits"),
                       LocalFolderAccessStore.realUserHome().appendingPathComponent("x.fits").path)
        obs.localPath = "/tmp/verbinal-missing-\(UUID().uuidString).fits"
        XCTAssertFalse(obs.fileExists)
    }
}
