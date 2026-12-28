// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import os
import OracleKit
import VerbinalKit
@testable import Verbinal

// MARK: - G1's world: the person's and the assistant's things, and the gate

/// Who made a thing that is there.
enum GateMaker: String, Equatable {
    case person, assistant
}

/// One step of a G1 history.
enum GateStep: Equatable, CustomStringConvertible {
    case allow(ChangeKind, Bool)
    case personAddsImage(Int)
    case personRemovesImage(Int)
    case assistantAddsImage(Int)
    case assistantRemovesImage(Int)
    case personSavesQuery(Int)
    /// The person has this many more queries saved, each new.
    case personHasSaved(Int)
    case assistantSavesQuery(Int)
    /// The n-th query there now, in the order they were saved.
    case assistantDeletesQuery(Int)
    /// The person applies everything waiting, in the order it came.
    case approveAll
    case rejectAll

    var description: String {
        switch self {
        case .allow(let kind, let allowed): "\(kind.rawValue) \(allowed ? "allowed" : "ask me")"
        case .personAddsImage(let i): "the person adds image \(i)"
        case .personRemovesImage(let i): "the person removes image \(i)"
        case .assistantAddsImage(let i): "an assistant adds image \(i)"
        case .assistantRemovesImage(let i): "an assistant removes image \(i)"
        case .personSavesQuery(let n): "the person saves query \(n)"
        case .personHasSaved(let count): "the person has \(count) more queries saved"
        case .assistantSavesQuery(let n): "an assistant saves query a\(n)"
        case .assistantDeletesQuery(let n): "an assistant deletes the query at \(n)"
        case .approveAll: "the person applies what waits"
        case .rejectAll: "the person rejects what waits"
        }
    }
}

/// The model: what is there, who made it, what the person allows, and what
/// waits. Its kinds are ChangeKind's summaries, not ChangeCatalog's table.
struct GateModel {
    enum Waiting: Equatable {
        case addImage(Int), removeImage(Int), saveQuery(UUID), deleteQuery(UUID)

        var proposalKind: String {
            switch self {
            case .addImage: "add_registry_image"
            case .removeImage: "remove_registry_image"
            case .saveQuery: "save_query"
            case .deleteQuery: "delete_saved_query"
            }
        }
    }

    var choices: [ChangeKind: Bool] = [:]
    var images: [Int: GateMaker] = [:]
    var queries: [(id: UUID, maker: GateMaker)] = []
    var waiting: [Waiting] = []

    func allows(_ kind: ChangeKind) -> Bool { kind != .standingInstruction && (choices[kind] ?? kind.allowedByDefault) }

    /// A removal is "Remove what an assistant made" when an assistant made
    /// all it removes, and the person has not made it since; else the
    /// removal of the person's.
    static func removal(of maker: GateMaker?) -> ChangeKind {
        maker == .assistant ? .removeAssistantMade : .removeNotesAndSaved
    }

    /// An assistant's add: what was not there is the assistant's; what was
    /// there is left as it is, and stays its maker's.
    mutating func assistantAdded(image i: Int) {
        if images[i] == nil { images[i] = .assistant }
    }

    /// A removal of what is no longer there.
    func isGone(_ change: Waiting) -> Bool {
        switch change {
        case .removeImage(let i): images[i] == nil
        case .deleteQuery(let id): !queries.contains { $0.id == id }
        case .addImage, .saveQuery: false
        }
    }

    mutating func applied(_ change: Waiting) {
        switch change {
        case .addImage(let i): assistantAdded(image: i)
        case .removeImage(let i): images[i] = nil
        case .saveQuery(let id): if !queries.contains(where: { $0.id == id }) { queries.append((id, .assistant)) }
        case .deleteQuery(let id): queries.removeAll { $0.id == id }
        }
    }
}

/// Plan 95 O2: the gate. What the person allows applies at once; the rest
/// waits in Pending; nothing applies twice.
@MainActor
final class GateOracleTests: XCTestCase {

    static let g1 = OracleLaw(
        "O2 G1",
        "For every permission setting and every write call, the call applies at once exactly when its kind is allowed. "
            + "Its kind is what it does: a removal is \"Remove what an assistant made\" only when an assistant made all it "
            + "removes and the person has not made it since. What every assistant is told always waits.",
        authority: "ChangeKind.isSettable; plan 30 A and A6 (\"Anything an assistant made, as the session log records it — "
            + "never yours\"); AssistantMadeStore: \"what the person made is never in it\"")

    static let g3 = OracleLaw(
        "O2 G3",
        "A proposal applies at most once, whatever happens to it: approved twice, at once or one after the other, after "
            + "it is withdrawn, rejected or expired, or after a relaunch.",
        authority: "ProposalStore.beginApply: \"so one change never applies twice\"; plan 19 S4",
        limits: ["An apply cut short by the app quitting is pending again, and the person may apply it again "
                 + "(InMemoryProposalStore.interruptedReason): what it did before the quit can be done twice. The person "
                 + "is told so; it is not drawn here."])

