// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import OracleKit
import VerbinalKit
@testable import Verbinal

/// One step of an O3 history: the person at work on Remote Analysis's
/// projects, with storage as slow as it is.
enum SaveStep: Equatable, CustomStringConvertible {
    case openFile(Int)
    case closeFile(Int)
    /// The person types the open project's notes, in its Project tab.
    case typeNotes(String)
    case create(Int, SpecProjectPlace, adding: Bool)
    case openProject(Int)
    case closeProject
    /// Nothing happens for longer than a save takes.
    case settle
    /// A moment: the edits settle, and a slow write is still on its way.
    case pause
    /// Storage's writes take longer than the edits settle, or no time.
    case slowStorage(Bool)
    /// Storage cannot be reached, or can again.
    case storageDown(Bool)

    var description: String {
        switch self {
        case .openFile(let i): "open file \(i)"
        case .closeFile(let i): "close file \(i)"
        case .typeNotes(let text): "type the notes “\(text)”"
        case .create(let j, let place, let adding): "new project P\(j) on \(place.rawValue)\(adding ? ", with what is open" : ", empty")"
        case .openProject(let j): "open project P\(j)"
        case .closeProject: "close the project"
        case .settle: "settle"
        case .pause: "a moment"
        case .slowStorage(let slow): slow ? "storage slow" : "storage quick"
        case .storageDown(let down): down ? "storage down" : "storage back"
        }
    }
}

/// The model: each project's files and notes, the one open, and what the
/// viewer shows.
struct SaveModel: Equatable {
    var projects: [Int: (place: SpecProjectPlace, files: Set<Int>)] = [:]
    var notes: [Int: String] = [:]
    var open: Int?
    var shown: Set<Int> = []

    static func == (lhs: SaveModel, rhs: SaveModel) -> Bool {
        lhs.open == rhs.open && lhs.shown == rhs.shown && lhs.notes == rhs.notes
            && lhs.projects.mapValues { "\($0.place.rawValue) \($0.files.sorted())" }
                == rhs.projects.mapValues { "\($0.place.rawValue) \($0.files.sorted())" }
    }

    /// An edit lands in the project it was made in.
    mutating func edited(_ files: Set<Int>) {
        shown = files
        if let open { projects[open]?.files = files }
    }
}

/// Plan 95 O3: saving while the project changes.
@MainActor
final class ProjectSaveOracleTests: XCTestCase {

    static let o3 = OracleLaw(
        "O3",
        "Every edit lands in the project it was made in: once things are quiet, each project holds, where it is kept, "
            + "the files the person had open in it when they left it, and the notes they typed in it last; and a "
            + "project opened shows what it holds.",
        authority: "The debounced-save lesson (16293-2422 lost its sources, QA 81); plan 67, \"references, not moves\"; "
            + "projectMayHaveChanged: \"The open project is saved once the edits settle\"",
        limits: ["A title is saved as the person commits it (retitleProject), not settled: not drawn.",
                 "While storage cannot be reached, a storage project's edits are kept on this Mac, to be sent: it "
                    + "holds them there, unsent, and the law reads that copy. Each history ends with storage back and "
                    + "the project open left: that one is read in storage.",
                 "One Mac: another Mac's revision and the field merge are SpecProjectTests'. The view a project "
                    + "opens with (units, redshift, the one chosen) is not drawn."])

    static let files = 4
    static let delay: Duration = .milliseconds(40)
    static let slowWrite: Duration = .milliseconds(120)

    /// What the generator knows: the projects made, and which is open.
    struct Drawn {
        var made: [Int] = []
        var open: Int?
    }

