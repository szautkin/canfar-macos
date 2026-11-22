// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
import zlib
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

    /// Plan 61 T4: the SPIRou and JCMT records keep no main file, only
    /// files fetched by name. open_spectrum opened them with `file`;
    /// get_fits_header answered observationNotFound. The FITS tools take
    /// `file` by the same rule, and without it say the record has no main
    /// file and which files it has.
    func testTheFITSToolsReachARecordsFileByNameAsOpenSpectrumDoes() async throws {
        let state = AppState()
        let spectrum = try FITSTestFixtures.writeSpectrumTable(), image = try FITSTestFixtures.writeImage()
        defer { for url in [spectrum, image] { try? FileManager.default.removeItem(at: url) } }
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/JCMT?acsis_00030/raw-\(UUID().uuidString.prefix(6))",
                                           collection: "JCMT", observationID: "acsis_00030", targetName: "16293-2422",
                                           instrument: "ACSIS", filter: "", ra: "", dec: "", startDate: "", calLevel: "2",
                                           localPath: "")
        record.files = [KeptFile(name: image.lastPathComponent, localPath: image.path, bookmarkData: nil, size: nil, downloadedAt: Date()),
                        KeptFile(name: spectrum.lastPathComponent, localPath: spectrum.path, bookmarkData: nil, size: nil, downloadedAt: Date())]
        let kept = state.researchModel.observationStore.save(record)
        defer { state.researchModel.observationStore.remove(kept) }
        let id = kept.publisherID

        let header = try await call(state, "get_fits_header", #"{"downloaded_observation_id":"\#(id)","file":"\#(image.lastPathComponent)","keywords":["TELESCOP"]}"#)
        XCTAssertTrue(header.ok, header.text)
        XCTAssertEqual((header.body["cards"] as? [[String: Any]])?.first?["value"] as? String, "HST", "the named file's own header")
        let wcs = try await call(state, "get_fits_wcs", #"{"downloaded_observation_id":"\#(id)","file":"\#(image.lastPathComponent)"}"#)
        XCTAssertTrue(wcs.ok, wcs.text)
        XCTAssertEqual(wcs.body["ctype1"] as? String, "RA---TAN")
        let table = try await call(state, "get_fits_spectrum", #"{"downloaded_observation_id":"\#(id)","file":"\#(spectrum.lastPathComponent)"}"#)
        XCTAssertTrue(table.ok, table.text)
        XCTAssertEqual(table.body["isSpectrum"] as? Bool, true)
        XCTAssertEqual(table.body["pointCount"] as? Int, 4)

        let bare = try await call(state, "get_fits_header", #"{"downloaded_observation_id":"\#(id)"}"#)
        XCTAssertFalse(bare.ok)
        XCTAssertTrue(bare.text.contains("no main file") && bare.text.contains(image.lastPathComponent), "what it has, named: \(bare.text)")
        let wrong = try await call(state, "get_fits_wcs", #"{"downloaded_observation_id":"\#(id)","file":"nothing.fits"}"#)
        XCTAssertFalse(wrong.ok)
        XCTAssertTrue(wrong.text.contains(spectrum.lastPathComponent), wrong.text)
        let alone = try await call(state, "get_fits_spectrum", #"{"file":"x.fits"}"#)
        XCTAssertFalse(alone.ok, "a file of which record?")

        // Seen live (2026-11-13): open_spectrum without `file` answered observationNotFound for
        // the JCMT record, which is there: it is to say what the FITS tools say.
        let opened = try await call(state, "open_spectrum", #"{"downloaded_observation_id":"\#(id)"}"#)
        XCTAssertFalse(opened.ok)
        XCTAssertTrue(opened.text.contains("no main file") && opened.text.contains(spectrum.lastPathComponent), opened.text)
        XCTAssertFalse(opened.text.contains("observationNotFound"), opened.text)

        // Handout 75: open_cube answered observationNotFound for a JCMT record list_downloaded_observations
        // had just given. The viewers' openers take `file` by the same rule, and say it.
        for opener in ["open_cube", "open_fits_file"] {
            let bareOpen = try await call(state, opener, #"{"downloaded_observation_id":"\#(id)"}"#)
            XCTAssertFalse(bareOpen.ok)
            XCTAssertTrue(bareOpen.text.contains("no main file") && bareOpen.text.contains(image.lastPathComponent), "\(opener): \(bareOpen.text)")
            XCTAssertFalse(bareOpen.text.contains("observationNotFound"), bareOpen.text)
            let wrongOpen = try await call(state, opener, #"{"downloaded_observation_id":"\#(id)","file":"nothing.fits"}"#)
            XCTAssertFalse(wrongOpen.ok)
            XCTAssertTrue(wrongOpen.text.contains("no file “nothing.fits”"), "\(opener): \(wrongOpen.text)")
        }
    }

    /// Plan 61 T4: a JCMT one-pointing cube opened as a 1 × 1 image, which
    /// says nothing true of it; with its reader (the person: "we want
    /// readers"), it opens as its spectrum, along its frequency axis.
    func testAOnePointingCubeOpensAsItsSpectrum() async throws {
        let cube = try FITSTestFixtures.writeCube(nx: 1, ny: 1, nz: 16)
        defer { try? FileManager.default.removeItem(at: cube) }
        guard case .success(.spectra(let choices)) = await SpecViewerModel.readItem(cube) else {
            return XCTFail("not opened as a spectrum")
        }
        let spectrum = try XCTUnwrap(choices.first?.spectrum)
        XCTAssertEqual(spectrum.segments.first?.count, 16, "its 16 channels")
        XCTAssertEqual(spectrum.segments.first?.spectral.first ?? 0, 1e9, accuracy: 1e-3, "CRVAL3 at channel 1, in Hz")
        XCTAssertEqual(spectrum.segments.first?.flux.last ?? 0, 1500, "z·100 at the last channel")
        XCTAssertEqual(spectrum.provenance.reader, "Cube of one pointing")

        let wide = try FITSTestFixtures.writeCube()
        defer { try? FileManager.default.removeItem(at: wide) }
        if case .success(.spectra) = await SpecViewerModel.readItem(wide) {
            XCTFail("a cube of many pointings is the Cube Viewer's, not one spectrum")
        }
    }

    /// `data` gzip-compressed, a gzip header and trailer about one deflate stream.
    private static func gzip(_ data: Data) throws -> Data {
        var stream = z_stream()
        guard deflateInit2_(&stream, Z_BEST_COMPRESSION, Z_DEFLATED, MAX_WBITS + 16, 8, Z_DEFAULT_STRATEGY,
                            zlibVersion(), Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw CocoaError(.coderInvalidValue) }
        defer { deflateEnd(&stream) }
        var input = data
        var out = Data(count: Int(deflateBound(&stream, uLong(data.count))))
        let status = input.withUnsafeMutableBytes { (source: UnsafeMutableRawBufferPointer) -> Int32 in
            out.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) -> Int32 in
                stream.next_in = source.baseAddress?.assumingMemoryBound(to: Bytef.self)
                stream.avail_in = uInt(source.count)
                stream.next_out = target.baseAddress?.assumingMemoryBound(to: Bytef.self)
                stream.avail_out = uInt(target.count)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else { throw CocoaError(.coderInvalidValue) }
        return out.prefix(Int(stream.total_out))
    }

    /// QA 76 V2, and the person's word of 2026-11-21: a gzip opens, whatever
    /// its name. CADC keeps ESPaDOnS `1941103i.fits` gzip-compressed under
    /// that name, and open_spectrum said it held "no spectrum, image or
    /// photometry"; open_local_file said a `.fits.gz` "is not a FITS file".
    func testAGzipFileOpensInEveryViewer() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("gzip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let table = try FITSTestFixtures.writeSpectrumTable(), cube = try FITSTestFixtures.writeCube()
        defer { for url in [table, cube] { try? FileManager.default.removeItem(at: url) } }
        func gzipped(_ url: URL, as name: String) throws -> URL {
            let out = folder.appendingPathComponent(name)
            try Self.gzip(try Data(contentsOf: url)).write(to: out)
            return out
        }
        let cadc = try gzipped(table, as: "1941103i.fits"), dotGz = try gzipped(table, as: "ofhjnq010_x1d.fits.gz")
        let cubeGz = try gzipped(cube, as: "cube.fits.gz")

        guard case .success(.spectra(let plain)) = await SpecViewerModel.readItem(table),
              case .success(.spectra(let read)) = await SpecViewerModel.readItem(cadc) else {
            return XCTFail("Spec Viewer did not read the gzip under its .fits name")
        }
        XCTAssertEqual(read.map(\.spectrum.pointCount), plain.map(\.spectrum.pointCount))
        let fits = FITSViewerModel()
        await fits.open(url: dotGz)
        XCTAssertNil(fits.document.state.problem)
        XCTAssertEqual(fits.table?.spectrum?.pointCount, 4, "the FITS Viewer, as the file uncompressed (FITSSpectrumViewTests)")
        let cubes = CubeViewerModel()
        await cubes.open(url: cubeGz)
        XCTAssertTrue(cubes.hasData, "the Cube Viewer")
        let content = await AppState.fitsContent(cubeGz)
        XCTAssertEqual(content, .cube, "routed by what it holds")
        XCTAssertTrue(FileHelper.isFITS(name: "a.FITS.gz"))
        XCTAssertFalse(FileHelper.isFITS(name: "templates.tar.gz"))
        XCTAssertEqual(FileHelper.innerExtension(of: "s.CSV.gz"), "csv")

        // A damaged one says so, with no Try Again: it would read the same bytes.
        let damaged = folder.appendingPathComponent("cut.fits")
        try Self.gzip(try Data(contentsOf: table)).dropLast(20).write(to: damaged)
        guard case .failure(let refused) = await SpecViewerModel.readItem(damaged) else { return XCTFail("a cut gzip was read") }
        XCTAssertEqual(refused.english, "cut.fits is gzip-compressed, but its data is damaged or cut short: download it again")
        XCTAssertEqual(refused.problem.message, refused.english)
        XCTAssertFalse(refused.problem.retry)

        // open_local_file takes a .fits.gz by its name; a temporary folder then fails its sandbox check.
        let local = try await call(AppState(), "open_local_file", #"{"path":"\#(dotGz.path)"}"#)
        XCTAssertFalse(local.text.contains("is not a FITS file"), local.text)
    }

    /// QA 79, 79-V-1: the SED of one band was "The SED: 1 bands".
    func testTheSEDsBandCountIsPlural() {
        XCTAssertEqual(String(localized: "The SED: \(1) bands"), "The SED: 1 band")
        XCTAssertEqual(String(localized: "The SED: \(3) bands"), "The SED: 3 bands")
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

    /// An SDSS plane: CADC catalogues its file but does not keep it, so its
    /// headers are not read here — said as such, not "unread" (plan 58 review).
    func testAFileKeptElsewhereIsSaidToBe() async throws {
        let artifact = CAOM2Observation.Artifact(uri: "sdss:sdss/spectro/redux/26/spectra/0520/spec-0520-52288-0266.fits",
                                                 productType: "science", releaseType: "data", contentLength: nil,
                                                 contentType: nil, contentChecksum: nil)
        let plane = CAOM2Observation.Plane(productID: "spec-0520-52288-0266", creatorID: nil, metaRelease: nil, dataRelease: nil,
                                           dataProductType: "spectrum", calibrationLevel: 2, provenance: nil, metrics: nil,
                                           quality: nil, position: nil, energy: nil, time: nil, polarization: nil,
                                           artifacts: [artifact])
        let observation = CAOM2Observation(collection: "SDSS", observationID: "spec-0520-52288-0266", observationType: nil,
                                           intent: nil, sequenceNumber: nil, metaRelease: nil, algorithm: nil, proposal: nil,
                                           target: nil, telescope: nil, instrument: nil, environment: nil, planes: [plane])
        let tool = FindSpectrumFilesTool(
            fetch: { _ in observation },
            find: { _, _ in [.init(artifact: artifact, plane: plane.productID, content: .nothing)] },
            kept: { _, _ in false })
        let out = try await tool.handle(.init(publisher_id: "ivo://cadc.nrc.ca/SDSS?spec-0520-52288-0266/spec-0520-52288-0266",
                                              row: nil), context: context)
        XCTAssertEqual(out.files.map(\.holds), ["elsewhere"])
        XCTAssertTrue(out.note.contains("get_data_links"), out.note)
    }

    /// A cube's circle mark: its region's mean spectrum, sent as the mark's
    /// Send Its Spectrum to Spec Viewer sends it.
    func testACubeRegionsMeanSpectrumGoesToSpecViewer() async throws {
        let state = AppState()
        let cube = try FITSTestFixtures.writeCube()
        defer { try? FileManager.default.removeItem(at: cube) }
        await state.cubeViewer.open(url: cube)
        XCTAssertTrue(state.cubeViewer.hasData)
        let target = try XCTUnwrap(state.cubeViewer.markTarget)
        // Voxel = z*100 + y*10 + x; a circle of radius 1 at (1, 1) holds a plus of five.
        let circle = Mark(id: "region-1", kind: .circle, anchor: .init(space: .data, x: 1, y: 1, z: 0), extent: .square(1),
                          author: .user, createdAt: Date())
        let note = Mark(id: "note-1", kind: .text, anchor: .init(space: .data, x: 0, y: 0, z: 0), extent: nil,
                        text: "a note", author: .user, createdAt: Date())
        try state.cubeMarkEditor.store.add(circle, to: target)
        try state.cubeMarkEditor.store.add(note, to: target)
        defer { state.cubeMarkEditor.clear(target) }

        let host = state.cubeMarkCommands(state.cubeViewer, target: target)
        XCTAssertTrue(MarkMenuItem.items(for: circle, host: host).contains { $0.command == .sendSpectrum && $0.enabled })
        XCTAssertFalse(MarkMenuItem.items(for: note, host: host).contains { $0.command == .sendSpectrum }, "a text has no region")
        XCTAssertNotNil(state.cubeRegionProblem(note))

        let sent = try await call(state, "open_spectrum", #"{"fromViewer":"cube","mark":"region-1"}"#)
        XCTAssertTrue(sent.ok, sent.text)
        let source = try XCTUnwrap(state.specViewer.sources.last)
        XCTAssertTrue(source.title.contains("5 spaxels") || (source.choice?.name ?? "").contains("5 spaxels"),
                      "says what it is: \(source.title), \(source.choice?.name ?? "")")
        let flux = try XCTUnwrap(source.spectrum?.segments.first?.flux)
        XCTAssertEqual(flux.map { Float($0) }, (0..<5).map { Float($0 * 100 + 11) }, "the plus's mean, channel by channel")

        let wrong = try await call(state, "open_spectrum", #"{"fromViewer":"cube","mark":"nothing"}"#)
        XCTAssertFalse(wrong.ok)
        let notCube = try await call(state, "open_spectrum", #"{"fromViewer":"fits","mark":"region-1"}"#)
        XCTAssertFalse(notCube.ok, "a mark's region is a cube's")
    }

    /// get_spec_image: the plot as shown, drawn as its figures are.
    func testAnAssistantSeesThePlotAsShown() async throws {
        let state = AppState()
        let none = try await call(state, "get_spec_image", "{}")
        XCTAssertFalse(none.ok)
        XCTAssertTrue(none.text.contains("notOpen"), none.text)

        let spectrum = try FITSTestFixtures.writeSpectrumTable()
        defer { try? FileManager.default.removeItem(at: spectrum) }
        _ = await state.specViewer.open(spectrum)
        for _ in 0..<60 where state.specViewer.plot == nil { try await Task.sleep(for: .milliseconds(50)) }
        state.specViewer.display.lineLists = ["nebular"]
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "get_spec_image" })
        let result = await tool.invoke(arguments: Data(#"{"maxPixels":800}"#.utf8), context: context)
        guard case .image(let data, let mime, let caption) = result else { return XCTFail("\(result)") }
        XCTAssertFalse(data.isEmpty)
        XCTAssertTrue(mime.hasPrefix("image/"), mime)
        let facts = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data((caption ?? "").utf8)) as? [String: Any])
        XCTAssertEqual(facts["file"] as? String, spectrum.lastPathComponent)
        XCTAssertEqual(facts["lineLists"] as? [String], ["nebular"])
        XCTAssertNotNil(facts["spectralUnit"] as? String)
        let picture = try XCTUnwrap(facts["picture"] as? [String: Any])
        XCTAssertLessThanOrEqual(picture["width"] as? Int ?? .max, 800)
        // The look folder is made here too: run alone, no other test has made it.
        let look = FileManager.default.temporaryDirectory.appendingPathComponent("spec-look")
        try FileManager.default.createDirectory(at: look, withIntermediateDirectories: true)
        try data.write(to: look.appendingPathComponent("get-spec-image.\(mime.hasSuffix("png") ? "png" : "jpg")"))
    }
}