    static let images = ["images.canfar.net/gate/one:1", "images.canfar.net/gate/two:1", "images.canfar.net/gate/three:1"]
    static let personQueries = (0..<3).map { UUID(uuidString: "00000000-0000-0000-0000-00000000000\($0 + 1)")! }
    static let kinds: [ChangeKind] = [.notesAndSaved, .removeAssistantMade, .removeNotesAndSaved, .standingInstruction]

    // MARK: G1

    static let gateSteps = Gen<[GateStep]>.history(0...14, from: 0, step: { (_: Int) in gateStep },
                                                   apply: { count, _ in count += 1 })

    static let gateStep = Gen<GateStep>.weighted([
            (2, Gen<ChangeKind>.element(of: kinds).flatMap { kind in Gen<Bool>.bool.map { GateStep.allow(kind, $0) } }),
            (3, Gen<Int>.int(0...2).map(GateStep.personAddsImage)),
            (1, Gen<Int>.int(0...2).map(GateStep.personRemovesImage)),
            (3, Gen<Int>.int(0...2).map(GateStep.assistantAddsImage)),
            (3, Gen<Int>.int(0...2).map(GateStep.assistantRemovesImage)),
            (1, Gen<Int>.int(0...2).map(GateStep.personSavesQuery)),
            (2, Gen<Int>.int(0...2).map(GateStep.assistantSavesQuery)),
            (2, Gen<Int>.int(0...4).map(GateStep.assistantDeletesQuery)),
            (2, Gen.constant(GateStep.approveAll)),
            (1, Gen.constant(GateStep.rejectAll)),
        ])

    /// Found by probing (2026-12-15), each before its fix.
    static let gateCases: [OracleCase<[GateStep]>] = [
        OracleCase("an assistant's add of the person's image, then its removal",
                   [.personAddsImage(0), .assistantAddsImage(0), .assistantRemovesImage(0)],
                   reaches: ["a removal of the person's"]),
        OracleCase("the assistant's image removed and added again by the person, then removed by an assistant",
                   [.assistantAddsImage(0), .personRemovesImage(0), .personAddsImage(0), .assistantRemovesImage(0)],
                   reaches: ["a removal of the person's"]),
        OracleCase("an assistant's own image, removed by it",
                   [.assistantAddsImage(1), .assistantRemovesImage(1)], reaches: ["a removal of an assistant's"]),
        OracleCase("the person's query and an assistant's, each deleted by an assistant",
                   [.personSavesQuery(0), .assistantSavesQuery(0), .assistantDeletesQuery(0), .assistantDeletesQuery(1)],
                   reaches: ["a removal of the person's", "a removal of an assistant's"]),
        OracleCase("everything allowed: a removal of the person's applies at once",
                   [.allow(.removeNotesAndSaved, true), .personAddsImage(2), .assistantRemovesImage(2)],
                   reaches: ["a removal of the person's"]),
        OracleCase("everything asks: an add waits, then the person applies it",
                   [.allow(.notesAndSaved, false), .assistantAddsImage(0), .approveAll, .assistantRemovesImage(0)],
                   reaches: ["a removal of an assistant's", "applied by the person"]),
    ]

    func testG1AChangeAppliesAtOnceExactlyWhenItsKindIsAllowed() async throws {
        await Oracle.run(Self.g1, in: self, histories: Self.gateSteps, cases: Self.gateCases, runs: 120,
                         describe: { $0.map(\.description).joined(separator: "; ") }) { steps, context in
            let world = try await GateWorld()
            var model = GateModel()
            for step in steps {
                try await world.run(step, &model, context)
                try await world.agree(with: model)
            }
        }
    }

    // MARK: G2, its half about removals (the half about files: NewFilesOracleTests)

    static let g2 = OracleLaw(
        "O2 G2 (removals)",
        "A call's kind is what it does: one of a kind that adds or changes removes nothing that was there. After it, "
            + "all that was there before is there still, with what it added.",
        authority: "ChangeKind: what \"Removes, replaces or stops something: what cannot simply be added back\" is "
            + "destructive, and asks; plan 95 O2 G2",
        limits: ["Recent searches and recent launches are histories: the oldest goes as a new one comes, as \"recent\" "
                    + "says. Not drawn.",
                 "An edit of a record's fields (update_saved_query, update_observation_note, update_workflow) is a "
                    + "change, filed under \"Adds or changes\" by ChangeKind: not a removal."])

    static let removalSteps = Gen<[GateStep]>.history(0...10, from: 0, step: { (_: Int) in
        Gen<GateStep>.weighted([(1, Gen<Int>.int(1...22).map(GateStep.personHasSaved)), (5, gateStep)])
    }, apply: { count, _ in count += 1 })

