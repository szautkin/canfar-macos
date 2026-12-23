// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import os
import VerbinalKit
@testable import Verbinal

/// Plan 30 A6: what an assistant made is told apart, so removing it can be
/// allowed while removing what the person made asks.
@MainActor
final class AssistantMadeTests: XCTestCase {

    private func proposal(_ tool: String, _ fields: [String: Any]) -> PendingProposal {
        PendingProposal(toolName: tool, kind: tool, summary: tool,
                        payload: try! JSONSerialization.data(withJSONObject: fields), origin: .external(clientID: "test"))
    }

    private func answer(id: String? = nil, succeeded: [String]? = nil) -> Data {
        try! JSONEncoder().encode(AutoAppliedAck.Extra(id: id, succeeded: succeeded))
    }

    func testWhatEachChangeMakesAndRemoves() {
        let me = "qa"
        XCTAssertEqual(AssistantMade.made(by: proposal("save_query", ["id": "Q1", "name": "n"]), result: nil, username: me),
                       ["savedQuery:Q1"])
        XCTAssertEqual(AssistantMade.made(by: proposal("create_vospace_folder", ["parentPath": "", "folderName": "qa-full"]),
                                          result: nil, username: me), ["vospace:qa-full"])
        XCTAssertEqual(AssistantMade.made(by: proposal("upload_text_to_vospace", ["vospacePath": "/home/qa/qa-full/notes.txt", "content": "x"]),
                                          result: nil, username: me), ["vospace:qa-full/notes.txt"], "the path from home, as Storage reads it")
        XCTAssertEqual(AssistantMade.made(by: proposal("launch_session", ["name": "nb"]), result: answer(id: "abc123"), username: me),
                       ["session:abc123"])
        XCTAssertEqual(AssistantMade.made(by: proposal("download_observations_bulk", [:]), result: answer(succeeded: ["R1", "R2"]),
                                          username: me), ["research:R1", "research:R2"])
        XCTAssertEqual(AssistantMade.removed(by: proposal("delete_vospace_node", ["path": "qa-full", "recursive": true]), username: me),
                       ["vospace:qa-full"])
        XCTAssertEqual(AssistantMade.removed(by: proposal("delete_session", ["id": "abc123"]), username: me), ["session:abc123"])
        XCTAssertNil(AssistantMade.removed(by: proposal("clear_user_site", [:]), username: me))
    }

    private func resolver(made: Set<String>, subtree: [String: [String]] = [:], existing: Set<String> = [],
                          vospaceAnswers: Bool = true) -> ChangeKindResolver {
        ChangeKindResolver(username: "qa",
                           isMade: { made.contains($0) },
                           subtree: { vospaceAnswers ? (subtree[$0] ?? []) : nil },
                           exists: { vospaceAnswers ? existing.contains($0) : nil })
    }

    func testARemovalOfOnlyWhatAnAssistantMadeIsThatKind() async {
        let made = resolver(made: ["savedQuery:Q1"])
        let mine = await made.kind(of: proposal("delete_saved_query", ["id": "Q1"]))
        XCTAssertEqual(mine, .removeAssistantMade)
        let theirs = await made.kind(of: proposal("delete_saved_query", ["id": "Q9"]))
        XCTAssertEqual(theirs, .removeNotesAndSaved, "the person's query: their own kind, which asks")
        let everything = await resolver(made: []).kind(of: proposal("clear_user_site", [:]))
        XCTAssertEqual(everything, .everythingAtOnce)
    }

    /// A folder goes with everything in it: it is an assistant's only when
    /// everything under it is.
    func testAFolderIsAnAssistantsOnlyWithAllInIt() async {
        let delete = proposal("delete_vospace_node", ["path": "qa-full", "recursive": true])
        let all = resolver(made: ["vospace:qa-full", "vospace:qa-full/notes.txt"], subtree: ["qa-full": ["qa-full/notes.txt"]])
        let allKind = await all.kind(of: delete)
        XCTAssertEqual(allKind, .removeAssistantMade)
        let mixed = resolver(made: ["vospace:qa-full", "vospace:qa-full/notes.txt"],
                             subtree: ["qa-full": ["qa-full/notes.txt", "qa-full/thesis.pdf"]])
        let mixedKind = await mixed.kind(of: delete)
        XCTAssertEqual(mixedKind, .removeFromStorage, "the person's file inside it")
        let unknown = resolver(made: ["vospace:qa-full"], vospaceAnswers: false)
        let unknownKind = await unknown.kind(of: delete)
        XCTAssertEqual(unknownKind, .removeFromStorage, "VOSpace cannot say: it asks")
    }

    func testAnUploadOverAFileReplacesIt() async {
        let upload = proposal("upload_text_to_vospace", ["vospacePath": "qa-full/notes.txt", "content": "x"])
        let new = await resolver(made: []).kind(of: upload)
        XCTAssertEqual(new, .addToStorage)
        let overTheirs = await resolver(made: [], existing: ["qa-full/notes.txt"]).kind(of: upload)
        XCTAssertEqual(overTheirs, .removeFromStorage)
        let overMine = await resolver(made: ["vospace:qa-full/notes.txt"], existing: ["qa-full/notes.txt"]).kind(of: upload)
        XCTAssertEqual(overMine, .removeAssistantMade)
        let unknown = await resolver(made: [], vospaceAnswers: false).kind(of: upload)
        XCTAssertEqual(unknown, .removeFromStorage, "cannot tell: it may write over a file")
    }

