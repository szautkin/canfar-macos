// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import Metal
import XCTest
import VerbinalKit
@testable import Verbinal

/// The cube tools refuse what they cannot do without changing the viewer, and
/// the volume draws what they and the marks place.
@MainActor
final class CubeToolsTests: XCTestCase {

    private var files: [URL] = []

    override func tearDown() {
        for url in files { try? FileManager.default.removeItem(at: url) }
        files = []
    }

    private func file(nx: Int = 4, ny: Int = 3, nz: Int = 5) throws -> URL {
        let url = try FITSTestFixtures.writeCube(nx: nx, ny: ny, nz: nz)
        files.append(url)
        return url
    }

    private func openState() async throws -> AppState {
        let state = AppState()
        await state.cubeViewer.open(url: try file())
        XCTAssertTrue(state.cubeViewer.isLoaded)
        return state
    }

    private func call<T: AITool>(_ tool: T, _ json: String) async -> ToolResult {
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget())
        return await tool.invoke(arguments: Data(json.utf8), context: context)
    }

    private func assertInvalid(_ result: ToolResult, line: UInt = #line) {
        guard case .failed(.invalidArgument) = result else { return XCTFail("\(result)", line: line) }
    }

    func testARefusedSetCubeViewChangesNothing() async throws {
        let state = try await openState()
        let model = state.cubeViewer
        let (colormap, channel) = (model.colormap, model.channel)
        assertInvalid(await call(state.makeSetCubeViewTool(),
                                 #"{"viewMode":"volume","channel":0,"colormap":"cool","playing":true,"quality":9999}"#))
        XCTAssertEqual(model.viewMode, .slice)
        XCTAssertEqual(model.channel, channel)
        XCTAssertEqual(model.colormap, colormap)
        XCTAssertFalse(model.isPlaying)
    }

    func testNumbersPastFloatsRangeAreRefusedBeforeTheyReachTheViewer() async throws {
        let state = try await openState()
        let model = state.cubeViewer
        let (density, azimuth) = (model.density, model.cameraAzimuth)
        assertInvalid(await call(state.makeSetCubeViewTool(), #"{"density":1e40}"#))
        assertInvalid(await call(state.makeSetCubeCameraTool(), #"{"azimuthDeg":1e40}"#))
        assertInvalid(await call(state.makeSetCubeCameraTool(), #"{"distance":0,"zoomFactor":1e-60}"#))
        XCTAssertEqual(model.density, density)
        XCTAssertEqual(model.cameraAzimuth, azimuth)
        XCTAssertEqual(model.viewMode, .slice)
    }

    func testAnyChannelRangeOrBinIsAnsweredWithoutOverflow() async throws {
        let state = try await openState()
        let big = Int.max, small = Int.min
        assertInvalid(await call(state.makeGetCubeChannelProfileTool(), #"{"firstChannel":\#(small),"lastChannel":\#(big)}"#))
        assertInvalid(await call(state.makeProbeCubeSpectrumTool(), #"{"x":1,"y":1,"firstChannel":\#(small)}"#))
        XCTAssertNil(state.cubeViewer.probeSpectrum, "a refused probe shows no spectrum")
        for json in [#"{"bin":\#(big)}"#, #"{"firstChannel":2,"bin":\#(big)}"#] {
            guard case .data(let bytes) = await call(state.makeGetCubeChannelProfileTool(), json) else {
                return XCTFail("refused \(json)")
            }
            let answer = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            XCTAssertEqual((answer["means"] as? [Any])?.count, 1)
            XCTAssertEqual(answer["truncated"] as? Bool, false)
        }
    }

    /// A second file that fails to open leaves the first one's data behind.
    func testACubeThatFailedToOpenIsNotOpen() async throws {
        let state = try await openState()
        let bad = try FITSTestFixtures.writeNonFITSFile()
        files.append(bad)
        await state.cubeViewer.open(url: bad)
        for result in [await call(state.makeGetCubeChannelProfileTool(), "{}"),
                       await call(state.makeSetCubeViewTool(), #"{"mip":true}"#),
                       await call(state.makeShowCubeSpectrumTool(), #"{"visible":true}"#)] {
            guard case .failed(.notOpen) = result else { return XCTFail("\(result)") }
        }
    }

    func testAConstantCubeKeepsAWindowWithAWidth() async throws {
        let model = CubeViewerModel()
        await model.open(url: try file(nx: 1, ny: 1, nz: 1))
        model.autoWindowFullRange()
        XCTAssertEqual(model.windowLo, 0)
        XCTAssertEqual(model.windowHi, 1)
    }

    func testClosingATabKeepsTheOneOnScreenAndStopsTheClosedOne() async throws {
        let host = CubeTabHostModel()
        let playing = host.activeTab
        await playing.open(url: try file())
        playing.startPlayback()
        playing.autoOrbit = true
        host.tabs += [CubeViewerModel(), CubeViewerModel(), CubeViewerModel()]
        host.activeTabIndex = 2
        let shown = host.activeTab
        host.closeTab(at: 0)
        XCTAssertTrue(host.activeTab === shown)
        XCTAssertFalse(playing.isPlaying)
        XCTAssertFalse(playing.autoOrbit)
    }

    /// 1025 pixels are binned by 3 into 342 bins, which span 1026: marks and
    /// captions use the box the volume is drawn in.
    func testTheCameraUsesTheDrawnVolumesBox() async throws {
        let model = CubeViewerModel()
        await model.open(url: try file(nx: 1025, ny: 3, nz: 2))
        let volume = try XCTUnwrap(model.volumeData)
        XCTAssertGreaterThan(volume.binXY, 1)
        let camera = try XCTUnwrap(model.camera(for: CGSize(width: 600, height: 400)))
        XCTAssertEqual(camera.boxScale, CubeCamera.boxScale(nx: volume.nx, ny: volume.ny, spectralScale: model.spectralScale))
        XCTAssertEqual(model.volumeGeometry?.span.nx, volume.nx * volume.binXY)
    }

    /// A transparent figure's wireframe is as opaque as it is drawn (0.7), not
    /// that squared.
    func testTheWireframeKeepsItsOpacityOnATransparentBackground() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw XCTSkip("no GPU on this machine") }
        let renderer = try XCTUnwrap(CubeVolumeRenderer(device: device))
        renderer.makePipeline(colorFormat: .bgra8Unorm)
        renderer.setVolume(VolumeData(data: [0], nx: 1, ny: 1, nz: 1, binXY: 1, binZ: 1))
        renderer.setColormap(FITSRenderEngine.colormapRGBA(.inferno))
        renderer.setTransferFunction(CubeViewerModel.defaultTransferFunction)
        renderer.showSlicePlane = false
        let image = try XCTUnwrap(renderer.snapshot(width: 200, height: 150))
        var pixels = [UInt8](repeating: 0, count: 200 * 150 * 4)
        let context = try XCTUnwrap(CGContext(data: &pixels, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 800,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 200, height: 150))
        let drawn = stride(from: 3, to: pixels.count, by: 4).map { Int(pixels[$0]) }.filter { $0 > 0 }
        XCTAssertFalse(drawn.isEmpty)
        XCTAssertGreaterThanOrEqual(drawn.min() ?? 0, 176, "0.7 of 255; squared it was 125")
    }
}
