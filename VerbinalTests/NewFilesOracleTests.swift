// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import SwiftUI
import OracleKit
import VerbinalKit
@testable import Verbinal

/// What writes a file into the download folder for a tool of the kind
/// "Files on this Mac": each of the ways there is.
enum FileWriter: String, CaseIterable, CustomStringConvertible {
    /// export_session_log, through its applier.
    case sessionLog
    /// export_fits_figure, export_cube_figure, export_spectrum's figure.
    case figure
    /// export_spectrum's table.
    case table
    /// export_search_results, moved into the folder.
    case searchResults
    /// download_observation, download_cutout, download_vospace_file and the
    /// rest that move a file in by its own name.
    case download
    /// export_research_bundle: a folder.
    case bundle

    var description: String { rawValue }
}

enum NewFileStep: Equatable, CustomStringConvertible {
    /// A tool writes, as this writer does.
    case write(FileWriter)
    /// The person makes the file written last their own: other bytes in it.
    case takeOver

    var description: String {
        switch self {
        case .write(let writer): "a \(writer) is written"
        case .takeOver: "the person makes that file theirs"
        }
    }
}

/// Plan 95 O2 G2, its half about files.
@MainActor
final class NewFilesOracleTests: XCTestCase {

    static let g2 = OracleLaw(
        "O2 G2 (files)",
        "A call's kind is what it does: one of \"Files on this Mac\" makes new files, never over one. Every file in the "
            + "download folder before it keeps its bytes, and what it answers is a file that was not there.",
        authority: "ChangeKind.filesOnMac: \"Downloads, cutouts, figures and exports, as new files — never over one.\"; "
            + "plan 95 O2 G2",
        limits: ["export_analysis_run and export_analysis_table name their file as the figure and table exports do "
                    + "(DownloadsFolder.timestampedURL): not driven here.",
                 "Two writes at the very same moment from two threads are not drawn: each tool's write is one call."])

    static let steps = Gen<[NewFileStep]>.history(1...8, from: 0, step: { (written: Int) in
        var choices: [(weight: Int, gen: Gen<NewFileStep>)] = [
            (3, Gen<FileWriter>.element(of: FileWriter.allCases).map(NewFileStep.write)),
        ]
        if written > 0 { choices.append((2, Gen.constant(NewFileStep.takeOver))) }
        return Gen<NewFileStep>.weighted(choices)
    }, apply: { written, step in
        if case .write = step { written += 1 }
    })

    func testG2AFilesOnMacCallMakesNewFilesNeverOverOne() async throws {
        // Each failed first, but the search's results and a download: their move kept a file of that name
        // and took a timestamp, and failed, writing nothing, when one of that second was there too.
        let cases: [OracleCase<[NewFileStep]>] = FileWriter.allCases.map { writer in
            OracleCase("a \(writer) where the person keeps one of that name",
                       [.write(writer), .takeOver, .write(writer)], reaches: ["a name the person has"])
        } + [OracleCase("three downloads of one name in one second",
                        [.write(.download), .write(.download), .write(.download)], reaches: ["a name the person has"])]
        await Oracle.run(Self.g2, in: self, histories: Self.steps, cases: cases, runs: 30,
                         describe: { $0.map(\.description).joined(separator: "; ") }) { steps, context in
            let world = try await NewFileWorld()
            defer { world.discard() }
            for step in steps { try await world.run(step, context) }
        }
    }

    // MARK: Calibrations

    func testG2ChecksRejectWrongAnswers() {
        let before = ["a.txt": Data("person".utf8)]
        Oracle.calibrate("G2: a file written over") {
            try NewFileWorld.compare(before: before, after: ["a.txt": Data("tool".utf8)], answered: "a.txt")
        }
        Oracle.calibrate("G2: an answer naming a file that was there") {
            try NewFileWorld.compare(before: before, after: before, answered: "a.txt")
        }
        Oracle.calibrate("G2: an answer naming no file") {
            try NewFileWorld.compare(before: before, after: before, answered: "b.txt")
        }
        Oracle.calibrate("G2: a file gone") {
            try NewFileWorld.compare(before: before, after: ["b.txt": Data("tool".utf8)], answered: "b.txt")
        }
        XCTAssertNil(Oracle.rejection {
            try NewFileWorld.compare(before: before, after: before.merging(["a-2.txt": Data("tool".utf8)]) { $1 },
                                     answered: "a-2.txt")
        })
    }
}

// MARK: - The world: a download folder of its own, and each writer

@MainActor
final class NewFileWorld {
    let root: URL
    let folder: URL
    private let chosenBefore: URL?
    private let store: SessionLogStore
    private let hub: AppEventHub
    private var session: UUID?
    /// What the last write answered, relative to the folder.
    private var last: String?