    /// A delete said it waits, and the queries an assistant saved were deleted
    /// at once, rightly (QA 80, 80-S-1): the description says which.
    func testADeleteSaysWhenWhatItRemovesIsAnAssistants() {
        let rule = ChangeCatalog.toolRule("delete_saved_query", permissions: .defaults) ?? ""
        XCTAssertTrue(rule.contains("The person asks to approve it: it waits in Pending until they do."), rule)
        XCTAssertTrue(rule.contains("When all it removes is what an assistant made, it is of the kind \"Remove what an assistant made\" "
                                    + "instead: the person allows that without asking: it applies at once."), rule)
        let asks = ChangeCatalog.toolRule("delete_vospace_node", permissions: .askForEverything) ?? ""
        XCTAssertTrue(asks.hasSuffix("instead: the person asks to approve that: it waits in Pending."), asks)
        let upload = ChangeCatalog.toolRule("upload_file_to_vospace", permissions: .defaults) ?? ""
        XCTAssertTrue(upload.contains("An upload over a file that is there replaces it: of the kind \"Remove or replace in your CANFAR storage\""),
                      upload)
        let save = ChangeCatalog.toolRule("save_query", permissions: .defaults) ?? ""
        XCTAssertFalse(save.contains("assistant made"), save)
        let ended = ChangeCatalog.toolRule("delete_session", permissions: .defaults) ?? ""
        XCTAssertTrue(ended.hasSuffix("A session that has already ended applies at once whatever the setting: it stops no work."), ended)
    }

    /// The tools named are the ones `removed(by:)` and `uploadTarget(of:)` read, and no others.
    func testTheToolsWhoseKindDependsOnWhatTheyActOnAreNamed() {
        let fields = ["id": "X", "imageID": "X", "path": "a/b", "vospacePath": "a/b", "remotePath": "a/b"]
        for tool in ChangeCatalog.kindByTool.keys {
            let removes = AssistantMade.removed(by: proposal(tool, fields), username: "qa") != nil
            XCTAssertEqual(removes, ChangeCatalog.removesWhatAnAssistantMade.contains(tool), tool)
            let uploads = AssistantMade.uploadTarget(of: proposal(tool, fields), username: "qa") != nil
            XCTAssertEqual(uploads, ChangeCatalog.uploadsOverAFile.contains(tool), tool)
        }
    }

    // MARK: - An upload's folder (QA 80, 80-F-1)

