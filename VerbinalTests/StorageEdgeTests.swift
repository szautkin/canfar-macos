// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Storage's paths, documents and reads at their edges.
final class StorageEdgeTests: XCTestCase {

    private func ctx() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(),
                      budget: ProposalBudget(limit: 9))
    }

    func testSlashesAndTraversalInAPath() throws {
        XCTAssertEqual(try VOSpaceRelativePath.normalize("//home/Me/data", username: "me"), "data")
        XCTAssertEqual(try VOSpaceRelativePath.normalize("home/meadow/x", username: "me"), "home/meadow/x")
        XCTAssertNil(ShowStorageFolderTool.homeRelative("../other", username: "me"))
        XCTAssertNil(ShowStorageFolderTool.homeRelative("/me/../other", username: "me"))
        XCTAssertNil(ShowStorageFolderTool.homeRelative("/home/other", username: "me"))
        XCTAssertEqual(ShowStorageFolderTool.homeRelative("/arc/home/me/data", username: "me"), "data")
    }

    func testANodesTypeAndPropertiesAreItsOwn() throws {
        let file = #"<vos:node xmlns:vos="v" uri="vos://c~arc/home/me/ContainerNode.txt" xsi:type="vos:DataNode"/>"#
        XCTAssertEqual(VOSpaceXMLParser.parseRootNodeType(file), .dataNode)

        let folder = #"""
        <vos:node xmlns:vos="v" uri="vos://c~arc/home/me/f" xsi:type="vos:ContainerNode">
          <vos:properties>
            <vos:property uri="ivo://ivoa.net/vospace/core#length"> 7 </vos:property>
            <vos:property uri="ivo://ivoa.net/vospace/core#btime">2020-01-01T00:00:00Z</vos:property>
            <vos:property uri="ivo://ivoa.net/vospace/core#date">2024-01-01T00:00:00Z</vos:property>
          </vos:properties>
          <vos:nodes><vos:node uri="vos://c~arc/home/me/f/a"><vos:properties>
            <vos:property uri="ivo://ivoa.net/vospace/core#length">999</vos:property>
          </vos:properties></vos:node></vos:nodes>
        </vos:node>
        """#
        let node = try XCTUnwrap(VOSpaceXMLParser.parseNode(folder))
        XCTAssertEqual(node.sizeBytes, 7)
        XCTAssertEqual(node.lastModified, VOSpaceXMLParser.parseVOSpaceDate("2024-01-01T00:00:00Z"))
    }

    func testAStatedTypeIsReadWithoutItsParameters() {
        XCTAssertEqual(VOSpaceContentType.of(path: "README", stated: "Text/Plain; charset=utf-8"), "text/plain")
        XCTAssertTrue(VOSpaceContentType.isText("application/json; charset=utf-8"))
        XCTAssertEqual(VOSpaceContentType.of(path: "..", stated: nil), VOSpaceContentType.unknown)
        XCTAssertEqual(VOSpaceContentType.of(path: "a.fits.fz", stated: nil), "application/fits")
    }

    func testABlankGroupDoesNotReadAsARevoke() async {
        for group in ["   ", "ivo://cadc.nrc.ca/gms?A ivo://cadc.nrc.ca/gms?B"] {
            do {
                _ = try await SetVOSpaceACLTool().plan(
                    .init(path: "results", groupRead: [group], groupWrite: nil, isPublic: nil), context: ctx())
                XCTFail("expected a refusal")
            } catch {
                guard case .invalidArgument = error as? ToolFailureReason else { return XCTFail("\(error)") }
            }
        }
    }

    func testASliceOfUnknownSizeIsNoPicture() async {
        let tool = ReadVOSpaceFileTool(fetch: { _, _, _ in .init(data: Data([0x89, 0x50]), totalBytes: nil) })
        for arguments in [#"{"path":"a.png","offset":10}"#] {
            let answer = await tool.invoke(arguments: Data(arguments.utf8), context: ctx())
            guard case .data = answer else { return XCTFail("\(answer)") }
        }
        let empty = ReadVOSpaceFileTool(fetch: { _, _, _ in .init(data: Data(), totalBytes: nil) })
        let answer = await empty.invoke(arguments: Data(#"{"path":"a.png"}"#.utf8), context: ctx())
        guard case .data = answer else { return XCTFail("\(answer)") }
    }

    func testAReadsFailureKeepsItsReason() async {
        func reason(_ error: any Error & Sendable, path: String = "authors.csv") async -> ToolFailureReason? {
            let tool = ReadVOSpaceFileTool(fetch: { _, _, _ in throw error })
            guard case .failed(let reason) = await tool.invoke(
                arguments: Data(#"{"path":"\#(path)"}"#.utf8), context: ctx()) else { return nil }
            return reason
        }
        guard case .backendError = await reason(NetworkError.httpError(404, "authors.csv not found")) else { return XCTFail("404") }
        guard case .authRequired = await reason(NetworkError.httpError(401, "")) else { return XCTFail("401") }
        guard case .invalidArgument = await reason(NetworkError.invalidResponse, path: " ") else { return XCTFail("blank") }
    }

    func testAFarOffsetIsRefused() async {
        let tool = ReadVOSpaceFileTool(fetch: { _, _, _ in XCTFail("not asked"); return .init(data: Data(), totalBytes: nil) })
        let answer = await tool.invoke(arguments: Data(#"{"path":"a","offset":\#(Int.max)}"#.utf8), context: ctx())
        guard case .failed(.invalidArgument) = answer else { return XCTFail("\(answer)") }
    }

    func testAGPUShareTooLargeForAnIntDoesNotStopTheTool() throws {
        let file = try JSONDecoder().decode(SkahaStatsResponse.self, from: Data(
            #"{"gpu":{"requestedGPU":1,"gpuAvailable":1e300,"maxGPU":1e300}}"#.utf8))
        XCTAssertNotNil(GetPlatformLoadTool.Output(stats: file).gpu)
        XCTAssertNil(GetPlatformLoadTool.Output(stats: file).gpu?.perSession)
    }
}
