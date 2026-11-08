// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Spectra opened from Storage and Search, by the person and by assistants
/// alike (plan 55 tier 1.5): any file of a Research record, a storage file
/// in the viewer named or the one its content is for, and an observation's
/// files told apart by their headers.
@MainActor
final class SpecEntryPointsTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    /// TOI-1235: its main file is the `_flt`; its `_x1d` is another file.
    func testAnAssistantOpensAnyFileOfARecordAsOpenInDoes() async throws {
        let state = AppState()
        let spectrum = try FITSTestFixtures.writeSpectrumTable(), image = try FITSTestFixtures.writeImage()
        defer { for url in [spectrum, image] { try? FileManager.default.removeItem(at: url) } }
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010-\(UUID().uuidString.prefix(6))",
                                           collection: "HST", observationID: "ofhjnq010", targetName: "TOI-1235",
                                           instrument: "STIS", filter: "G140L", ra: "", dec: "", startDate: "", calLevel: "2",
                                           localPath: image.path)
        record.files = [KeptFile(name: spectrum.lastPathComponent, localPath: spectrum.path, bookmarkData: nil, size: nil, downloadedAt: Date())]
        let kept = state.researchModel.observationStore.save(record)
        defer { state.researchModel.observationStore.remove(kept) }

        let id = kept.publisherID
        let opened = try await call(state, "open_spectrum", #"{"downloaded_observation_id":"\#(id)","file":"\#(spectrum.lastPathComponent)"}"#)
        XCTAssertTrue(opened.ok, opened.text)
        XCTAssertEqual(state.specViewer.sources.map { $0.url.lastPathComponent }, [spectrum.lastPathComponent])

        let none = try await call(state, "open_spectrum", #"{"downloaded_observation_id":"\#(id)","file":"nothing_x1d.fits"}"#)
        XCTAssertFalse(none.ok)
        XCTAssertTrue(none.text.contains(spectrum.lastPathComponent), "the files it has, named: \(none.text)")
        let alone = try await call(state, "open_spectrum", #"{"file":"x.fits"}"#)
        XCTAssertFalse(alone.ok, "a file of which record?")
    }

    func testStorageOpensAFileInTheViewerChosenOrTheOneItIsFor() async throws {
        MockURLProtocol.requestHandler = { request in
            let url = request.url ?? URL(string: "https://ws-uv.canfar.net/")!
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Length": "31"])!,
                    Data("wavelength,flux\n6500,1\n6600,2\n".utf8))
        }
        let model = StorageBrowserModel(service: VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession())),
                                        username: "testuser")
        var opened: [(String, AppState.FileViewer?)] = []
        model.onOpenFile = { url, viewer in opened.append((url.lastPathComponent, viewer)) }
        let table = VOSpaceNode(name: "rv.ecsv", path: "rv.ecsv", type: .dataNode, sizeBytes: 31)
        XCTAssertTrue(table.isSpectrumTable)
        XCTAssertFalse(VOSpaceNode(name: "notes.md", path: "notes.md", type: .dataNode).isSpectrumTable)
        await model.open(table, in: .spec)
        await model.open(VOSpaceNode(name: "ofhjnq010_x1d.fits", path: "ofhjnq010_x1d.fits", type: .dataNode, sizeBytes: 31))
        XCTAssertEqual(opened.map(\.1), [.spec, nil], "the viewer named; else the router's")
        XCTAssertEqual(opened.first?.0, "rv.ecsv")
    }

    func testAnAssistantsStorageOpenSaysWhichViewer() async throws {
        let tool = OpenVOSpaceFileTool()
        let routed = try await tool.plan(.init(path: "spectra/ofhjnq010_x1d.fits", viewer: nil), context: context)
        XCTAssertNil(try JSONDecoder().decode(OpenVOSpaceFileTool.Payload.self, from: routed.payload).viewer)
        XCTAssertTrue(routed.summary.contains("the viewer it is for"), routed.summary)
        let table = try await tool.plan(.init(path: "rv.ecsv", viewer: "spec"), context: context)
        XCTAssertTrue(table.summary.contains("Spec Viewer"), table.summary)
        for (path, viewer) in [("rv.ecsv", nil), ("rv.ecsv", "fits"), ("picture.png", "spec"), ("x.fits", "table")] as [(String, String?)] {
            do {
                _ = try await tool.plan(.init(path: path, viewer: viewer), context: context)
                XCTFail("\(path) in \(viewer ?? "its viewer")")
            } catch ToolFailureReason.invalidArgument {}
        }

        // The agent's open goes where the person's does: a spectrum to Spec Viewer.
        let state = AppState()
        let spectrum = try FITSTestFixtures.writeSpectrumTable()
        defer { try? FileManager.default.removeItem(at: spectrum) }
        let note = try await state.openForAgent(spectrum, in: nil)
        XCTAssertNil(note)
        XCTAssertEqual(state.specViewer.sources.map(\.url), [spectrum])
        let text = FileManager.default.temporaryDirectory.appendingPathComponent("no-spectrum-\(UUID().uuidString).csv")
        try Data("name,age\nVega,455\n".utf8).write(to: text)
        defer { try? FileManager.default.removeItem(at: text) }
        do {
            _ = try await state.openForAgent(text, in: .spec)
            XCTFail("it holds no spectrum")
        } catch {}
    }

    func testAnAssistantFindsTheSpectrumAmongAPlanesFiles() async throws {
        func artifact(_ name: String) -> CAOM2Observation.Artifact {
            .init(uri: "mast:HST/product/\(name)", productType: "science", releaseType: "data", contentLength: 77_760,
                  contentType: "application/fits", contentChecksum: nil)
        }
        let plane = CAOM2Observation.Plane(productID: "ofhjnq010-CALIBRATED", creatorID: nil, metaRelease: nil, dataRelease: nil,
                                           dataProductType: "spectrum", calibrationLevel: 2, provenance: nil, metrics: nil, quality: nil,
                                           position: nil, energy: nil, time: nil, polarization: nil,
                                           artifacts: [artifact("ofhjnq010_flt.fits"), artifact("ofhjnq010_x1d.fits")])
        let observation = CAOM2Observation(collection: "HST", observationID: "ofhjnq010", observationType: nil, intent: nil,
                                           sequenceNumber: nil, metaRelease: nil, algorithm: nil, proposal: nil, target: nil,
                                           telescope: nil, instrument: nil, environment: nil, planes: [plane])
        let files: [PlaneSpectra.File] = [.init(artifact: plane.artifacts[0], plane: plane.productID, content: .image),
                                          .init(artifact: plane.artifacts[1], plane: plane.productID, content: .spectrum),
                                          .init(artifact: artifact("ofhjnq010_raw.fits"), plane: "ofhjnq010-RAW_STANDARD", content: .nothing)]
        let tool = FindSpectrumFilesTool(
            fetch: { _ in observation },
            find: { _, _ in files },
            kept: { name, _ in name == "ofhjnq010_flt.fits" })
        let out = try await tool.handle(.init(publisher_id: "ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010", row: nil), context: context)
        XCTAssertEqual(out.spectra, ["ofhjnq010_x1d.fits"])
        XCTAssertEqual(out.files.map(\.holds), ["image", "spectrum", "unread"], "unread is said, not guessed")
        XCTAssertEqual(out.files[1].publisherID, "ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010-CALIBRATED",
                       "its plane's: download_observation's with `file`")
        XCTAssertEqual(out.files.map(\.kept), [true, false, false])
        XCTAssertTrue(out.note.contains("open_spectrum"), out.note)
    }
}
