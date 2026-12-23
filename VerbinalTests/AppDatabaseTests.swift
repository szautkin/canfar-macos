// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import GRDB
import os.log
import VerbinalKit
@testable import Verbinal

/// Phase 1-B: the GRDB schema + migrator + external-content FTS5 over notes.
final class AppDatabaseTests: XCTestCase {

    func testMigratorCreatesExpectedTables() throws {
        let db = try AppDatabase.makeInMemory()
        let tables = try db.reader.read { d in
            try String.fetchAll(d, sql: "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")
        }
        for expected in ["observation", "note", "noteTag", "noteSearch"] {
            XCTAssertTrue(tables.contains(expected), "missing table \(expected); got \(tables)")
        }
    }

    func testNoteIsFullTextSearchableByText() throws {
        let db = try AppDatabase.makeInMemory()
        try db.writer.write { d in
            try d.execute(sql: """
                INSERT INTO note (uuid, publisherID, text, rating, tags)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: ["u1", "ivo://cadc/A", "spiral galaxy calibration frame", 4, "usable, calibration"])
        }
        // External-content FTS5: noteSearch.rowid == note.rowid (kept by synchronize).
        let hits = try db.reader.read { d in
            try String.fetchAll(d, sql: """
                SELECT note.publisherID FROM noteSearch
                JOIN note ON note.rowid = noteSearch.rowid
                WHERE noteSearch MATCH ?
                """, arguments: ["spiral"])
        }
        XCTAssertEqual(hits, ["ivo://cadc/A"], "FTS should find the note by a word in its text")
    }

    func testNoteIsFullTextSearchableByTag() throws {
        let db = try AppDatabase.makeInMemory()
        try db.writer.write { d in
            try d.execute(sql: """
                INSERT INTO note (uuid, publisherID, text, rating, tags)
                VALUES (?, ?, ?, ?, ?)
                """, arguments: ["u1", "ivo://cadc/B", "nice frame", 0, "usable, calibration"])
        }
        let hits = try db.reader.read { d in
            try String.fetchAll(d, sql: """
                SELECT note.publisherID FROM noteSearch
                JOIN note ON note.rowid = noteSearch.rowid
                WHERE noteSearch MATCH ?
                """, arguments: ["calibration"])
        }
        XCTAssertEqual(hits, ["ivo://cadc/B"], "FTS should find the note by a denormalized tag")
    }

    func testDeletingNoteCascadesTagsAndUpdatesFTS() throws {
        let db = try AppDatabase.makeInMemory()
        try db.writer.write { d in
            try d.execute(sql: "INSERT INTO note (uuid, publisherID, text, tags) VALUES (?,?,?,?)",
                          arguments: ["u1", "ivo://cadc/C", "deleteme content", "tagx"])
            try d.execute(sql: "INSERT INTO noteTag (noteUUID, tag) VALUES (?,?)", arguments: ["u1", "tagx"])
            try d.execute(sql: "DELETE FROM note WHERE uuid = ?", arguments: ["u1"])
        }
        try db.reader.read { d in
            let tagRows = try XCTUnwrap(try Int.fetchOne(d, sql: "SELECT COUNT(*) FROM noteTag"))
            XCTAssertEqual(tagRows, 0, "ON DELETE CASCADE should remove the note's tags")
            let ftsHits = try XCTUnwrap(try Int.fetchOne(d, sql: "SELECT COUNT(*) FROM noteSearch WHERE noteSearch MATCH ?",
                                                         arguments: ["deleteme"]))
            XCTAssertEqual(ftsHits, 0, "synchronize trigger should drop the deleted note from the FTS index")
        }
    }

    func testEditingNoteUpdatesFTS() throws {
        let db = try AppDatabase.makeInMemory()
        try db.writer.write { d in
            try d.execute(sql: "INSERT INTO note (uuid, publisherID, text, tags) VALUES (?,?,?,?)",
                          arguments: ["u1", "ivo://cadc/D", "before wording", "oldtag"])
            try d.execute(sql: "UPDATE note SET text = ?, tags = ? WHERE uuid = ?", arguments: ["after wording", "newtag", "u1"])
        }
        func hits(_ word: String) throws -> [String] {
            try db.reader.read { d in
                try String.fetchAll(d, sql: """
                    SELECT note.publisherID FROM noteSearch
                    JOIN note ON note.rowid = noteSearch.rowid
                    WHERE noteSearch MATCH ?
                    """, arguments: [word])
            }
        }
        XCTAssertEqual(try hits("before"), [])
        XCTAssertEqual(try hits("oldtag"), [])
        XCTAssertEqual(try hits("after"), ["ivo://cadc/D"])
        XCTAssertEqual(try hits("newtag"), ["ivo://cadc/D"])
    }

    /// The store that stands in for an unopened file says so, and takes no file's notes away.
    @MainActor
    func testTheSessionOnlyStoreLeavesTheNotesFileWhereItIs() throws {
        let fileName = "notes-\(UUID().uuidString).json"
        let legacy = DiskPersistence<[String: ObservationNote]>(subdirectory: "Verbinal", fileName: fileName,
                                                               logger: Logger(subsystem: "test", category: "test"))
        let url = try XCTUnwrap(legacy.fileURL)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertTrue(legacy.write([:]))
        let database = try AppDatabase.sessionOnly(because: "disk full")
        XCTAssertEqual(database.openFailure, "disk full")

        _ = ObservationNoteStore(database: database, legacyNotesSource: legacy)
        let records = ResearchRecords(database: database, legacy: DiskPersistence(
            subdirectory: "Verbinal", fileName: "records-\(UUID().uuidString).json",
            logger: Logger(subsystem: "test", category: "test")))

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertThrowsError(try records.moveIntoDatabase())
    }
}