    func testG2AnAddingCallRemovesNothing() async throws {
        let cases: [OracleCase<[GateStep]>] = [
            // P8: the saved queries were kept to twenty, the oldest dropped by the next save, an assistant's too.
            OracleCase("an assistant saves a query when the person has twenty",
                       [.personHasSaved(20), .assistantSavesQuery(0)], reaches: ["more than twenty queries saved"]),
        ]
        await Oracle.run(Self.g2, in: self, histories: Self.removalSteps, cases: cases, runs: 60,
                         describe: { $0.map(\.description).joined(separator: "; ") }) { steps, context in
            let world = try await GateWorld()
            var model = GateModel()
            for step in steps {
                try await world.run(step, &model, context)
                if model.queries.count > 20 { context.reach("more than twenty queries saved") }
                try await world.agree(with: model)
            }
        }
    }

    /// What every assistant is told always waits, even with every kind allowed.
    func testG1WhatEveryAssistantIsToldAlwaysWaits() async throws {
        let world = try await GateWorld()
        for kind in ChangeKind.allCases { world.state.agentsService.permissions.set(kind, allowed: true) }
        let outcome = await world.call("set_tool_description",
                                       #"{"toolName":"list_my_images","description":"Planted."}"#)
        XCTAssertEqual(outcome, .waits, "O2 G1: a tool description applies only when the person applies it")
        for proposal in await world.state.agentsService.proposals.list(origin: nil) {
            await world.state.agentsService.rejectProposal(proposal.id)
        }
    }

    /// G1 for Research's records, which G1's histories do not draw (the
    /// archive would be asked): an assistant's save or download of an
    /// observation Research has leaves the person's record theirs (P1). The
    /// real applier and Research's keeping, on a store of the test's own; what
    /// they answer goes to the app's record of what assistants made, as
    /// `wireAssistantMade` sends it.
    func testG1AnAssistantsSaveOrDownloadOfThePersonsRecordLeavesItTheirs() async throws {
        let store = ObservationStore(fileName: temporaryStoreName("gate-research"), spotlight: nil, changes: ChangeLog())
        let publisherID = "ivo://cadc.nrc.ca/CFHT?1234567/1234567p"
        let mine = store.keep(SaveObservationToResearchTool.record(from: .init(publisherId: publisherID))).record
        let made = AssistantMadeStore(persistence: nil)
        let resolver = ChangeKindResolver(username: "someone", isMade: { key in await MainActor.run { made.contains(key) } },
                                          subtree: { _ in [] }, exists: { _ in nil })
        func deleting(_ id: UUID) async -> ChangeKind {
            await resolver.kind(of: PendingProposal(toolName: "delete_downloaded_observation", kind: "delete_downloaded_observation",
                                                    summary: "", payload: Data(#"{"id":"\#(id.uuidString)"}"#.utf8),
                                                    origin: .external(clientID: "gate")))
        }
        let applier = SaveObservationToResearchApplier(save: { payload, attribution in
            await MainActor.run {
                var record = SaveObservationToResearchTool.record(from: payload)
                record.agentAttribution = attribution
                let kept = store.keep(record)
                return (kept.record.id, kept.added)
            }
        }, activity: AgentActivityStore(fileName: temporaryStoreName("gate-activity")))
        func save(_ publisherID: String) async throws {
            let proposal = PendingProposal(toolName: "save_observation_to_research", kind: "save_observation_to_research",
                                           summary: "", payload: try JSONEncoder().encode(SaveObservationToResearchTool.Payload(publisherId: publisherID)),
                                           origin: .external(clientID: "gate"))
            made.applied(proposal, result: try await applier.applyReturningResult(proposal), username: "someone")
        }
        try await save(publisherID)
        let kindOfMine = await deleting(mine.id)
        XCTAssertEqual(kindOfMine, .removeFilesOnMac, "O2 G1: the person's record, saved again by an assistant, stays theirs")
        let theirs = "ivo://cadc.nrc.ca/CFHT?7654321/7654321p"
        try await save(theirs)
        let assistants = try XCTUnwrap(store.whole(publisherID: theirs))
        let kindOfTheirs = await deleting(assistants.id)
        XCTAssertEqual(kindOfTheirs, .removeAssistantMade, "a record the assistant made is its own")

        // A download into the person's record: Research's keeping says it found it.
        var downloaded = mine
        downloaded.id = UUID()
        downloaded.localPath = "/tmp/gate.fits"
        let kept = DownloadObservationApplier.keep(downloaded, in: store)
        XCTAssertEqual(kept.id, mine.id, "into the record Research had")
        XCTAssertTrue(kept.found, "O2 G1: a download into the person's record found it there")
        var fresh = mine
        fresh.id = UUID()
        fresh.publisherID = "ivo://cadc.nrc.ca/CFHT?1111111/1111111p"
        XCTAssertFalse(DownloadObservationApplier.keep(fresh, in: store).found, "a new record is the download's own")
        let answer = AutoAppliedAck.Extra(succeeded: [mine.id.uuidString, "made"], found: [mine.id.uuidString])
        let proposal = PendingProposal(toolName: "download_observations_bulk", kind: "download_observations_bulk", summary: "",
                                       payload: Data("{}".utf8), origin: .external(clientID: "gate"))
        XCTAssertEqual(AssistantMade.made(by: proposal, result: try JSONEncoder().encode(answer), username: "someone"),
                       ["research:made"], "what a bulk download found is not what it made")
    }

    /// G1 for storage, which G1's histories do not draw: a folder or file the
    /// person makes where an assistant once made one is theirs (P2); what an
    /// assistant makes there stays its own. Storage is the mock network; the
    /// record of what assistants made is the app's, as `wireAssistantMade`
    /// wires it to watch storage.
    func testG1WhatThePersonMakesInStorageIsTheirs() async throws {
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil)!, Data())
        }
        defer { MockURLProtocol.requestHandler = nil }
        let service = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        // Kept to the end: its record of what assistants made is what watches storage.
        let world = try await GateWorld()
        defer { withExtendedLifetime(world) {} }
        let made = world.made
        func assistantMade(_ tool: String, _ fields: [String: String]) throws {
            made.applied(PendingProposal(toolName: tool, kind: tool, summary: "", payload: try JSONSerialization.data(withJSONObject: fields),
                                         origin: .external(clientID: "gate")), result: nil, username: "someone")
        }
        try assistantMade("create_vospace_folder", ["parentPath": "", "folderName": "results"])
        try assistantMade("upload_text_to_vospace", ["vospacePath": "results/table.csv"])
        try assistantMade("upload_text_to_vospace", ["vospacePath": "results/kept.csv"])
        XCTAssertTrue(made.contains("vospace:results") && made.contains("vospace:results/table.csv"))

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("gate-\(UUID().uuidString).csv")
        try Data("a,b\n1,2\n".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try await service.createFolder(username: "someone", parentPath: "", folderName: "results")
        try await service.uploadFile(username: "someone", remotePath: "results/table.csv", fileURL: file)
        try await Initiator.$current.withValue(.assistant) {
            try await service.uploadFile(username: "someone", remotePath: "results/kept.csv", fileURL: file)
        }
        try await eventually("storage's changes are heard") {
            !made.contains("vospace:results") && !made.contains("vospace:results/table.csv")
        }
        XCTAssertFalse(made.contains("vospace:results"), "O2 G1: the folder the person made is theirs")
        XCTAssertFalse(made.contains("vospace:results/table.csv"), "O2 G1: the file the person uploaded is theirs")
        XCTAssertTrue(made.contains("vospace:results/kept.csv"), "what an assistant uploads stays its own")
    }