    static let steps = Gen<[SaveStep]>.history(1...12, from: Drawn(), step: { (drawn: Drawn) in
        var choices: [(weight: Int, gen: Gen<SaveStep>)] = [
            (4, Gen<Int>.int(0...(files - 1)).map(SaveStep.openFile)),
            (2, Gen<Int>.int(0...(files - 1)).map(SaveStep.closeFile)),
            (2, Gen.constant(SaveStep.settle)),
            (1, Gen.constant(SaveStep.pause)),
            (1, Gen<Bool>.bool.map(SaveStep.slowStorage)),
            (1, Gen<Bool>.bool.map(SaveStep.storageDown)),
        ]
        let fresh = (0..<3).filter { !drawn.made.contains($0) }
        if !fresh.isEmpty {
            choices.append((2, Gen<Int>.element(of: fresh).flatMap { j in
                Gen<SpecProjectPlace>.element(of: [.mac, .storage]).flatMap { place in
                    Gen<Bool>.bool.map { SaveStep.create(j, place, adding: $0) }
                }
            }))
        }
        let others = drawn.made.filter { $0 != drawn.open }
        if !others.isEmpty { choices.append((2, Gen<Int>.element(of: others).map(SaveStep.openProject))) }
        if drawn.open != nil {
            choices.append((1, Gen.constant(SaveStep.closeProject)))
            choices.append((2, Gen<String>.element(of: ["seen", "seen twice", ""]).map(SaveStep.typeNotes)))
        }
        return Gen<SaveStep>.weighted(choices)
    }, apply: { drawn, step in
        switch step {
        case .create(let j, _, _): drawn.made.append(j); drawn.open = j
        case .openProject(let j): drawn.open = j
        case .closeProject: drawn.open = nil
        default: break
        }
    })

    func testO3EveryEditLandsInTheProjectItWasMadeIn() async throws {
        let cases: [OracleCase<[SaveStep]>] = [
            OracleCase("an edit, then at once another project",
                       [.create(0, .mac, adding: false), .create(1, .mac, adding: false), .openProject(0), .settle,
                        .openFile(1), .openProject(1), .settle], reaches: ["a project left before its save"]),
            OracleCase("an edit, then at once a new project",
                       [.create(0, .storage, adding: false), .settle, .openFile(2), .create(1, .mac, adding: false), .settle],
                       reaches: ["a project left before its save"]),
            OracleCase("notes typed, then at once another project",
                       [.create(0, .mac, adding: false), .create(1, .storage, adding: false), .openProject(0), .settle,
                        .typeNotes("seen"), .openProject(1), .settle], reaches: ["a project left before its save"]),
            // Found by the shrinker on this change's first notes: the notes' save stopped the files' and,
            // the notes unchanged, made none.
            OracleCase("notes typed as they were, and a file opened as they settle",
                       [.create(0, .mac, adding: false), .create(1, .mac, adding: false), .typeNotes(""), .openFile(0)],
                       reaches: ["notes typed as they were"]),
            OracleCase("an edit, then at once the project closed",
                       [.create(0, .mac, adding: false), .settle, .openFile(0), .closeProject, .settle],
                       reaches: ["a project left before its save"]),
            OracleCase("a storage project made empty while slow (16293-2422)",
                       [.openFile(0), .openFile(1), .create(0, .storage, adding: true), .settle, .slowStorage(true),
                        .create(1, .storage, adding: false), .settle], reaches: ["a project made while storage is slow"]),
            OracleCase("edits kept on this Mac while storage is down, the project opened again once it is back",
                       [.create(0, .storage, adding: false), .settle, .storageDown(true), .openFile(0), .settle,
                        .closeProject, .storageDown(false), .openProject(0), .settle],
                       reaches: ["a project opened with edits not yet sent"]),
            OracleCase("left while its save is on the way, and opened again",
                       [.create(0, .storage, adding: false), .create(1, .mac, adding: false), .slowStorage(true),
                        .openProject(0), .settle, .openFile(3), .pause, .openProject(1), .openProject(0), .settle],
                       reaches: ["a project left while its write is on the way"]),
            // Found by the gap check (M017): the open project in memory, not moved on by a save that did
            // not reach storage, would give the next save the notes from before.
            OracleCase("notes typed while storage is down, then a file opened",
                       [.create(0, .storage, adding: false), .settle, .storageDown(true), .typeNotes("offline"), .settle,
                        .openFile(0), .settle, .storageDown(false), .settle],
                       reaches: ["a file opened with notes kept on this Mac"]),
            // Found by the gap check (M024): a save that reached storage left this Mac's copy unsent, so the
            // edits from before stood for the project.
            OracleCase("edits kept on this Mac while storage is down, then one more once it is back",
                       [.create(0, .storage, adding: false), .settle, .storageDown(true), .openFile(0), .settle,
                        .storageDown(false), .openFile(1), .settle],
                       reaches: ["an edit once storage is back, with edits kept on this Mac"]),
            // Found by the gap check (M008): notes typed and left to settle, nothing after them.
            OracleCase("notes typed, then nothing else", [.create(0, .mac, adding: false), .typeNotes("kept"), .settle]),
            // Found by the gap check (M007): a project with what is open, refused while storage is down,
            // leaves the one open as it was.
            OracleCase("a new project with what is open, refused while storage is down",
                       [.openFile(0), .create(0, .mac, adding: true), .storageDown(true), .create(1, .storage, adding: true),
                        .openFile(1), .settle],
                       reaches: ["a new project refused while storage is down"]),
            // Found by the gap check (o3b M010, M011): no history opened a storage project while storage was
            // down, from this Mac's copy, and left it to be sent once storage was back.
            OracleCase("edits kept on this Mac while storage is down, the project opened again from this Mac's copy",
                       [.create(0, .storage, adding: false), .settle, .storageDown(true), .openFile(0), .settle,
                        .closeProject, .openProject(0), .settle, .storageDown(false)],
                       reaches: ["a project opened from this Mac's copy while storage is down"]),
            // Found by the gap check (M025): left once storage is back, a project sends what this Mac kept.
            OracleCase("edits kept on this Mac while storage is down, and the project left once it is back",
                       [.create(0, .storage, adding: false), .settle, .storageDown(true), .openFile(0), .settle,
                        .storageDown(false)],
                       reaches: ["a storage project left once storage is back, with edits kept on this Mac"]),
        ]
        await Oracle.run(Self.o3, in: self, histories: Self.steps, cases: cases, runs: 40,
                         describe: { $0.map(\.description).joined(separator: "; ") }) { steps, context in
            let world = try await SaveWorld()
            defer { world.discard() }
            var model = SaveModel()
            for step in steps { try await world.run(step, &model, context) }
            try await world.run(.settle, &model, context)
            try await world.finish(model, context)
        }
    }

