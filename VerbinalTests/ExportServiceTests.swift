// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal
import VerbinalKit

@MainActor
final class ExportServiceTests: XCTestCase {

    // MARK: - Test helpers

    /// A folder of this test's own, removed when it ends.
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("verbinal-export-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func makeObservationStore() -> ObservationStore {
        ObservationStore(fileName: temporaryStoreName("export-obs"), spotlight: nil)
    }

    private func makeNoteStore() throws -> ObservationNoteStore {
        ObservationNoteStore(database: try AppDatabase.makeInMemory(), legacyNotesSource: nil)
    }

    private func makeSavedQueryStore() -> SavedQueryStore {
        SavedQueryStore(fileName: temporaryStoreName("export-saved"))
    }

    private func makeRecentSearchStore() -> RecentSearchStore {
        RecentSearchStore(fileName: temporaryStoreName("export-recent"))
    }

    private func sampleObservation(publisherID: String = "ivo://cadc.nrc.ca/CFHT?2468000") -> DownloadedObservation {
        DownloadedObservation(
            publisherID: publisherID,
            collection: "CFHT",
            observationID: "2468000",
            targetName: "M31",
            instrument: "MegaCam",
            filter: "r.MP9601",
            ra: "10.68",
            dec: "41.27",
            startDate: "59000.0",
            calLevel: "2",
            localPath: "/tmp/fake/2468000.fits"
        )
    }

