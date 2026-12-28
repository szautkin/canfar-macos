// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Network-level coverage for recursive VOSpace delete (UI + MCP share
/// `VOSpaceBrowserService.deleteNode(recursive:)`).
final class VOSpaceRecursiveDeleteTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private func makeService(
        handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)
    ) -> VOSpaceBrowserService {
        MockURLProtocol.requestHandler = { req in try handler(req) }
        return VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
    }

    private func ok(_ url: URL, body: Data = Data()) -> (HTTPURLResponse, Data) {
        (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, body)
    }

    private func listingXML(parentURI: String, children: [(uri: String, container: Bool)]) -> Data {
        // Said to be String: GRDB's SQL is string interpolation too, and was chosen.
        let kids = children.map { child -> String in
            let type = child.container ? "vos:ContainerNode" : "vos:DataNode"
            return """
            <vos:node uri="\(child.uri)" xsi:type="\(type)">
              <vos:properties/>
            </vos:node>
            """
        }.joined()
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <vos:node xmlns:vos="http://www.ivoa.net/xml/VOSpace/v2.0"
                  xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                  uri="\(parentURI)"
                  xsi:type="vos:ContainerNode">
          <vos:nodes>\(kids)</vos:nodes>
        </vos:node>
        """.utf8)
    }

    /// A storage holding `folders` (by home path, each with its children); what is deleted is noted.
    private func storage(_ folders: [String: [(name: String, container: Bool)]]) -> (VOSpaceBrowserService, Locked<[String]>) {
        let deletes = Locked<[String]>([])
        let service = makeService { request in
            let url = request.url!
            let path = url.path.components(separatedBy: "/testuser/").last ?? ""
            if request.httpMethod == "DELETE" {
                deletes.withValue { $0.append(path) }
                return self.ok(url)
            }
            let uri = "vos://cadc.nrc.ca~arc/home/testuser/\(path)"
            let children = (folders[path] ?? []).map { (uri: "\(uri)/\($0.name)", container: $0.container) }
            return self.ok(url, body: self.listingXML(parentURI: uri, children: children))
        }
        return (service, deletes)
    }

    // MARK: - A listing that cannot be read (QA 100, 100-2)

    /// CANFAR writes a listing while it reads the folder: a name it cannot write, as one with an accent, ends the
    /// answer there, after it has said 200. That was read as a folder with nothing in it.
    private func cutListing(_ path: String) -> Data {
        let whole = String(decoding: listingXML(parentURI: "vos://cadc.nrc.ca~arc/home/testuser/\(path)",
                                                children: [("vos://cadc.nrc.ca~arc/home/testuser/\(path)/a.fits", false)]), as: UTF8.self)
        return Data((whole.components(separatedBy: "</vos:nodes>")[0] + "<vos:node uri=\"vos://cadc.nrc.ca~arc/home/testuser/").utf8)
    }

    func testAListingThatCannotBeReadIsNoEmptyFolder() async throws {
        let html = "<html><body><p>Service Unavailable<br></body></html>"
        let latin1 = Data(#"<vos:node xmlns:vos="v" uri="vos://c~arc/home/testuser/f"><vos:nodes><vos:node uri="caf"#.utf8) + Data([0xE9])
            + Data(#""/></vos:nodes></vos:node>"#.utf8)
        for (what, body) in [("cut short", cutListing("data")), ("nothing", Data()), ("a page", Data(html.utf8)), ("not UTF-8", latin1)] {
            let service = makeService { self.ok($0.url!, body: body) }
            do {
                let listed = try await service.listNodes(username: "testuser", path: "data/caf")
                XCTFail("\(what): read as \(listed.count) items")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("“caf”"), "\(what): names the folder: \(error.localizedDescription)")
            }
            do {
                let node = try await service.node(username: "testuser", path: "data/caf")
                XCTFail("\(what): read as \(node?.name ?? "not there")")
            } catch {}
        }
        // Whole, and with nothing in it: a folder, and a file asked for its listing.
        let empty = listingXML(parentURI: "vos://cadc.nrc.ca~arc/home/testuser/empty", children: [])
        let file = Data(#"<vos:node xmlns:vos="v" uri="vos://c~arc/home/testuser/a.txt" xsi:type="vos:DataNode" xmlns:xsi="x"/>"#.utf8)
        for body in [empty, file] {
            let listed = try await makeService { self.ok($0.url!, body: body) }.listNodes(username: "testuser", path: "empty")
            XCTAssertTrue(listed.isEmpty)
        }
    }

    func testAFolderWhoseListingCannotBeReadIsNotDeleted() async {
        let deletes = Locked<[String]>([])
        let service = makeService { request in
            if request.httpMethod == "DELETE" { deletes.withValue { $0.append(request.url!.path) } }
            return self.ok(request.url!, body: self.cutListing("data"))
        }
        do {
            _ = try await service.deleteNode(username: "testuser", path: "data", recursive: true)
            XCTFail("deleted")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("“data”"), error.localizedDescription)
        }
        XCTAssertEqual(deletes.value, [], "what it holds is not known")
    }

    /// Post-order: child file DELETE before parent folder DELETE.
    func testRecursiveDeleteRemovesChildrenThenParent() async throws {
        let (service, deletes) = storage(["trash": [("a.txt", false), ("b.txt", false)]])

        // Prove the listing path parses two children before deleting.
        let listed = try await service.listNodes(username: "testuser", path: "trash")
        XCTAssertEqual(listed.map(\.name).sorted(), ["a.txt", "b.txt"])

        let count = try await service.deleteNode(username: "testuser", path: "trash", recursive: true)
        XCTAssertEqual(count, 3, "expected 2 files + folder; deletes=\(deletes.value)")
        XCTAssertEqual(Set(deletes.value.prefix(2)), ["trash/a.txt", "trash/b.txt"], "\(deletes.value)")
        XCTAssertEqual(deletes.value.dropFirst(2), ["trash"], "parent last")
    }

    /// Each folder goes after all it holds, however deep.
    func testRecursiveDeleteGoesDeepestFirst() async throws {
        let (service, deletes) = storage(["root": [("folder", true)], "root/folder": [("file.txt", false)]])
        let count = try await service.deleteNode(username: "testuser", path: "root", recursive: true)
        XCTAssertEqual(count, 3)
        XCTAssertEqual(deletes.value, ["root/folder/file.txt", "root/folder", "root"])
    }

    func testNonRecursiveSingleDelete() async throws {
        let deletes = Locked(0)
        let service = makeService { request in
            let url = request.url!
            XCTAssertEqual(request.httpMethod, "DELETE")
            deletes.increment()
            return self.ok(url)
        }
        let count = try await service.deleteNode(
            username: "testuser",
            path: "solo.fits",
            recursive: false
        )
        XCTAssertEqual(count, 1)
        XCTAssertEqual(deletes.value, 1)
    }

    func testNonRecursiveConflictMapsToNotEmptyError() async {
        let service = makeService { request in
            let url = request.url!
            // NetworkClient.execute throws on ≥400 — return 409 body.
            return (
                HTTPURLResponse(url: url, statusCode: 409, httpVersion: nil, headerFields: nil)!,
                Data("conflict".utf8)
            )
        }
        do {
            _ = try await service.deleteNode(
                username: "testuser",
                path: "full_folder",
                recursive: false
            )
            XCTFail("expected not-empty error")
        } catch let error as VOSpaceError {
            let msg = error.localizedDescription
            XCTAssertTrue(
                msg.localizedCaseInsensitiveContains("not empty")
                    || msg.localizedCaseInsensitiveContains("pas vide"),
                "got: \(msg)"
            )
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    @MainActor
    func testModelDeletesFolderRecursively() async throws {
        let (service, deletes) = storage(["nest": [("x.txt", false)]])
        let model = StorageBrowserModel(service: service, username: "testuser", tasks: TaskRegistry())
        model.selectedNode = VOSpaceNode(name: "nest", path: "nest", type: .container)
        await model.deleteSelected()
        XCTAssertFalse(model.isDeleting)
        XCTAssertNil(model.selectedNode)
        XCTAssertEqual(deletes.value, ["nest/x.txt", "nest"])
        XCTAssertEqual(model.statusMessage, String(format: String(localized: "Deleted %lld items"), Int64(2)))
    }
}