    // MARK: Calibrations

    func testO3ChecksRejectWrongAnswers() {
        var model = SaveModel()
        model.projects[0] = (.mac, [1])
        model.open = 0
        model.edited([1, 2])
        XCTAssertEqual(model.projects[0]?.files, [1, 2], "an edit lands in the project open")
        Oracle.calibrate("O3: a project that lost an edit") {
            try SaveWorld.compare(project: 0, kept: [1], model: model)
        }
        Oracle.calibrate("O3: a project that kept another's file") {
            try SaveWorld.compare(project: 0, kept: [1, 2, 3], model: model)
        }
        Oracle.calibrate("O3: a project not kept at all") {
            try SaveWorld.compare(project: 0, kept: nil, model: model)
        }
        XCTAssertNil(Oracle.rejection { try SaveWorld.compare(project: 0, kept: [2, 1], model: model) })
        model.notes[0] = "seen"
        Oracle.calibrate("O3: a project whose notes were lost") {
            try SaveWorld.compare(notesOf: 0, kept: "", model: model)
        }
        XCTAssertNil(Oracle.rejection { try SaveWorld.compare(notesOf: 0, kept: "seen", model: model) })
        Oracle.calibrate("O3: left once storage is back, still unsent") { try SaveWorld.checkSent(0, unsent: true) }
        XCTAssertNil(Oracle.rejection { try SaveWorld.checkSent(0, unsent: false) })
    }
}

// MARK: - The world: the project session, its store, storage that can be slow

@MainActor
final class SaveWorld {
    let folder: URL
    let remote = SpecProjectTests.FakeStorage()
    let store: SpecProjectStore
    let workspace: SpecViewerModel
    let session: SpecProjectSession
    private var slow = false
    private var down = false
    /// An edit made in the open project since things were last quiet.
    private var unsettled = false
    /// Its save has begun, and storage is slow: the write is on its way.
    private var writing = false