    private func exported<T: Decodable>(_ type: T.Type, _ file: String, of output: ExportModuleOutput) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: try XCTUnwrap(output.jsonFiles[file], file))
    }

    // MARK: - ResearchExporter.itemCountLabel (pure function)

    func testItemCountLabelNoNotes() {
        XCTAssertEqual(ResearchExporter.itemCountLabel(observations: 0, notes: 0), "0 observations")
        XCTAssertEqual(ResearchExporter.itemCountLabel(observations: 1, notes: 0), "1 observation")
        XCTAssertEqual(ResearchExporter.itemCountLabel(observations: 5, notes: 0), "5 observations")
    }

    func testItemCountLabelWithNotes() {
        XCTAssertEqual(ResearchExporter.itemCountLabel(observations: 1, notes: 1), "1 observation, 1 note")
        XCTAssertEqual(ResearchExporter.itemCountLabel(observations: 12, notes: 3), "12 observations, 3 notes")
    }

    // MARK: - ResearchExporter.export

    func testResearchExportProducesJSONAndMarkdown() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        obsStore.save(sampleObservation())

        let exporter = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        let output = try await exporter.export(options: ExportOptions())

        XCTAssertNotNil(output.jsonFiles["observations.json"], "Should contain observations.json")
        XCTAssertNotNil(output.jsonFiles["notes.json"], "Should contain notes.json even when empty")
        XCTAssertNotNil(output.markdownFiles["notes.md"], "Should contain notes.md")
        XCTAssertEqual(output.itemCounts["observations"], 1)
        XCTAssertEqual(output.itemCounts["notes"], 0)
    }

    func testResearchExportOmitsNotesWhenOptionDisabled() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        obsStore.save(sampleObservation())

        let exporter = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        var options = ExportOptions()
        options.includeNotes = false
        let output = try await exporter.export(options: options)

        XCTAssertNil(output.jsonFiles["notes.json"], "Notes JSON should be omitted")
        XCTAssertNil(output.markdownFiles["notes.md"], "Notes MD should be omitted")
        XCTAssertNotNil(output.jsonFiles["observations.json"], "Observations should still be present")
    }

    func testResearchExportNotesMarkdownContainsObservationSections() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        let obs = sampleObservation()
        obsStore.save(obs)

        let note = ObservationNote(
            publisherID: obs.publisherID,
            text: "Great seeing on this night. Astrometry looks clean.",
            rating: 4,
            tags: ["usable", "astrometry"]
        )
        noteStore.save(note)

        let exporter = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        let output = try await exporter.export(options: ExportOptions())

        let markdown = output.markdownFiles["notes.md"] ?? ""
        XCTAssertTrue(markdown.contains("# Research Notes"))
        XCTAssertTrue(markdown.contains("M31"))
        XCTAssertTrue(markdown.contains("CFHT"))
        XCTAssertTrue(markdown.contains("★★★★☆"), "4-star rating should render")
        XCTAssertTrue(markdown.contains("`usable`"), "Tags should be code-quoted")
        XCTAssertTrue(markdown.contains("Great seeing"))
    }

    func testResearchExportAttachesFilesWhenOptionEnabled() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()

        // Create a real temporary file the exporter can attach
        let tmpFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("fake-fits-\(UUID().uuidString).fits")
        try "SIMPLE  =                    T".write(to: tmpFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        var obs = sampleObservation()
        obs.localPath = tmpFile.path
        obsStore.save(obs)

        let exporter = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        var options = ExportOptions()
        options.includeFileCopies = true
        let output = try await exporter.export(options: options)

        XCTAssertEqual(output.attachedFiles.count, 1)
        XCTAssertEqual(output.attachedFiles.first?.lastPathComponent, tmpFile.lastPathComponent)
    }

    // MARK: - SearchExporter.export

    func testSearchExportProducesJSONAndMarkdown() async throws {
        let saved = makeSavedQueryStore()
        let recent = makeRecentSearchStore()
        saved.save(SavedQuery(name: "All M31", adql: "SELECT * FROM caom2.Observation WHERE targetName = 'M31'"))
        recent.save(RecentSearch(name: "Last night", formSnapshot: SearchFormSnapshot(), adql: "SELECT 2"))

        let exporter = SearchExporter(savedQueryStore: saved, recentSearchStore: recent)
        let output = try await exporter.export(options: ExportOptions())

        XCTAssertEqual(try exported([SavedQuery].self, "saved_queries.json", of: output).map(\.name), ["All M31"])
        XCTAssertEqual(try exported([RecentSearch].self, "recent_searches.json", of: output).map(\.adql), ["SELECT 2"])
        XCTAssertNotNil(output.markdownFiles["queries.md"])
        XCTAssertEqual(output.itemCounts["saved_queries"], 1)
        XCTAssertEqual(output.itemCounts["recent_searches"], 1)
    }

    func testSearchExportMarkdownContainsADQLCodeBlock() async throws {
        let saved = makeSavedQueryStore()
        let recent = makeRecentSearchStore()
        saved.save(SavedQuery(name: "M31 All", adql: "SELECT * FROM caom2.Observation WHERE targetName = 'M31'"))

        let exporter = SearchExporter(savedQueryStore: saved, recentSearchStore: recent)
        let output = try await exporter.export(options: ExportOptions())

        let markdown = output.markdownFiles["queries.md"] ?? ""
        XCTAssertTrue(markdown.contains("```sql"), "Markdown should contain fenced SQL block")
        XCTAssertTrue(markdown.contains("SELECT * FROM caom2.Observation"), "ADQL query should appear")
        XCTAssertTrue(markdown.contains("# Search Queries"))
    }

    func testSearchExportOmitsRecentWhenOptionDisabled() async throws {
        let saved = makeSavedQueryStore()
        let recent = makeRecentSearchStore()
        saved.save(SavedQuery(name: "q", adql: "SELECT 1"))

        let exporter = SearchExporter(savedQueryStore: saved, recentSearchStore: recent)
        recent.save(RecentSearch(name: "history", formSnapshot: SearchFormSnapshot(), adql: "SELECT 2"))
        var options = ExportOptions()
        options.includeSearchHistory = false
        let output = try await exporter.export(options: options)

        XCTAssertEqual(try exported([SavedQuery].self, "saved_queries.json", of: output).map(\.adql), ["SELECT 1"])
        XCTAssertNil(output.jsonFiles["recent_searches.json"])
        XCTAssertNil(output.itemCounts["recent_searches"])
    }

    // MARK: - ExportService.exportAll — bundle layout

    func testExportAllCreatesBundleStructure() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        obsStore.save(sampleObservation())

        let exporter = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        let service = ExportService()
        let tmpDir = try makeTempDir()

        let bundleURL = await service.exportAll(to: tmpDir, modules: [exporter])
        guard let bundleURL else {
            XCTFail("exportAll returned nil — lastError=\(service.export.problem?.message ?? "nil")")
            return
        }

        // Expect manifest.json + README.md + research/ subdirectory
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("manifest.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("README.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("research/observations.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("research/notes.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("research/notes.md").path))
        XCTAssertEqual(service.export.value, bundleURL)
        XCTAssertFalse(service.export.isWorking)
    }

    func testExportAllManifestClaudeHintsAreDerivedFromActualFiles() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        obsStore.save(sampleObservation())

        let exporter = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        let service = ExportService()
        let tmpDir = try makeTempDir()

        let bundleURL = await service.exportAll(to: tmpDir, modules: [exporter])
        guard let bundleURL else { return XCTFail("exportAll failed") }

        let manifestData = try Data(contentsOf: bundleURL.appendingPathComponent("manifest.json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(ExportManifest.self, from: manifestData)

        XCTAssertEqual(manifest.appName, "Verbinal")
        XCTAssertEqual(manifest.modules.count, 1)
        XCTAssertEqual(manifest.modules.first?.id, "research")
        XCTAssertEqual(manifest.modules.first?.displayName, "Research")
        XCTAssertNotNil(manifest.claudeHints.primaryContext, "Claude should be pointed at the markdown file")
        XCTAssertTrue(manifest.claudeHints.primaryContext?.hasSuffix(".md") ?? false)
        XCTAssertNotNil(manifest.claudeHints.metadataSchema, "Claude should be pointed at a JSON schema")
        XCTAssertTrue(manifest.claudeHints.metadataSchema?.hasSuffix(".json") ?? false)
        XCTAssertEqual(manifest.claudeHints.readMeFirst, "README.md")
    }

    func testExportAllWithMultipleModulesListsAllFiles() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        let saved = makeSavedQueryStore()
        let recent = makeRecentSearchStore()

        obsStore.save(sampleObservation())
        saved.save(SavedQuery(name: "q", adql: "SELECT 1"))

        let research = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        let search = SearchExporter(savedQueryStore: saved, recentSearchStore: recent)

        let service = ExportService()
        let tmpDir = try makeTempDir()
        let bundleURL = await service.exportAll(to: tmpDir, modules: [research, search])
        guard let bundleURL else { return XCTFail("exportAll failed") }

        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("research/observations.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("search/saved_queries.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("search/queries.md").path))
    }

    func testExportAllReadmeContainsModuleListing() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        obsStore.save(sampleObservation())

        let service = ExportService()
        let tmpDir = try makeTempDir()
        let bundleURL = await service.exportAll(
            to: tmpDir,
            modules: [ResearchExporter(observationStore: obsStore, noteStore: noteStore)]
        )
        guard let bundleURL else { return XCTFail("exportAll failed") }

        let readme = try String(contentsOf: bundleURL.appendingPathComponent("README.md"), encoding: .utf8)
        XCTAssertTrue(readme.contains("# Verbinal Export"))
        XCTAssertTrue(readme.contains("Research"))
        XCTAssertTrue(readme.contains("For Claude"))
        XCTAssertTrue(readme.contains("Suggested prompts"))
    }

    func testExportAllWithEmptyStoresStillProducesValidBundle() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()

        let service = ExportService()
        let tmpDir = try makeTempDir()
        let bundleURL = await service.exportAll(
            to: tmpDir,
            modules: [ResearchExporter(observationStore: obsStore, noteStore: noteStore)]
        )
        guard let bundleURL else { return XCTFail("exportAll failed on empty stores") }

        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("manifest.json").path))
        let markdown = try String(contentsOf: bundleURL.appendingPathComponent("research/notes.md"), encoding: .utf8)
        XCTAssertTrue(markdown.contains("No notes have been written yet"))
    }

    // MARK: - ZIP helper

    #if os(macOS)
    func testZipFolderCreatesValidArchive() throws {
        let srcDir = try makeTempDir()
        try "observation metadata".write(
            to: srcDir.appendingPathComponent("a.json"),
            atomically: true, encoding: .utf8
        )
        try "# notes".write(
            to: srcDir.appendingPathComponent("b.md"),
            atomically: true, encoding: .utf8
        )

        let zipURL = try ExportService.zipFolder(at: srcDir)
        defer { try? FileManager.default.removeItem(at: zipURL) }

        XCTAssertEqual(zipURL.pathExtension, "zip")
        let folder = srcDir.lastPathComponent
        XCTAssertEqual(try unzipped("\(folder)/a.json", of: zipURL), "observation metadata")
        XCTAssertEqual(try unzipped("\(folder)/b.md", of: zipURL), "# notes")
    }

    private func unzipped(_ entry: String, of archive: URL) throws -> String {
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-p", archive.path, entry]
        let out = Pipe()
        unzip.standardOutput = out
        try unzip.run()
        let data = try out.fileHandleForReading.readToEnd() ?? Data()
        unzip.waitUntilExit()
        XCTAssertEqual(unzip.terminationStatus, 0, "no \(entry) in the archive")
        return String(decoding: data, as: UTF8.self)
    }
    #endif

    // MARK: - Ticket 012: attached-file copy failures

    private struct StubModule: ExportableModule {
        let moduleID = "stub"
        let displayName = "Stub"
        var output: ExportModuleOutput
        func export(options: ExportOptions) async throws -> ExportModuleOutput { output }
    }

    func testExportFailsWhenAttachedFileMissing() async throws {
        var out = ExportModuleOutput()
        out.jsonFiles = ["data.json": Data("{}".utf8)]
        out.attachedFiles = [FileManager.default.temporaryDirectory
            .appendingPathComponent("nope-\(UUID().uuidString).fits")]
        let service = ExportService()
        var options = ExportOptions()
        options.includeFileCopies = true

        let url = await service.exportAll(to: try makeTempDir(), modules: [StubModule(output: out)], options: options)

        XCTAssertNil(url, "export must fail when an attached file can't be copied")
        XCTAssertTrue(service.export.problem?.message.contains("could not be copied") ?? false,
                      "expected a copy-failure error, got: \(service.export.problem?.message ?? "nil")")
    }

    // MARK: - Ticket 041: deterministic per-module file ordering

    func testExportAllManifestFilesAreSortedDeterministically() async throws {
        // Supply JSON and Markdown files whose dictionary insertion order is
        // intentionally not alphabetical, to prove the writer sorts by filename.
        var out = ExportModuleOutput()
        out.jsonFiles = [
            "zeta.json": Data("{}".utf8),
            "alpha.json": Data("{}".utf8),
            "mid.json": Data("{}".utf8),
        ]
        out.markdownFiles = [
            "notes.md": "# notes",
            "alpha.md": "# alpha",
        ]
        let service = ExportService()
        let bundleURL = await service.exportAll(
            to: try makeTempDir(),
            modules: [StubModule(output: out)]
        )
        guard let bundleURL else { return XCTFail("export failed: \(service.export.problem?.message ?? "nil")") }

        let manifestData = try Data(contentsOf: bundleURL.appendingPathComponent("manifest.json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(ExportManifest.self, from: manifestData)

        let files = manifest.modules.first?.files ?? []
        XCTAssertEqual(
            files,
            [
                "stub/alpha.json",
                "stub/alpha.md",
                "stub/mid.json",
                "stub/notes.md",
                "stub/zeta.json",
            ],
            "Per-module files must be sorted for reproducible output regardless of dictionary order"
        )
    }

    func testExportCopiesAttachedFilesWhenPresent() async throws {
        let work = try makeTempDir()
        let src = work.appendingPathComponent("real.fits")
        try Data("x".utf8).write(to: src)
        var out = ExportModuleOutput()
        out.jsonFiles = ["data.json": Data("{}".utf8)]
        out.attachedFiles = [src]
        let service = ExportService()
        var options = ExportOptions()
        options.includeFileCopies = true

        let bundleURL = await service.exportAll(to: try makeTempDir(), modules: [StubModule(output: out)], options: options)
        guard let bundleURL else { return XCTFail("export failed: \(service.export.problem?.message ?? "nil")") }
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: bundleURL.appendingPathComponent("stub/files/real.fits").path),
            "the attached file should be copied into the bundle"
        )
    }

    func testAttachedFilesOfOneNameAreAllCopied() async throws {
        let first = try makeTempDir().appendingPathComponent("cube.fits")
        let second = try makeTempDir().appendingPathComponent("cube.fits")
        try Data("1".utf8).write(to: first)
        try Data("2".utf8).write(to: second)
        var out = ExportModuleOutput()
        out.attachedFiles = [first, second, first]
        var options = ExportOptions()
        options.includeFileCopies = true

        let service = ExportService()
        let bundle = await service.exportAll(to: try makeTempDir(), modules: [StubModule(output: out)], options: options)

        let files = try XCTUnwrap(bundle, service.export.problem?.message ?? "").appendingPathComponent("stub/files")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: files.path).sorted(), ["cube-2.fits", "cube.fits"])
        XCTAssertEqual(try Data(contentsOf: files.appendingPathComponent("cube-2.fits")), Data("2".utf8))
    }

    func testAFileNameThatWouldLeaveItsFolderFailsTheExport() async throws {
        var out = ExportModuleOutput()
        out.jsonFiles = ["items/../../../escaped.json": Data("{}".utf8)]
        let destination = try makeTempDir()

        let service = ExportService()
        let bundle = await service.exportAll(to: destination, modules: [StubModule(output: out)])

        XCTAssertNil(bundle)
        XCTAssertNotNil(service.export.problem)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), [])
    }

    /// A note outlives its observation, cutouts share one, every kept file
    /// is copied, and no bookmark leaves this Mac.
    func testResearchExportKeepsEveryNoteAndFile() async throws {
        let obsStore = makeObservationStore()
        let noteStore = try makeNoteStore()
        let extra = try makeTempDir().appendingPathComponent("extra.fits")
        try Data("x".utf8).write(to: extra)
        var record = sampleObservation()
        record.files = [KeptFile(name: "extra.fits", localPath: extra.path, bookmarkData: Data("b".utf8), downloadedAt: Date())]
        obsStore.save(record)
        var cutout = sampleObservation()
        cutout.id = UUID()
        cutout.cutout = CutoutSpec(artifactID: "cadc:CFHT/2468000p.fits", cutBy: .soda)
        obsStore.save(cutout)
        noteStore.save(ObservationNote(publisherID: record.publisherID, text: "shared"))
        noteStore.save(ObservationNote(publisherID: "ivo://cadc.nrc.ca/CFHT?gone", text: "orphaned"))

        let exporter = ResearchExporter(observationStore: obsStore, noteStore: noteStore)
        let output = try await exporter.export(options: ExportOptions(includeFileCopies: true))

        let markdown = output.markdownFiles["notes.md"] ?? ""
        XCTAssertEqual(markdown.components(separatedBy: "shared").count, 2, "once")
        XCTAssertTrue(markdown.contains("orphaned"))
        XCTAssertEqual(output.attachedFiles.map(\.lastPathComponent), ["extra.fits"])
        let json = String(decoding: try XCTUnwrap(output.jsonFiles["observations.json"]), as: UTF8.self)
        XCTAssertFalse(json.contains("bookmarkData"))
    }
    func testSearchExportMarkdownCarriesAnEditorQuery() async throws {
        let recent = makeRecentSearchStore()
        recent.save(RecentSearch(name: "q", formSnapshot: SearchFormSnapshot(), adql: "SELECT '```' FROM caom2.Plane"))
        let exporter = SearchExporter(savedQueryStore: makeSavedQueryStore(), recentSearchStore: recent)

        let output = try await exporter.export(options: ExportOptions(includeSearchHistory: true))

        let markdown = output.markdownFiles["queries.md"] ?? ""
        XCTAssertTrue(markdown.contains("````sql\nSELECT '```' FROM caom2.Plane\n````"), markdown)
    }
}
