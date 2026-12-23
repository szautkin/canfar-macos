// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import os
import VerbinalKit
@testable import Verbinal

/// What a storage change may act on, and what stops it: never the home
/// folder, never a success over a half-done delete, never a second copy of a
/// name, and one transfer never touches another's progress.
final class VOSpaceBoundsTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private let asked = OSAllocatedUnfairLock<[String]>(initialState: [])

    /// A service whose requests are noted as `METHOD path-below-home`.
    private func service(_ answer: @escaping @Sendable (_ method: String, _ path: String) -> (Int, String)) -> VOSpaceBrowserService {
        let asked = asked
        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            let path = url.path.components(separatedBy: "/home/").last ?? url.path
            let method = request.httpMethod ?? ""
            asked.withLock { $0.append("\(method) \(path)") }
            let (status, body) = answer(method, path)
            return (HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
        }
        return VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
    }

    private var requests: [String] { asked.withLock { $0 } }

    private static func node(_ path: String, type: String = "ContainerNode", length: Int? = nil,
                             children: String = "") -> String {
        let size = length.map { #"<vos:property uri="ivo://ivoa.net/vospace/core#length">\#($0)</vos:property>"# } ?? ""
        return """
            <vos:node xmlns:vos="http://www.ivoa.net/xml/VOSpace/v2.0" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" \
            uri="vos://cadc.nrc.ca~arc/home/me\(path.isEmpty ? "" : "/")\(path)" xsi:type="vos:\(type)">\
            <vos:properties>\(size)</vos:properties><vos:nodes>\(children)</vos:nodes></vos:node>
            """
    }

    private static func child(_ path: String, type: String) -> String {
        #"<vos:node uri="vos://cadc.nrc.ca~arc/home/me/\#(path)" xsi:type="vos:\#(type)"><vos:properties/></vos:node>"#
    }

    private var context: AIToolContext {
        AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
    }

    // MARK: - The home folder

    func testTheHomeFolderIsNeverDeleted() async {
        let storage = service { _, _ in (200, "") }
        for path in ["", "/", "/home/me", "/arc/home/me/"] {
            for recursive in [false, true] {
                do {
                    _ = try await storage.deleteNode(username: "me", path: path, recursive: recursive)
                    XCTFail("the home folder was deleted: \(path)")
                } catch {
                    XCTAssertEqual(error as? VOSpaceError, .invalidPath)
                }
            }
        }
        XCTAssertEqual(requests, [], "nothing listed, nothing deleted")
    }

    func testAChangeToTheHomeFolderOrOutOfItIsNotProposed() async {
        let delete = DeleteVOSpaceNodeTool(username: { "me" })
        for path in ["/", "/home/me", "..", "a/../.."] {
            await refused { _ = try await delete.plan(.init(path: path, recursive: true), context: self.context) }
            await refused { _ = try await DownloadFromVOSpaceTool().plan(.init(vospace_path: path == "/home/me" ? " " : path),
                                                                        context: self.context) }
        }
        for name in ["..", "a/b", "a b"] {
            await refused { _ = try await VOSpaceMkdirTool().plan(.init(parent_path: "", folder_name: name), context: self.context) }
        }
        for path in ["/", "../x.py", "a/../x.py"] {
            await refused { _ = try await UploadTextToVOSpaceTool().plan(.init(vospace_path: path, content: "x"), context: self.context) }
        }
        let home = await AppState.uploadFolder(of: "/home/me", files: service { _, _ in (500, "") }, username: "me")
        XCTAssertEqual(home, .home)
        await refused { _ = try await UploadFileToVOSpaceTool().plan(.init(localPath: "notes.txt", remotePath: "a"),
                                                                    context: self.context) }
    }

    private func refused(_ work: () async throws -> Void, line: UInt = #line) async {
        do {
            try await work()
            XCTFail("not refused", line: line)
        } catch let reason as ToolFailureReason {
            guard case .invalidArgument = reason else { return XCTFail("\(reason)", line: line) }
        } catch {
            XCTFail("\(error)", line: line)
        }
    }

    // MARK: - Recursive delete

    func testOnlyFoldersAreListedAndAFailedListingStopsTheDelete() async {
        let storage = service { method, path in
            guard method == "GET" else { return (200, "") }
            switch path {
            case "me/top":
                return (200, Self.node("top", children: Self.child("top/a.txt", type: "DataNode")
                                       + Self.child("top/sub", type: "ContainerNode")))
            default: return (500, "out of service")
            }
        }
        do {
            _ = try await storage.deleteNode(username: "me", path: "top", recursive: true)
            XCTFail("a folder that could not be listed is not empty")
        } catch {
            guard case .httpError(500, _)? = error as? NetworkError else { return XCTFail("\(error)") }
        }
        XCTAssertFalse(requests.contains("GET me/top/a.txt"), "\(requests)")
        XCTAssertEqual(requests.filter { $0.hasPrefix("DELETE") }, ["DELETE me/top/a.txt"])
    }

    @MainActor
    func testClearUserSiteSaysWhenItCouldNotClear() async throws {
        let storage = service { method, path in
            path == "me/.local/lib" ? (503, "out of service") : (200, "")
        }
        let appState = AppState()
        appState.auth.onAuthenticated = nil
        appState.auth.apply(username: "me", userInfo: nil)
        let applier = try XCTUnwrap(makeVOSpaceAppliers(
            service: storage,
            observationStore: ObservationStore(fileName: "bounds-\(UUID().uuidString).json", spotlight: nil),
            appState: appState,
            activity: AgentActivityStore(fileName: "bounds-activity-\(UUID().uuidString).json")
        ).first { $0.kind == "clear_user_site" })
        let plan = try await ClearUserSiteTool().plan(EmptyArgs(), context: context)
        do {
            try await applier.apply(PendingProposal(
                toolName: "clear_user_site", kind: plan.kind, summary: plan.summary, payload: plan.payload,
                origin: .external(clientID: "test"), requestID: UUID()))
            XCTFail("a listing that failed is not nothing to clear")
        } catch let error as ProposalApplyError {
            XCTAssertTrue(error.message.hasPrefix("clear_user_site failed:"), error.message)
        }
    }

    // MARK: - URIs, names and folders

    func testSharingNamesTheNodeByItsEncodedURI() async throws {
        let body = OSAllocatedUnfairLock(initialState: "")
        MockURLProtocol.requestHandler = { request in
            if request.httpMethod == "POST" {
                let sent = request.httpBody ?? Data()
                body.withLock { $0 = String(decoding: sent, as: UTF8.self) }
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(Self.node("my%20notes%23.txt", type: "DataNode").utf8))
        }
        let storage = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        try await storage.setNodeACL(username: "me", path: "my notes#.txt", groupRead: nil, groupWrite: nil, isPublic: false)
        XCTAssertTrue(body.withLock { $0 }.contains(#"uri="vos://cadc.nrc.ca~arc/home/me/my%20notes%23.txt""#), body.withLock { $0 })
    }

    func testAFileInTheWayOfAFolderIsSaid() async {
        let storage = service { _, path in (200, Self.node(String(path.dropFirst(3)), type: "DataNode")) }
        do {
            try await storage.ensureFolder(username: "me", path: "/home/me/notes/inner")
            XCTFail("a file is not a folder")
        } catch {
            guard case .operationFailed? = error as? VOSpaceError else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(requests, ["GET me/notes"])
    }

    /// `notes/README` sent became `notes/README/README`.
    func testAFileWithNoExtensionIsSentToItsOwnName() async throws {
        let storage = service { method, path in
            if method == "GET" { return path == "me/notes" ? (200, Self.node("notes")) : (404, "") }
            return (201, "")
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("bounds-\(UUID().uuidString)/README")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try Data("read me".utf8).write(to: file)
        let path = try await VOSpaceResearchStorage(vospace: storage, username: "me").send(file, toFolder: "notes")
        XCTAssertEqual(path, "notes/README")
        XCTAssertEqual(requests.filter { $0.hasPrefix("PUT") }, ["PUT me/notes/README"])
    }

    func testAFolderOfTheSameNameIsNotTakenForTheFile() async throws {
        let storage = service { _, _ in (200, Self.node("notes/data.bin", length: 3)) }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("bounds-\(UUID().uuidString)-data.bin")
        try Data([1, 2, 3]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let research = VOSpaceResearchStorage(vospace: storage, username: "me")
        let size = try await research.size("notes/data.bin")
        XCTAssertNil(size)
        do {
            _ = try await research.send(file, toFolder: "notes")
            XCTFail("a folder holds the name")
        } catch is VOSpaceResearchStorage.Taken {}
    }

    // MARK: - Reads

    func testOneNodeIsAskedForItself() async throws {
        let tool = GetVOSpaceNodeTool(node: { path in
            path == "home/me" ? VOSpaceNodeOut(name: "me", path: "", type: "container", sizeBytes: nil,
                                               contentType: nil, lastModified: nil, isPublic: false) : nil
        })
        await refused { _ = try await tool.handle(.init(path: "/home/me"), context: self.context) }
        do {
            _ = try await tool.handle(.init(path: "author_notes/x"), context: context)
            XCTFail("not there")
        } catch let reason as ToolFailureReason {
            guard case .unknownTarget = reason else { return XCTFail("\(reason)") }
        }
        let missing = ListVOSpacePathTool.failure(NetworkError.httpError(404, "author_notes not found"))
        guard case .backendError = missing else { return XCTFail("a 404 is not a sign-in: \(missing)") }
        guard case .authRequired = ListVOSpacePathTool.failure(NetworkError.unauthorized) else { return XCTFail() }
    }

    func testAHugeOffsetIsRefusedNotTrapped() async {
        let storage = service { _, _ in (200, "") }
        do {
            _ = try await storage.fetchBytes(username: "me", path: "a", offset: Int.max, maxBytes: 10)
            XCTFail("refused")
        } catch {
            guard case .operationFailed? = error as? VOSpaceError else { return XCTFail("\(error)") }
        }
    }

    func testUnknownTotalsAreThrottledByTime() {
        let throttle = TransferProgressThrottle()
        let start = ContinuousClock.now
        XCTAssertTrue(throttle.shouldPublish(transferred: 1, total: 0, at: start))
        XCTAssertFalse(throttle.shouldPublish(transferred: 2, total: 0, at: start + .milliseconds(10)))
        XCTAssertTrue(throttle.shouldPublish(transferred: 3, total: 0, at: start + .milliseconds(120)))
        XCTAssertFalse(throttle.shouldPublish(transferred: 3, total: 0, at: start + .milliseconds(400)))
    }

    // MARK: - The Storage screen

    @MainActor
    func testANodeIsActedOnWhereItWasListedWhileAnotherFolderOpens() async {
        let model = StorageBrowserModel(service: service { _, _ in (200, "") }, username: "me", tasks: TaskRegistry())
        let node = VOSpaceNode(name: "a.txt", path: "old/a.txt", type: .dataNode)
        model.nodes = [node]
        model.currentPath = "new"
        XCTAssertEqual(model.vospaceURI(for: node), "vos://cadc.nrc.ca~arc/home/me/old/a.txt")
    }

    @MainActor
    func testACancelledTransferLeavesTheNextOneAlone() async {
        let model = StorageBrowserModel(service: service { _, _ in (200, "") }, username: "me", tasks: TaskRegistry())
        let first = Task { await model.runTransfer(Self.transfer("first")) { _ in
            try await Task.sleep(for: .seconds(60))
        } onSuccess: { _ in } }
        for _ in 0..<1000 where model.activeTransfer?.fileName != "first" { await Task.yield() }
        let second = Task { await model.runTransfer(Self.transfer("second")) { _ in
            try await Task.sleep(for: .seconds(60))
        } onSuccess: { _ in } }
        await first.value
        XCTAssertEqual(model.activeTransfer?.fileName, "second")
        XCTAssertFalse(model.statusMessage.contains(Self.transfer("first").cancelledStatus), model.statusMessage)
        model.cancelTransfer()
        await second.value
        XCTAssertNil(model.activeTransfer)
        XCTAssertEqual(model.statusMessage, Self.transfer("second").cancelledStatus)
    }

    @MainActor
    func testADownloadCancelledAsItEndsIsDroppedAndItsTaskClosed() async {
        let tasks = TaskRegistry()
        let model = StorageBrowserModel(service: service { _, _ in (200, "") }, username: "me", tasks: tasks)
        var dropped: [String] = []
        await model.runTransfer(Self.transfer("late"), work: { _ in
            await model.cancelTransfer()
            return "file"
        }, discard: { dropped.append($0) }, onSuccess: { _ in XCTFail("cancelled") })
        XCTAssertEqual(dropped, ["file"])
        XCTAssertEqual(model.statusMessage, Self.transfer("late").cancelledStatus)
        XCTAssertTrue(tasks.tasks.allSatisfy(\.isFinished))
    }

    @MainActor
    func testADownloadThatCannotBeSavedKeepsTheFileThere() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("bounds-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let kept = folder.appendingPathComponent("kept.txt")
        try Data("mine".utf8).write(to: kept)
        XCTAssertThrowsError(try StorageBrowserModel.save(folder.appendingPathComponent("gone.txt"), to: kept))
        XCTAssertEqual(try Data(contentsOf: kept), Data("mine".utf8))
    }

    private static func transfer(_ name: String) -> StorageTransfer {
        StorageTransfer(kind: .download, fileName: name, fraction: nil, bytesTransferred: 0, bytesTotal: 0)
    }
}