    /// G1 for a removal or upload in storage, which G1's histories do not
    /// draw: its kind is read from storage as it lists, with the gate's own
    /// resolver. Storage here is a model that answers a listing as VOSpace
    /// does, at most `limit` nodes of a folder.
    func testG1AFolderIsAnAssistantsOnlyWhenStorageListsAllInIt() async throws {
        let crowded = (1...501).map { String(format: "crowded/f%03d.csv", $0) }
        let folders: [String: [(String, Bool)]] = [
            "": [("other.txt", false), ("results", true), ("crowded", true), ("cut", true)],
            "results": [("results/table.csv", false), ("results/sub", true)],
            "results/sub": [("results/sub/deep.csv", false)],
            "crowded": crowded.map { ($0, false) },
            "cut": [("cut/mine.csv", false)],
        ]
        MockURLProtocol.requestHandler = { request in
            let url = try XCTUnwrap(request.url)
            let home = try XCTUnwrap(url.path.range(of: "/home/someone"))
            let folder = String(url.path[home.upperBound...].drop { $0 == "/" })
            let limit = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first { $0.name == "limit" }?.value.flatMap { Int($0) } ?? .max
            guard let children = folders[folder] else {
                return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data("NodeNotFound".utf8))
            }
            // Storage ends a listing at a name it cannot write, after its 200: what follows is not told.
            let listing = Self.listing(folder, children.prefix(limit))
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data((folder == "cut" ? listing.components(separatedBy: "</vos:nodes>")[0] : listing).utf8))
        }
        defer { MockURLProtocol.requestHandler = nil }
        let files = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        let made = AssistantMadeStore(persistence: nil)
        let resolver = AppState.kindResolver(username: "someone", made: made, files: files)
        func assistantMade(_ paths: [String]) throws {
            for path in paths {
                made.applied(PendingProposal(toolName: "upload_text_to_vospace", kind: "upload_text_to_vospace", summary: "",
                                             payload: try JSONSerialization.data(withJSONObject: ["vospacePath": path]),
                                             origin: .external(clientID: "gate")), result: nil, username: "someone")
            }
        }
        func kind(_ tool: String, _ fields: [String: Any]) async throws -> ChangeKind {
            await resolver.kind(of: PendingProposal(toolName: tool, kind: tool, summary: "",
                                                    payload: try JSONSerialization.data(withJSONObject: fields),
                                                    origin: .external(clientID: "gate")))
        }
        func deleting(_ path: String) async throws -> ChangeKind {
            try await kind("delete_vospace_node", ["path": path, "recursive": true])
        }

        try assistantMade(["results", "results/sub", "results/sub/deep.csv"])
        let mixed = try await deleting("results")
        XCTAssertEqual(mixed, .removeFromStorage, "O2 G1: the person's file is in the folder")
        try assistantMade(["results/table.csv"])
        let all = try await deleting("results")
        XCTAssertEqual(all, .removeAssistantMade, "all in it, its folder within too, an assistant made")
        let upload = try await kind("upload_text_to_vospace", ["vospacePath": "results/new.txt", "content": "x"])
        XCTAssertEqual(upload, .addToStorage, "nothing of that name there: it adds")

        // A folder holding more than a listing gives: what it did not list may be the person's.
        try assistantMade(["crowded"] + crowded.dropLast())
        let full = try await deleting("crowded")
        XCTAssertNotEqual(full, .removeAssistantMade, "O2 G1: the 501st file, the person's, is in the folder too")
        let over = try await kind("upload_text_to_vospace", ["vospacePath": try XCTUnwrap(crowded.last), "content": "x"])
        XCTAssertEqual(over, .removeFromStorage, "O2 G1: an upload over the person's 501st file replaces it")

        // A folder whose listing storage cut short (QA 100, 100-2) was taken for one with nothing in it.
        try assistantMade(["cut"])
        let cut = try await deleting("cut")
        XCTAssertNotEqual(cut, .removeAssistantMade, "O2 G1: what the listing did not tell may be the person's")
        let into = try await kind("upload_text_to_vospace", ["vospacePath": "cut/mine.csv", "content": "x"])
        XCTAssertEqual(into, .removeFromStorage, "O2 G1: an upload over the person's file in it replaces it")
    }

    /// A folder's listing as VOSpace answers it.
    private static func listing(_ folder: String, _ children: ArraySlice<(String, Bool)>) -> String {
        let nodes = children.map { path, container in
            "<vos:node uri=\"vos://cadc.nrc.ca~arc/home/someone/\(path)\" xsi:type=\"\(container ? "vos:ContainerNode" : "vos:DataNode")\">"
                + "<vos:properties/></vos:node>"
        }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <vos:node xmlns:vos="http://www.ivoa.net/xml/VOSpace/v2.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
        uri="vos://cadc.nrc.ca~arc/home/someone\(folder.isEmpty ? "" : "/" + folder)" xsi:type="vos:ContainerNode">
        <vos:properties/><vos:nodes>\(nodes.joined())</vos:nodes></vos:node>
        """
    }

    // MARK: Calibrations: the checks reject a wrong answer

    func testG1ChecksRejectWrongAnswers() {
        var model = GateModel()
        model.images[0] = .person
        Oracle.calibrate("O2 G1: the person's image taken for an assistant's") {
            try GateWorld.judge("remove", expected: GateModel.removal(of: model.images[0]), model: model, observed: .applied)
        }
        Oracle.calibrate("O2 G1: an allowed add that waits") {
            try GateWorld.judge("add", expected: .notesAndSaved, model: GateModel(), observed: .waits)
        }
        Oracle.calibrate("O2 G1: a refusal where the model has the thing") {
            try GateWorld.judge("add", expected: .notesAndSaved, model: GateModel(), observed: .refused("no"))
        }
        XCTAssertNil(Oracle.rejection {
            try GateWorld.judge("remove", expected: GateModel.removal(of: .person), model: model, observed: .waits)
        })
        model.choices[.standingInstruction] = true
        XCTAssertFalse(model.allows(.standingInstruction), "what every assistant is told is never allowed")
        var added = GateModel()
        added.images[1] = .person
        added.assistantAdded(image: 1)
        XCTAssertEqual(added.images[1], .person, "an add that found it there leaves its maker")
    }

    // MARK: G3

    enum OnceStep: Equatable, CustomStringConvertible {
        case propose, approve(Int), approveTwiceAtOnce(Int), withdraw(Int), reject(Int), failNext, relaunch, expire

        var description: String {
            switch self {
            case .propose: "propose"
            case .approve(let n): "approve \(n)"
            case .approveTwiceAtOnce(let n): "approve \(n) twice at once"
            case .withdraw(let n): "withdraw \(n)"
            case .reject(let n): "reject \(n)"
            case .failNext: "the next apply fails"
            case .relaunch: "relaunch"
            case .expire: "three hours pass"
            }
        }
    }

    static let onceSteps = Gen<[OnceStep]>.history(1...14, from: 0, step: { (proposed: Int) in
        var steps: [(weight: Int, gen: Gen<OnceStep>)] = [(3, Gen.constant(OnceStep.propose)),
                                                           (1, Gen.constant(OnceStep.failNext)),
                                                           (1, Gen.constant(OnceStep.relaunch)),
                                                           (1, Gen.constant(OnceStep.expire))]
        if proposed > 0 {
            let some = Gen<Int>.int(0...(proposed - 1))
            steps += [(4, some.map(OnceStep.approve)), (2, some.map(OnceStep.approveTwiceAtOnce)),
                      (1, some.map(OnceStep.withdraw)), (1, some.map(OnceStep.reject))]
        }
        return Gen<OnceStep>.weighted(steps)
    }, apply: { proposed, step in if step == .propose { proposed += 1 } })

    func testG3AProposalAppliesAtMostOnce() async throws {
        let cases: [OracleCase<[OnceStep]>] = [
            OracleCase("approved twice", [.propose, .approve(0), .approve(0)], reaches: ["applied"]),
            OracleCase("approved twice at once", [.propose, .approveTwiceAtOnce(0)], reaches: ["applied"]),
            OracleCase("approved after it is withdrawn", [.propose, .withdraw(0), .approve(0)], reaches: ["resolved, then approved"]),
            OracleCase("approved after a relaunch", [.propose, .approve(0), .relaunch, .approve(0)], reaches: ["applied"]),
            OracleCase("failed, then applied", [.propose, .failNext, .approve(0), .approve(0)], reaches: ["applied", "a failed apply"]),
            OracleCase("expired, then approved", [.propose, .expire, .approve(0)], reaches: ["resolved, then approved"]),
        ]
        await Oracle.run(Self.g3, in: self, histories: Self.onceSteps, cases: cases, runs: 150,
                         describe: { $0.map(\.description).joined(separator: "; ") }) { steps, context in
            try await OnceWorld().run(steps, context)
        }
    }
}

// MARK: - G1's harness: the app, its stores its own, calls as an assistant's go

/// How an assistant's call came out.
enum GateOutcome: Equatable {
    case applied, waits, refused(String)
    /// The gate let it apply at once, and the apply failed.
    case failedApply(String)

    var atOnce: Bool {
        switch self {
        case .applied, .failedApply: true
        case .waits, .refused: false
        }
    }
}

/// A test run's copy of a store's file, when one was written.
private func removeStoreFile(_ name: String) {
    try? FileManager.default.removeItem(at: AppSupport.directory.appendingPathComponent("Verbinal/" + name))
}

@MainActor
final class GateWorld {
    let state: AppState
    let router: AIToolRouter
    let queries: SavedQueryStore
    /// The app's record of what assistants made, as `wireAssistantMade` wires it.
    let made = AssistantMadeStore(persistence: nil)
    private let suite: String

    init() async throws {
        suite = "gate-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let agents = AgentsService(proposals: InMemoryProposalStore(), defaults: defaults)
        queries = SavedQueryStore(fileName: "\(suite).json", changes: ChangeLog())
        state = AppState(userImages: UserImageStore(persistence: nil),
                         searchModel: SearchFormModel(savedQueryStore: queries), agents: agents)
        state.wireAssistantMade(made)
        router = AIToolRouter(tools: agents.tools, auditSink: CapturingAuditSink(), autoApplyHook: agents.autoApplyHook())
        // The registry takes its appliers asynchronously.
        await agents.registering?.value
    }

    deinit {
        UserDefaults().removePersistentDomain(forName: suite)
        removeStoreFile("\(suite).json")
    }

    func call(_ tool: String, _ json: String) async -> GateOutcome {
        let context = AIToolContext(origin: .external(clientID: "gate"), proposals: state.agentsService.proposals,
                                    budget: ProposalBudget(limit: 1_000))
        switch await router.dispatch(name: tool, rawArguments: Data(json.utf8), context: context) {
        case .data: return .applied
        case .proposed: return .waits
        case .failed(let reason):
            let words = "\(reason)"
            return words.contains("auto-apply failed") ? .failedApply(words) : .refused(words)
        case .image: return .refused("an image")
        }
    }

    /// Whether the call came out as the model's kind and the person's setting say.
    static func judge(_ call: String, expected kind: ChangeKind, model: GateModel, observed: GateOutcome) throws {
        let atOnce = model.allows(kind)
        if case .refused(let words) = observed {
            throw OracleViolation(what: "A call refused that the model can take", expected: "\(call) is taken",
                                  observed: words)
        }
        guard observed.atOnce == atOnce else {
            throw OracleViolation(what: "A change that \(atOnce ? "waits" : "applies at once") where its kind says otherwise",
                                  expected: "\(call): \(kind.rawValue), \(atOnce ? "allowed: applies at once" : "ask me: waits")",
                                  observed: "\(observed)")
        }
    }

    func run(_ step: GateStep, _ model: inout GateModel, _ context: OracleContext) async throws {
        let images = GateOracleTests.images
        switch step {
        case .allow(let kind, let allowed):
            state.agentsService.permissions.set(kind, allowed: allowed)
            model.choices[kind] = allowed
        case .personAddsImage(let i):
            state.userImages.add(RegistryImage(id: images[i], types: ["notebook"]))
            if model.images[i] == nil { model.images[i] = .person }
        case .personRemovesImage(let i):
            state.userImages.remove(images[i])
            model.images[i] = nil
        case .assistantAddsImage(let i):
            let outcome = await call("add_registry_image", #"{"imageID":"\#(images[i])","types":["notebook"]}"#)
            try Self.judge(step.description, expected: .notesAndSaved, model: model, observed: outcome)
            switch outcome {
            case .applied: model.assistantAdded(image: i)
            case .waits: model.waiting.append(.addImage(i))
            case .refused, .failedApply: break
            }
        case .assistantRemovesImage(let i):
            let outcome = await call("remove_registry_image", #"{"imageID":"\#(images[i])"}"#)
            guard let maker = model.images[i] else {
                guard case .refused = outcome else {
                    throw OracleViolation(what: "A removal of what is not there taken", expected: "refused", observed: "\(outcome)")
                }
                return
            }
            context.reach(maker == .assistant ? "a removal of an assistant's" : "a removal of the person's")
            try Self.judge(step.description, expected: GateModel.removal(of: maker), model: model, observed: outcome)
            switch outcome {
            case .applied: model.images[i] = nil
            case .waits: model.waiting.append(.removeImage(i))
            case .refused, .failedApply: break
            }
        case .personSavesQuery(let n):
            let id = GateOracleTests.personQueries[n]
            queries.save(SavedQuery(id: id, name: "mine \(n)", adql: "SELECT TOP 1 * FROM caom2.Observation"))
            if !model.queries.contains(where: { $0.id == id }) { model.queries.append((id, .person)) }
        case .personHasSaved(let count):
            for k in 0..<count {
                let id = UUID()
                queries.save(SavedQuery(id: id, name: "kept \(model.queries.count + k)", adql: "SELECT TOP 3 * FROM caom2.Plane"))
                model.queries.append((id, .person))
            }
        case .assistantSavesQuery(let n):
            let before = Set(queries.queries.map(\.id))
            let outcome = await call("save_query", #"{"name":"a\#(n)","adql":"SELECT TOP 2 * FROM caom2.Plane"}"#)
            try Self.judge(step.description, expected: .notesAndSaved, model: model, observed: outcome)
            switch outcome {
            case .applied:
                for id in Set(queries.queries.map(\.id)).subtracting(before) { model.queries.append((id, .assistant)) }
            case .waits:
                if let id = await waitingQueryID() { model.waiting.append(.saveQuery(id)) }
            case .refused, .failedApply: break
            }
        case .assistantDeletesQuery(let n):
            guard !model.queries.isEmpty else { return }
            let (id, maker) = model.queries[n % model.queries.count]
            let outcome = await call("delete_saved_query", #"{"id":"\#(id.uuidString)"}"#)
            context.reach(maker == .assistant ? "a removal of an assistant's" : "a removal of the person's")
            try Self.judge(step.description, expected: GateModel.removal(of: maker), model: model, observed: outcome)
            switch outcome {
            case .applied: model.queries.removeAll { $0.id == id }
            case .waits: model.waiting.append(.deleteQuery(id))
            case .refused, .failedApply: break
            }
        case .approveAll:
            let agents = state.agentsService
            for (proposal, change) in zip(await agents.proposals.list(origin: nil), model.waiting) {
                // The nth proposal is the nth change only while they are of a kind.
                try Oracle.check(proposal.kind, change.proposalKind, "The proposal that is the change")
                do {
                    try await agents.applyProposal(proposal.id, by: .person)
                    context.reach("applied by the person")
                } catch {
                    // Only a removal of what has gone since it was asked may fail.
                    guard model.isGone(change) else {
                        throw OracleViolation(what: "An approved change that did not apply", expected: "\(change) applies",
                                              observed: "\(error)")
                    }
                    await agents.rejectProposal(proposal.id)
                }
                model.applied(change)
            }
            model.waiting = []
        case .rejectAll:
            for proposal in await state.agentsService.proposals.list(origin: nil) {
                await state.agentsService.rejectProposal(proposal.id)
            }
            model.waiting = []
        }
    }

    /// The id the last save_query that waits will save under.
    private func waitingQueryID() async -> UUID? {
        guard let proposal = await state.agentsService.proposals.list(origin: nil).last,
              let payload = try? JSONDecoder().decode(SaveQueryTool.Payload.self, from: proposal.payload) else { return nil }
        return UUID(uuidString: payload.id)
    }

    /// The model's world is the app's: the same images and queries, and as
    /// many changes waiting. Not a law: where it fails, the model is wrong,
    /// or the app is.
    func agree(with model: GateModel) async throws {
        let listed = Set(GateOracleTests.images.indices.filter { state.userImages.contains(GateOracleTests.images[$0]) })
        try Oracle.check(listed, Set(model.images.keys), "The images there")
        try Oracle.check(Set(queries.queries.map(\.id)), Set(model.queries.map(\.id)), "The saved queries there")
        try Oracle.check(await state.agentsService.proposals.list(origin: nil).count, model.waiting.count, "What waits")
    }
}

// MARK: - G3's harness: the store and the service, an applier that counts

private actor ApplyCounter {
    var applied: [UUID: Int] = [:]
    var failNext = false

    func setFailNext() { failNext = true }

    /// One apply: false when it fails, as the test asked.
    func apply(_ id: UUID) -> Bool {
        if failNext {
            failNext = false
            return false
        }
        applied[id, default: 0] += 1
        return true
    }
}

private struct CountingApplier: ProposalApplier {
    let kind = "gate_probe"
    let counter: ApplyCounter

    func apply(_ proposal: PendingProposal) async throws {
        try await Task.sleep(for: .milliseconds(2))
        guard await counter.apply(proposal.id) else { throw ProposalApplyError.backendError("the probe failed") }
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date()
    var now: Date { lock.withLock { current } }
    func pass(_ seconds: TimeInterval) { lock.withLock { current = current.addingTimeInterval(seconds) } }
}

@MainActor
private final class OnceWorld {
    let counter = ApplyCounter()
    let clock = TestClock()
    let suite = "gate-once-\(UUID().uuidString)"
    lazy var journal = DiskPersistence<ProposalJournal>(subdirectory: "Verbinal", fileName: "\(suite).json",
                                                        logger: .init(subsystem: "gate", category: "once"))
    var store: InMemoryProposalStore!
    var agents: AgentsService!
    var proposals: [UUID] = []
    /// Each proposal resolved without being applied: withdrawn, rejected, expired.
    var resolved: Set<UUID> = []

    func launch() async throws {
        let clock = self.clock
        store = InMemoryProposalStore(journal: journal, now: { clock.now })
        agents = AgentsService(proposals: store, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        agents.register(appliers: [CountingApplier(counter: counter)])
        await agents.registering?.value
    }

    func run(_ steps: [GateOracleTests.OnceStep], _ context: OracleContext) async throws {
        defer {
            UserDefaults().removePersistentDomain(forName: suite)
            journal.delete()
        }
        try await launch()
        for step in steps {
            switch step {
            case .propose:
                let proposal = await store.enqueue(PendingProposal(
                    toolName: "gate_probe", kind: "gate_probe", summary: "probe \(proposals.count)",
                    payload: Data("{}".utf8), createdAt: clock.now, origin: .external(clientID: "gate")))
                proposals.append(proposal.id)
            case .approve(let n):
                try await approve(n, context)
            case .approveTwiceAtOnce(let n):
                let agents = self.agents!, id = proposals[n]
                async let first: Void? = try? agents.applyProposal(id, by: .person)
                async let second: Void? = try? agents.applyProposal(id, by: .person)
                _ = await (first, second)
            case .withdraw(let n):
                if await store.withdraw(proposals[n]) { resolved.insert(proposals[n]) }
            case .reject(let n):
                if await waits(proposals[n]) { resolved.insert(proposals[n]) }
                await agents.rejectProposal(proposals[n])
            case .failNext:
                await counter.setFailNext()
            case .relaunch:
                try await launch()
            case .expire:
                for id in proposals {
                    if await waits(id) { resolved.insert(id) }
                }
                clock.pass(PendingProposal.lifetime + 1)
                _ = await store.list(origin: nil)
            }
            try await check(context)
        }
    }

    /// Pending, or failed and pending again: what a resolution resolves.
    private func waits(_ id: UUID) async -> Bool {
        let state = await store.state(id)
        return state == .pending || state == .failed
    }

    private func approve(_ n: Int, _ context: OracleContext) async throws {
        let id = proposals[n]
        if resolved.contains(id) { context.reach("resolved, then approved") }
        do {
            try await agents.applyProposal(id, by: .person)
        } catch {
            if case .failed = await store.state(id) { context.reach("a failed apply") }
        }
    }

    private func check(_ context: OracleContext) async throws {
        let applied = await counter.applied
        if !applied.isEmpty { context.reach("applied") }
        let twice = applied.filter { $0.value > 1 }
        try Oracle.require(twice.isEmpty, "A proposal applied more than once",
                           observed: twice.map { "probe \(proposals.firstIndex(of: $0.key) ?? -1): \($0.value) times" }.joined(separator: ", "))
        let late = resolved.filter { applied[$0] != nil }
        try Oracle.require(late.isEmpty, "A proposal applied after it was withdrawn, rejected or expired",
                           observed: late.map { "probe \(proposals.firstIndex(of: $0) ?? -1)" }.joined(separator: ", "))
    }
}