    /// The person leaves the open project: say what was still going on.
    private func leaving(_ context: OracleContext) {
        if unsettled { context.reach("a project left before its save") }
        if writing { context.reach("a project left while its write is on the way") }
        unsettled = false
        writing = false
    }

    init() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("o3-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = SpecProjectStore(mac: MacProjectPlace(root: folder.appendingPathComponent("mac")), persistence: nil)
        store.signedIn(remote: remote, hasStorage: { true })
        workspace = SpecViewerModel(identity: { FileIdentity.key($0) })
        session = RemoteAnalysisModel(workspace: workspace, projects: store).session
        session.saveDelay = ProjectSaveOracleTests.delay
        for i in 0..<ProjectSaveOracleTests.files {
            try Data("wavelength [Angstrom],flux\n6500,\(i + 1)\n6600,2\n6700,1\n".utf8).write(to: file(i))
        }
    }

    func discard() { try? FileManager.default.removeItem(at: folder) }

    func file(_ i: Int) -> URL { folder.appendingPathComponent("s\(i).csv") }

    private func index(of name: String) -> Int? {
        (0..<ProjectSaveOracleTests.files).first { "s\($0).csv" == name }
    }

    private func entry(_ j: Int, _ model: SaveModel) -> SpecProjectStore.Entry? {
        model.projects[j].map { .init(name: "P\(j)", place: $0.place) }
    }

    /// What the viewer shows, as the model numbers the files.
    private var shown: Set<Int> { Set(workspace.sources.compactMap { index(of: $0.url.lastPathComponent) }) }

    func run(_ step: SaveStep, _ model: inout SaveModel, _ context: OracleContext) async throws {
        switch step {
        case .openFile(let i):
            if down, let j = model.open, model.projects[j]?.place == .storage, !model.notes[j, default: ""].isEmpty {
                context.reach("a file opened with notes kept on this Mac")
            }
            if !down, let j = model.open, model.projects[j]?.place == .storage,
               store.device.cached[SpecProjectStore.Entry(name: "P\(j)", place: .storage).id]?.unsent == true {
                context.reach("an edit once storage is back, with edits kept on this Mac")
            }
            _ = await workspace.open(file(i))
            unsettled = unsettled || (model.open != nil && !model.shown.contains(i))
            model.edited(model.shown.union([i]))
        case .closeFile(let i):
            if let source = workspace.sources.first(where: { $0.url == file(i) }) { workspace.close(source.id) }
            unsettled = unsettled || (model.open != nil && model.shown.contains(i))
            model.edited(model.shown.subtracting([i]))
        case .typeNotes(let text):
            guard let j = model.open else { return }
            session.typeNotes(text, of: entry(j, model))
            if model.notes[j, default: ""] == text { context.reach("notes typed as they were") }
            unsettled = unsettled || model.notes[j, default: ""] != text
            model.notes[j] = text
        case .create(let j, let place, let adding):
            leaving(context)
            if slow, place == .storage { context.reach("a project made while storage is slow") }
            do {
                try await session.createProject(named: "P\(j)", in: place, adding: adding)
            } catch where down && place == .storage {
                // Not made; what was open stays, or is closed as asked, never saved empty.
                context.reach("a new project refused while storage is down")
                if !adding { model.open = nil; model.shown = [] }
                break
            }
            if !adding { model.shown = [] }
            model.projects[j] = (place, model.shown)
            model.open = j
        case .openProject(let j):
            guard let entry = entry(j, model) else { return }
            if entry.place == .storage, store.device.cached[entry.id]?.unsent == true {
                context.reach("a project opened with edits not yet sent")
            }
            if entry.place == .storage, down { context.reach("a project opened from this Mac's copy while storage is down") }
            leaving(context)
            let folder = self.folder
            _ = try await session.openProject(entry, locate: { folder.appendingPathComponent($0.name) })
            model.open = j
            model.shown = model.projects[j]?.files ?? []
            try Oracle.check(shown.sorted(), model.shown.sorted(), "What project P\(j) shows when it is opened")
        case .closeProject:
            leaving(context)
            // As the person's Close Project, and close_project, do.
            await session.leaveProject()
            model.open = nil
            model.shown = []
        case .pause:
            writing = unsettled && slow
            unsettled = false
            try await Task.sleep(for: ProjectSaveOracleTests.delay + .milliseconds(30))
        case .settle:
            unsettled = false
            writing = false
            let write: Duration = slow ? ProjectSaveOracleTests.slowWrite : .zero
            try await Task.sleep(for: ProjectSaveOracleTests.delay * 2 + write * 2 + .milliseconds(60))
            for (j, project) in model.projects.sorted(by: { $0.key < $1.key }) {
                let file = try await kept(j, place: project.place)
                try Self.compare(project: j, kept: file?.files, model: model)
                try Self.compare(notesOf: j, kept: file?.notes, model: model)
            }
        case .slowStorage(let on):
            slow = on
            await remote.setWriteDelay(on ? ProjectSaveOracleTests.slowWrite : .zero)
        case .storageDown(let on):
            down = on
            await remote.setDown(on)
        }
        try Oracle.check(shown.sorted(), model.shown.sorted(), "What the viewer shows")
    }