    private func storage(_ answer: @escaping (URL) -> (Int, String)) -> VOSpaceBrowserService {
        MockURLProtocol.requestHandler = { request in
            let (status, body) = answer(request.url!)
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        return VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
    }

    private func node(_ path: String, container: Bool) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <vos:node xmlns:vos="http://www.ivoa.net/xml/VOSpace/v2.0"
                  xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                  uri="vos://cadc.nrc.ca~arc/home/qa/\(path)"
                  xsi:type="\(container ? "vos:ContainerNode" : "vos:DataNode")">
          <vos:properties/><vos:nodes/>
        </vos:node>
        """
    }

    /// A folder that is not there was "cannot say", so an upload into it was
    /// taken for one that may write over a file: it waited as "Remove or
    /// replace", then failed with HTTP 404.
    func testAFolderNotThereHoldsNothing() async {
        defer { MockURLProtocol.requestHandler = nil }
        let missing = storage { _ in (404, "NodeNotFound") }
        let gone = await AppState.node(at: "qa80-fb5/text.fits", files: missing, username: "qa")
        XCTAssertEqual(gone.map { $0 == nil }, true, "nothing there, not \"cannot say\"")
        let refused = storage { _ in (403, "PermissionDenied") }
        let unknown = await AppState.node(at: "qa80-fb5/text.fits", files: refused, username: "qa")
        XCTAssertNil(unknown.map { $0 == nil }, "storage did not say: cannot say")
    }

    /// Signed out, or the home folder itself named by nothing: cannot say, never "not there".
    func testNoNameToLookForIsCannotSay() async {
        defer { MockURLProtocol.requestHandler = nil }
        let missing = storage { _ in (404, "NodeNotFound") }
        let signedOut = await AppState.node(at: "a.txt", files: missing, username: "")
        XCTAssertNil(signedOut.map { $0 == nil })
        let home = await AppState.node(at: "", files: missing, username: "qa")
        XCTAssertNil(home.map { $0 == nil })
    }

    func testTheFolderAnUploadWritesInto() async {
        defer { MockURLProtocol.requestHandler = nil }
        let missing = await AppState.uploadFolder(of: "/home/qa/qa80-fb5/text.fits",
                                                  files: storage { _ in (404, "NodeNotFound") }, username: "qa")
        XCTAssertEqual(missing, .missing("qa80-fb5"), "named from home")
        let there = await AppState.uploadFolder(of: "verbinal-qa-74/qa80.txt",
                                                files: storage { _ in (200, self.node("verbinal-qa-74", container: true)) },
                                                username: "qa")
        XCTAssertEqual(there, .there)
        let file = await AppState.uploadFolder(of: "notes.txt/inner.txt",
                                               files: storage { _ in (200, self.node("notes.txt", container: false)) },
                                               username: "qa")
        XCTAssertEqual(file, .file("notes.txt"))
        let home = await AppState.uploadFolder(of: "top.txt", files: storage { _ in (500, "") }, username: "qa")
        XCTAssertEqual(home, .there, "the home folder is always there: not asked")
        let signedOut = await AppState.uploadFolder(of: "a/b.txt", files: storage { _ in (404, "") }, username: "")
        XCTAssertEqual(signedOut, .unknown)
    }

    private var context: AIToolContext {
        AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
    }

    /// Refused when proposed, in words, by each upload: nothing waits.
    func testAnUploadStorageWouldRefuseIsRefusedWhenProposed() async throws {
        let missing = UploadTextToVOSpaceTool(folder: { _ in .missing("verbinal-qa-74/qa80-fb5") })
        do {
            _ = try await missing.plan(.init(vospace_path: "verbinal-qa-74/qa80-fb5/text.fits", content: "x"), context: context)
            XCTFail("a folder not there is refused")
        } catch let reason as ToolFailureReason {
            XCTAssertEqual(reason.description, "unknownTarget: No folder verbinal-qa-74/qa80-fb5 in your storage: "
                           + "make it first with vospace_mkdir, then upload")
        }
        let file = UploadToVOSpaceTool(folder: { _ in .file("notes.txt") })
        do {
            _ = try await file.plan(.init(downloaded_observation_id: UUID().uuidString, vospace_path: "notes.txt/x.fits"),
                                    context: context)
            XCTFail("a file is not a folder")
        } catch let reason as ToolFailureReason {
            XCTAssertEqual(reason.description,
                           "invalidArgument: notes.txt is a file in your storage, not a folder: upload into a folder")
        }
        let asked = OSAllocatedUnfairLock(initialState: false)
        let hash = UploadTextToVOSpaceTool(folder: { _ in asked.withLock { $0 = true }; return .there })
        do {
            _ = try await hash.plan(.init(vospace_path: "verbinal-qa-74/qa80#hash.txt", content: "hash"), context: context)
            XCTFail("storage cannot take a #")
        } catch let reason as ToolFailureReason {
            XCTAssertTrue(reason.description.hasPrefix("invalidArgument: CANFAR storage cannot take the name “qa80#hash.txt”"),
                          reason.description)
        }
        XCTAssertFalse(asked.withLock { $0 }, "a name refused is not asked about")
        let there = UploadTextToVOSpaceTool(folder: { _ in .there })
        let plan = try await there.plan(.init(vospace_path: "verbinal-qa-74/qa80.txt", content: "x"), context: context)
        XCTAssertEqual(plan.kind, "upload_text_to_vospace")
        let unknown = UploadTextToVOSpaceTool()
        _ = try await unknown.plan(.init(vospace_path: "a/b.txt", content: "x"), context: context)
    }

    func testTheStoreKeepsWhatWasMadeAndForgetsWhatWasRemoved() throws {
        let folder = "VerbinalTests-\(UUID().uuidString)"
        let persistence = DiskPersistence<[AssistantMadeStore.Entry]>(subdirectory: folder, fileName: "made.json",
                                                                      logger: Logger(subsystem: "tests", category: "made"))
        let made = try XCTUnwrap(persistence.fileURL).deletingLastPathComponent()
        addTeardownBlock { try FileManager.default.removeItem(at: made) }
        let store = AssistantMadeStore(persistence: persistence)
        store.applied(proposal("save_query", ["id": "Q1"]), result: nil, username: "qa")
        XCTAssertTrue(store.contains("savedQuery:Q1"))
        XCTAssertTrue(AssistantMadeStore(persistence: persistence).contains("savedQuery:Q1"), "kept on this Mac")
        store.applied(proposal("delete_saved_query", ["id": "Q1"]), result: nil, username: "qa")
        XCTAssertFalse(store.contains("savedQuery:Q1"))
    }

    /// With the default setting, removing what an assistant made applies at
    /// once and removing the person's waits — and each says why.
    func testTheDecisionFollowsWhatItActsOn() {
        let made = ChangeCatalog.decision(kind: .removeAssistantMade, permissions: .defaults)
        XCTAssertTrue(made.appliesAtOnce)
        XCTAssertEqual(made.rule, "applied at once: the person allows \"Remove what an assistant made\"")
        let theirs = ChangeCatalog.decision(kind: .removeFromStorage, permissions: .defaults)
        XCTAssertFalse(theirs.appliesAtOnce)
        XCTAssertEqual(AgentsService.waitingRule(proposal("delete_vospace_node", ["path": "x"]), kind: .removeAssistantMade,
                                                 permissions: .askForEverything),
                       "waits in Pending: the person asks to approve \"Remove what an assistant made\"")
    }
}
