// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import GRDB
import VerbinalKit
@testable import Verbinal

/// Research's records, notes and Move To where a change must not lose a file,
/// a note or the truth of where a file is.
@MainActor
final class ResearchReviewFixTests: XCTestCase {

    private func record(localPath: String = "", files: [KeptFile]? = nil, storagePath: String? = nil) -> DownloadedObservation {
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/CFHT?1/1p", collection: "CFHT", observationID: "1",
                                           targetName: "M31", instrument: "", filter: "", ra: "", dec: "", startDate: "",
                                           calLevel: "2", localPath: localPath)
        record.files = files
        record.storagePath = storagePath
        return record
    }

    private func kept(_ name: String, localPath: String = "/x/", storagePath: String? = nil) -> KeptFile {
        KeptFile(name: name, localPath: localPath.isEmpty ? "" : localPath + name, downloadedAt: Date(), storagePath: storagePath)
    }

    /// A download that finishes keeps the files and the storage copy the record gained while it ran.
    func testADownloadKeepsWhatTheRecordGainedWhileItRan() {
        let store = ObservationStore(fileName: "review-\(UUID().uuidString).json", spotlight: nil, changes: ChangeLog())
        store.save(record(files: [kept("1_x1d.fits")], storagePath: "Verbinal-Results/research/1p.fits"))
        _ = DownloadObservationApplier.keep(record(localPath: "/x/1p.fits"), in: store)
        XCTAssertEqual(store.observations.first?.keptFiles.map(\.name), ["1_x1d.fits"])
        XCTAssertEqual(store.observations.first?.storagePath, "Verbinal-Results/research/1p.fits")
    }

    /// One name is one file: a storage-only entry becomes the main file's copy there.
    func testTheMainFileIsNotListedTwice() {
        let merged = record(localPath: "/x/1p.fits", files: [kept("1p.fits", localPath: "", storagePath: "r/1p.fits")])
            .mergingStorageTwin()
        XCTAssertEqual(merged.allFiles.map(\.name), ["1p.fits"])
        XCTAssertEqual(merged.storagePath, "r/1p.fits")
        XCTAssertNil(merged.anyFile(named: ""))
    }

    /// The copy in storage is never removed when the one on this Mac is gone.
    func testAFileGoneFromThisMacIsNeverRemovedFromStorage() {
        let file = MoveToPlan.File(name: "a.fits", size: 1, places: FilePlaces(onMac: true, inStorage: true), onMacReadable: false)
        let keepOnly = MoveToPlan(files: [file], signedIn: true, to: .mac)
        XCTAssertFalse(keepOnly.removes)
        XCTAssertFalse(keepOnly.canRun)
        let move = MoveToPlan(files: [file], signedIn: true, to: .mac, keepCopy: false, keepOnly: false)
        XCTAssertFalse(move.removes)
        let copy = MoveToPlan(files: [file], signedIn: true, to: .mac, keepOnly: false)
        XCTAssertEqual(copy.rows.first?.step, .copy(to: .mac))
        let nowhere = MoveToPlan.File(name: "b.fits", size: 1, places: FilePlaces(onMac: false, inStorage: false))
        XCTAssertEqual(MoveToPlan(files: [nowhere], signedIn: true, to: .storage).rows.first?.held, .notOnMac)
    }

    func testBulkNotesAreSavedAllOrNone() async throws {
        let db = try AppDatabase.makeInMemory()
        let store = ObservationNoteStore(database: db, legacyNotesSource: nil, changes: ChangeLog())
        try await db.writer.write { d in
            try d.execute(sql: "CREATE TRIGGER refuse BEFORE INSERT ON note WHEN NEW.publisherID = 'ivo://b' BEGIN SELECT RAISE(ABORT, 'no'); END")
        }
        let activity = activityStore()
        let items = ["ivo://a", "ivo://b"].map { UpdateObservationNoteTool.Payload(publisherID: $0, text: "t", rating: nil, tags: nil) }
        let proposal = PendingProposal(toolName: "bulk_update_observation_notes", kind: "bulk_update_observation_notes",
                                       summary: "s", payload: try JSONEncoder().encode(BulkUpdateObservationNotesTool.Payload(items: items)),
                                       origin: .external(clientID: "t"))
        do {
            try await BulkUpdateObservationNotesApplier(store: store, activity: activity).apply(proposal)
            XCTFail("one note could not be written")
        } catch {
            XCTAssertTrue(error is ProposalApplyError, "\(error)")
        }
        store.reload()
        XCTAssertNil(store.note(for: "ivo://a"))
        XCTAssertEqual(ObservationNote.cleaned(["calib, calib", "calib", "sky"]), ["calib", "sky"])
    }

    private func proposal(_ kind: String, _ payload: some Encodable) throws -> PendingProposal {
        PendingProposal(toolName: kind, kind: kind, summary: "s", payload: try JSONEncoder().encode(payload),
                        origin: .external(clientID: "t"))
    }

    private func activityStore() -> AgentActivityStore {
        AgentActivityStore(fileName: "review-activity-\(UUID().uuidString).json")
    }

    private func store() -> ObservationStore {
        ObservationStore(fileName: "review-\(UUID().uuidString).json", spotlight: nil, changes: ChangeLog())
    }

    func testADownloadKeepsThePublisherIDTrimmed() throws {
        let payload = try DownloadObservationTool.payload(try JSONDecoder().decode(
            DownloadObservationTool.Args.self, from: Data(#"{"publisher_id":"  ivo://cadc.nrc.ca/CFHT?1/1p\n"}"#.utf8)))
        XCTAssertEqual(payload.publisherID, "ivo://cadc.nrc.ca/CFHT?1/1p")
    }

    func testABatchThatFailsWhollyIsNotLoggedAsApplied() async throws {
        defer { MockURLProtocol.requestHandler = nil }
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data())
        }
        let session = MockURLProtocol.mockSession()
        let service = DownloadService(session: session, caom2: CAOM2Service(session: session), tasks: TaskRegistry(), changes: ChangeLog())
        let store = store()
        let activity = activityStore()
        let applier = DownloadObservationsBulkApplier(downloadService: service, observationStore: store,
                                                      files: ResearchFiles(store: store, downloads: service), activity: activity)
        let item = try DownloadObservationTool.payload(try JSONDecoder().decode(
            DownloadObservationTool.Args.self, from: Data(#"{"publisher_id":"ivo://cadc.nrc.ca/CFHT?1/1p"}"#.utf8)))
        do {
            try await applier.apply(try proposal("download_observations_bulk", DownloadObservationsBulkTool.Payload(items: [item])))
            XCTFail("nothing came down")
        } catch {}
        XCTAssertTrue(activity.entries.isEmpty)
    }

    func testADeleteThatFailsPartwayKeepsTheRecordWithWhatIsLeft() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("review-\(UUID().uuidString)")
        let open = root.appendingPathComponent("open"), locked = root.appendingPathComponent("locked")
        for folder in [open, locked] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let main = open.appendingPathComponent("1p.fits"), other = locked.appendingPathComponent("1_x1d.fits")
        for url in [main, other] { try Data("SIMPLE  =".utf8).write(to: url) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? FileManager.default.removeItem(at: root)
        }
        let store = store()
        let kept = store.save(record(localPath: main.path,
                                     files: [KeptFile(name: "1_x1d.fits", localPath: other.path, downloadedAt: Date())]))
        let applier = DeleteDownloadedObservationApplier(
            store: store, downloadService: DownloadService(session: MockURLProtocol.mockSession(), tasks: TaskRegistry(), changes: ChangeLog()),
            activity: activityStore())
        do {
            try await applier.apply(try proposal("delete_downloaded_observation",
                                                 DeleteDownloadedObservationTool.Payload(id: kept.id.uuidString, deleteFile: true)))
            XCTFail("one file cannot be deleted")
        } catch {}
        let left = try XCTUnwrap(store.observations.first)
        XCTAssertFalse(left.hasMainFile, "it was deleted, so it is not claimed")
        XCTAssertEqual(left.keptFiles.map(\.name), ["1_x1d.fits"])
    }

    func testAFileWithAProblemOrOnlyInStorageIsListedSo() async throws {
        var out = DownloadedObservationOut(id: "1", publisherID: "p", collection: "c", observationID: "o", targetName: "",
                                           instrument: "", filter: "", calLevel: "", localPath: "", fileExists: false,
                                           fileSize: nil, downloadedAt: Date())
        out.files = [FileOut(name: "a.fits", localPath: "/x/a.fits", fileExists: true, size: 0, downloadedAtISO: "",
                             places: "mac", fileProblem: "empty")]
        let entry = [out]
        let listed = try await ListDownloadedObservationsTool(snapshot: { entry }).handle(
            .init(), context: AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                            budget: ProposalBudget(limit: 1)))
        XCTAssertEqual(listed.entries.first?.downloaded, false)
    }

    func testAnotherChoiceTriesARefusedFileAgain() {
        let store = store()
        let kept = store.save(record(localPath: "/x/1p.fits"))
        let downloads = DownloadService(session: MockURLProtocol.mockSession(), tasks: TaskRegistry(), changes: ChangeLog())
        let model = MoveToModel(record: kept, transfer: ResearchFileTransfer(store: store, files: ResearchFiles(store: store, downloads: downloads), downloads: downloads,
                                                                      changes: ChangeLog()),
                                store: store)
        model.plan.refused = ["1p.fits": "no"]
        model.plan.to = model.plan.to == .mac ? .storage : .mac
        XCTAssertTrue(model.plan.refused.isEmpty)
    }

    func testABlankFileIsRefusedNotTakenForTheMainOne() async {
        XCTAssertThrowsError(try ResearchFileTransferTools.namedFile("   "))
        XCTAssertThrowsError(try ExportResearchBundleTool.modules(["all", "typo"]))
    }
}