    /// The files project `j` holds where it is kept — for a storage project
    /// with edits this Mac could not send, its copy of them — nil when it is
    /// not there.
    func kept(_ j: Int, place: SpecProjectPlace) async throws -> (files: Set<Int>, notes: String)? {
        let data: Data?
        switch place {
        case .mac: data = try await MacProjectPlace(root: folder.appendingPathComponent("mac")).read("P\(j)")
        case .storage:
            let entry = SpecProjectStore.Entry(name: "P\(j)", place: .storage)
            if let unsent = store.device.cached[entry.id], unsent.unsent {
                data = unsent.data
            } else {
                data = await remote.file(StorageProjectPlace.path("P\(j)"))
            }
        }
        guard let data else { return nil }
        let project = try SpecProjectFile(data: data).project
        return (Set(project.sources.compactMap { index(of: $0.name) }), project.notes)
    }

    /// How each history ends, as a person ends the day: storage back, and the
    /// project open left. A storage project then holds what it was left with
    /// in storage itself, nothing left unsent on this Mac — the copy here is
    /// for while storage cannot be reached (the law's limit).
    func finish(_ model: SaveModel, _ context: OracleContext) async throws {
        if down {
            down = false
            await remote.setDown(false)
        }
        guard let j = model.open, let project = model.projects[j] else { return }
        let entry = SpecProjectStore.Entry(name: "P\(j)", place: project.place)
        let unsentBefore = store.device.cached[entry.id]?.unsent == true
        await session.leaveProject()
        guard project.place == .storage else { return }
        if unsentBefore { context.reach("a storage project left once storage is back, with edits kept on this Mac") }
        try Self.checkSent(j, unsent: store.device.cached[entry.id]?.unsent == true)
        let sent = try await remote.file(StorageProjectPlace.path("P\(j)")).map { try SpecProjectFile(data: $0).project }
        try Self.compare(project: j, kept: sent.map { Set($0.sources.compactMap { index(of: $0.name) }) }, model: model)
        try Self.compare(notesOf: j, kept: sent?.notes, model: model)
    }

    static func checkSent(_ j: Int, unsent: Bool) throws {
        try Oracle.require(!unsent, "A storage project left once storage is back keeps nothing unsent on this Mac",
                           observed: "P\(j) still unsent")
    }

    static func compare(notesOf j: Int, kept: String?, model: SaveModel) throws {
        let expected = model.notes[j] ?? ""
        guard let kept, kept == expected else {
            throw OracleViolation(what: "A project that does not hold the notes the person typed in it last",
                                  expected: "P\(j): “\(expected)”", observed: kept.map { "“\($0)”" } ?? "no file")
        }
    }

    static func compare(project j: Int, kept: Set<Int>?, model: SaveModel) throws {
        let expected = model.projects[j]?.files ?? []
        guard let kept else {
            throw OracleViolation(what: "A project not kept where it is", expected: "P\(j) with files \(expected.sorted())",
                                  observed: "no file")
        }
        guard kept == expected else {
            throw OracleViolation(what: "A project that does not hold the files the person had open in it",
                                  expected: "P\(j): files \(expected.sorted())", observed: "files \(kept.sorted())")
        }
    }
}