    init() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("g2-\(UUID().uuidString)")
        folder = root.appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        chosenBefore = DownloadsFolder.chosen.withLock { $0 }
        DownloadsFolder.chosen.withLock { [folder] in $0 = folder }
        store = SessionLogStore(directory: root.appendingPathComponent("logs"), changes: ChangeLog())
        hub = AppEventHub(store: store, sources: .init(requests: RequestLedger(), changes: ChangeLog(), decisions: DecisionLog())) { session, client in
            SessionLogHeader(session: session, client: client, opened: Date(), app: "1.4.4 (21)", buildCommit: "abc1234",
                             macOS: "26.0", endpoints: [:], overridden: [], autoApply: true, signedIn: true)
        }
    }

    func discard() {
        DownloadsFolder.chosen.withLock { [chosenBefore] in $0 = chosenBefore }
        try? FileManager.default.removeItem(at: root)
    }

    func run(_ step: NewFileStep, _ context: OracleContext) async throws {
        switch step {
        case .takeOver:
            guard let last else { return }
            for file in Self.files(under: folder.appendingPathComponent(last)) {
                try Data("the person's own".utf8).write(to: file)
            }
        case .write(let writer):
            // Two writes of one kind in one second share a time: the second's name is the first's.
            try await Self.earlyInTheSecond(minute: writer == .sessionLog)
            // A bundle takes seconds (it reads the host's name): the person has one of each name the
            // next seconds give, a README of their own in it.
            var theirs: [String] = []
            if writer == .bundle {
                let now = Date()
                theirs = (0..<8).map { ExportService.bundleName(at: now.addingTimeInterval(Double($0))) }
                for name in theirs {
                    let place = folder.appendingPathComponent(name, isDirectory: true)
                    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                    try Data("the person's own".utf8).write(to: place.appendingPathComponent("README.md"))
                }
            }
            let before = try snapshot()
            let answered = try await write(writer)
            // Both sides resolved: /var is a link to /private/var.
            let base = folder.resolvingSymlinksInPath().path + "/"
            let place = answered.resolvingSymlinksInPath().path
            XCTAssertTrue(place.hasPrefix(base), "\(place) is not in \(base)")
            let name = String(place.dropFirst(base.count))
            for taken in theirs + [last].compactMap({ $0 }) where name == taken || Self.stem(name).hasPrefix(Self.stem(taken) + "-") {
                context.reach("a name the person has")
            }
            try Self.compare(before: before, after: try snapshot(), answered: name)
            last = name
        }
    }

    /// Writes as `writer` does, answering what it wrote.
    private func write(_ writer: FileWriter) async throws -> URL {
        switch writer {
        case .sessionLog:
            let id: UUID
            if let session { id = session } else {
                id = UUID()
                await hub.opened(id, client: "claude-code/2.1", relay: nil)
                await hub.closed(id)
                session = id
            }
            let payload = try JSONEncoder().encode(ExportSessionLogTool.Payload(sessions: [id], format: .text))
            let proposal = PendingProposal(toolName: "export_session_log", kind: "export_session_log", summary: "Export",
                                           payload: payload, origin: .external(clientID: "claude-code/2.1"))
            var applier = ExportSessionLogApplier(query: SessionLogQuery(store: store, hub: hub), activity: AgentActivityStore())
            applier.folder = { [folder] in folder }
            let data = try await applier.applyReturningResult(proposal)
            return URL(fileURLWithPath: try XCTUnwrap(try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: data).file))
        case .figure:
            return try FigureExport.toDownloads(Text("plate").frame(width: 40, height: 20), stem: "figure", format: .png, scale: 1)
        case .table:
            return try SpecExport.toDownloads("wavelength,flux\n6500,1\n", stem: "spectrum", format: .csv)
        case .searchResults:
            let temp = try made("rows")
            return URL(fileURLWithPath: try AppState.moveExportToDownloads(tempURL: temp, ext: "csv"))
        case .download:
            return try DownloadsFolder.move(try made("observation"), named: "observation.fits")
        case .bundle:
            let bundle = await ExportService().exportAll(to: folder, modules: [])
            return try XCTUnwrap(bundle)
        }
    }

    /// A file made elsewhere, to be moved in.
    private func made(_ text: String) throws -> URL {
        let url = root.appendingPathComponent("made-\(UUID().uuidString)")
        try Data(text.utf8).write(to: url)
        return url
    }

    /// Waits for a new second (a new minute's first seconds, for a name by
    /// the minute) when this one is half gone.
    private static func earlyInTheSecond(minute: Bool) async throws {
        var now = Date().timeIntervalSince1970
        if minute, now.truncatingRemainder(dividingBy: 60) > 58 {
            try await Task.sleep(for: .seconds(2.2))
            now = Date().timeIntervalSince1970
        }
        let fraction = now - now.rounded(.down)
        if fraction > 0.5 { try await Task.sleep(for: .seconds(1.02 - fraction)) }
    }

    private static func stem(_ name: String) -> String { (name as NSString).deletingPathExtension }

    private static func files(under url: URL) -> [URL] {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return [] }
        guard isFolder.boolValue else { return [url] }
        let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey])?.allObjects as? [URL] ?? []
        return all.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
    }

    /// Every file in the folder, by its path in it.
    private func snapshot() throws -> [String: Data] {
        let base = folder.resolvingSymlinksInPath().path
        var out: [String: Data] = [:]
        for file in Self.files(under: folder) {
            out[String(file.resolvingSymlinksInPath().path.dropFirst(base.count + 1))] = try Data(contentsOf: file)
        }
        return out
    }

    static func compare(before: [String: Data], after: [String: Data], answered: String) throws {
        for (name, bytes) in before.sorted(by: { $0.key < $1.key }) {
            guard let now = after[name] else {
                throw OracleViolation(what: "A file there before is gone", expected: name, observed: "no file")
            }
            guard now == bytes else {
                throw OracleViolation(what: "A file there before was written over", expected: "\(name): its bytes, \(bytes.count)",
                                      observed: "\(now.count) bytes of another")
            }
        }
        let made = after.keys.filter { $0 == answered || $0.hasPrefix(answered + "/") }
        guard !made.isEmpty else {
            throw OracleViolation(what: "What the call answered is not there", expected: answered, observed: "nothing")
        }
        if let taken = made.first(where: { before[$0] != nil }) {
            throw OracleViolation(what: "What the call answered was there before", expected: "a new file",
                                  observed: taken)
        }
    }
}
