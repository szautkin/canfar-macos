// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import os
import zlib
@testable import VerbinalKit

/// Input that is wrong — a header, an answer, a publisher ID — ends in an
/// error or in nothing, never in a trap or a made-up value.
final class CatalogueCubeMalformedTests: XCTestCase {

    // MARK: - FITS cubes

    private func fits(_ cards: [(String, String)], data: Int = 2880) -> Data {
        var header = ""
        for (key, value) in cards {
            header += "\(key.padding(toLength: 8, withPad: " ", startingAt: 0))= \(value)"
                .padding(toLength: 80, withPad: " ", startingAt: 0)
        }
        header += "END".padding(toLength: 80, withPad: " ", startingAt: 0)
        var bytes = Data(header.padding(toLength: 2880, withPad: " ", startingAt: 0).utf8)
        bytes.append(Data(count: data))
        return bytes
    }

    private func cube(_ extra: [(String, String)] = [], nx: String = "2", ny: String = "2", nz: String = "2") -> Data {
        fits([("SIMPLE", "T"), ("BITPIX", "-32"), ("NAXIS", "3"), ("NAXIS1", nx), ("NAXIS2", ny), ("NAXIS3", nz)] + extra)
    }

    private func assertRefused(_ data: Data, _ what: String) async {
        do {
            let model = try await CubeModel.open(source: LocalFileCubeSource(name: "bad.fits", data: data))
            try await model.ingest(max3D: 64) { _ in }
            XCTFail("\(what) was read")
        } catch {
            XCTAssertTrue(error is FITSError, "\(what): \(error)")
        }
    }

    func testHeadersThatGiveNoPossibleDataAreRefused() async {
        let huge = "4000000000"
        await assertRefused(cube(nx: huge, ny: huge, nz: huge), "axes past Int")
        await assertRefused(cube([("PCOUNT", "-100000")]), "a negative PCOUNT")
        await assertRefused(fits([("SIMPLE", "T"), ("BITPIX", "\(Int.min)"), ("NAXIS", "3"),
                                  ("NAXIS1", "2"), ("NAXIS2", "2"), ("NAXIS3", "2")]), "BITPIX Int.min")
        await assertRefused(fits([("SIMPLE", "T"), ("BITPIX", "8"), ("NAXIS", "1000000000")]), "a billion axes")
        await assertRefused(Data(repeating: 0xFF, count: 2880 * 3), "not a FITS file")
        await assertRefused(cube(nz: "100000"), "a cube cut short")
    }

    func testAPlanePastItsHDUIsRefused() async throws {
        let source = LocalFileCubeSource(name: "c.fits", data: cube(data: 2880 * 2))
        let hdus = try await FITSCube.parseStructure(source: source)
        let hdu = try XCTUnwrap(hdus.first)
        let short = FITSHDUnit(id: 0, header: hdu.header, dataOffset: hdu.dataOffset, dataLength: 16, wcs: nil)
        do {
            _ = try await FITSCube.extractPlane(source: source, hdu: short, channel: 1)
            XCTFail("read past the HDU")
        } catch {}
    }

    private func cube(data: Int) -> Data {
        fits([("SIMPLE", "T"), ("BITPIX", "-32"), ("NAXIS", "3"), ("NAXIS1", "2"), ("NAXIS2", "2"), ("NAXIS3", "2")], data: data)
    }

    /// `data` as a gzip of one stored block.
    private func gzip(_ data: Data) -> Data {
        func little<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        let size = UInt16(data.count)
        let crc = data.withUnsafeBytes { crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt(data.count)) }
        return Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3, 1]) + little(size) + little(~size) + data
            + little(UInt32(crc)) + little(UInt32(data.count))
    }

    func testAGzipsBytesAreNotReadAsPixels() async throws {
        let compressed = gzip(cube())
        let headers = try await FITSCube.parseStructure(source: LocalFileCubeSource(name: "c.fits", data: compressed))
        XCTAssertEqual(headers.first?.header.naxis, 3, "its headers are read")
        do {
            _ = try await CubeModel.open(source: LocalFileCubeSource(name: "c.fits", data: compressed))
            XCTFail("opened a gzip")
        } catch FITSError.gzipCompressed {}
    }

    func testAByteBudgetTooSmallStillEnds() async throws {
        let model = try await CubeModel.open(source: LocalFileCubeSource(name: "c.fits", data: cube()))
        try await model.ingest(max3D: 0, byteBudget: 0) { _ in }
        let volume = await model.volume
        XCTAssertEqual(volume?.nx, 1)
    }

    func testACancelledIngestStops() async throws {
        let model = try await CubeModel.open(source: LocalFileCubeSource(name: "c.fits", data: cube()))
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            try await model.ingest(max3D: 64) { _ in }
        }
        task.cancel()
        do {
            try await task.value
            XCTFail("ran to the end")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }

    func testInfinitePixelsAreBlank() {
        let stats = CubeModel.computeStats([1, 2, 3, .infinity, -.infinity, .nan])
        XCTAssertEqual(stats.min, 1)
        XCTAssertEqual(stats.max, 3)
        XCTAssertEqual(stats.nanFrac, 0.5)
    }

    func testARegionFarOffThePlaneHasNoSpaxels() {
        for centre in [1e300, -1e300] {
            let region = CubeRegion(shape: .ellipse, centreX: centre, centreY: centre, halfWidth: 1, halfHeight: 1)
            XCTAssertEqual(region.spaxels(nx: 4, ny: 4), [])
        }
        let line = CubeRegion(shape: .ellipse, centreX: 1, centreY: 1, halfWidth: 0, halfHeight: 1)
        XCTAssertEqual(line.spaxels(nx: 4, ny: 4), [1, 5, 9])
    }

    func testHalfFloatTiesGoToEven() {
        XCTAssertEqual(floatToHalfBits(Float(bitPattern: 0x3300_0000)), 0x0000)
        XCTAssertEqual(floatToHalfBits(Float(bitPattern: 0x3780_4000)), 0x0100)
        XCTAssertEqual(floatToHalfBits(Float(bitPattern: 0x3800_2000)), 0x0200)
    }

    func testALocalSourceReadsToItsEndWhateverTheLength() async throws {
        let source = LocalFileCubeSource(name: "x", data: Data([1, 2, 3]))
        let read = try await source.read(offset: 1, length: Int.max)
        XCTAssertEqual(read, Data([2, 3]))
    }

    func testARemoteSourceDoesNotKeepAShortAnswer() async throws {
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let file = Data((0..<100).map { UInt8($0) })
        let source = RemoteCubeDataSource(name: "r", size: file.count, chunkSize: 16, keptChunks: -1) { offset, length in
            let call = calls.withLock { $0 += 1; return $0 }
            return file.subdata(in: offset..<offset + (call == 1 ? 4 : length))
        }
        _ = try await source.read(offset: 0, length: 8)
        let again = try await source.read(offset: 0, length: 8)
        XCTAssertEqual(again, file.prefix(8))
        let rest = try await source.read(offset: 90, length: Int.max)
        XCTAssertEqual(rest, file.suffix(10))
    }

    // MARK: - Cube WCS

    private func header(_ cards: [String: String]) -> FITSHeader {
        var header = FITSHeader()
        for (key, value) in cards { header.add(FITSCard(keyword: key, value: value, comment: "")) }
        return header
    }

    func testARestFrequencyOfZeroGivesNoVelocity() {
        let axis = SpectralWCS(ctype: "FREQ", cunit: "Hz", restfrq: 0, table: nil, crval: 1e9, crpix: 1, cdelt: 1e6)
        XCTAssertNil(axis.format(channel: 0).secondary)
        XCTAssertEqual(axis.format(channel: 0).axisLabel, "FREQ GHz")
        let air = SpectralWCS(ctype: "AWAV", cunit: "m", restfrq: nil, table: nil, crval: 5e-7, crpix: 1, cdelt: 1e-10)
        XCTAssertEqual(air.format(channel: 0).axisLabel, "WAVELENGTH µm")
        let wave = SpectralWCS(ctype: "WAVN", cunit: "cm-1", restfrq: nil, table: nil, crval: 0, crpix: 1, cdelt: 0)
        XCTAssertNil(wave.format(channel: 0).secondary)
    }

    func testTheSpectralStepFollowsTheMatrix() {
        XCTAssertEqual(SpectralWCS.fromHeader(header(["CDELT3": "2", "PC3_3": "-1"])).cdelt, -2)
        XCTAssertEqual(SpectralWCS.fromHeader(header(["CDELT3": "2", "CD3_3": "5"])).cdelt, 5)
        XCTAssertEqual(SpectralWCS.fromHeader(header(["CDELT3": "2"])).cdelt, 2)
    }

    func testAMissingTableShowsChannels() async {
        let h = header(["CTYPE3": "WAVE-TAB", "CRVAL3": "1", "CDELT3": "1"])
        let hdu = FITSHDUnit(id: 0, header: h, dataOffset: 0, dataLength: 0, wcs: nil)
        let wcs = await CubeWCS.build(source: LocalFileCubeSource(name: "x", data: Data()), hdus: [hdu], hdu: hdu)
        XCTAssertEqual(wcs.spectral.format(channel: 2).axisLabel, "CHANNEL")
        XCTAssertEqual(wcs.spectral.format(channel: 2).primary, "3")
    }

    func testProjectionsAreReadOrRefused() throws {
        func wcs(_ ctype: String) -> CelestialWCS {
            CelestialWCS.from(header: header(["CTYPE1": ctype, "CRVAL1": "10", "CRVAL2": "20", "CDELT1": "-1", "CDELT2": "1"]))
        }
        let sin = try XCTUnwrap(wcs("RA---SIN").pixelToSky(x: 0, y: 10))
        XCTAssertEqual(sin.lat, 20 + asin(10 * Double.pi / 180) * 180 / .pi, accuracy: 0.2)
        XCTAssertNotEqual(sin.lat, try XCTUnwrap(wcs("RA---TAN").pixelToSky(x: 0, y: 10)).lat, accuracy: 0.1)
        XCTAssertTrue(wcs("ra---tan").valid)
        XCTAssertFalse(wcs("RA---ARC").valid)
    }

    // MARK: - Catalogues and publisher IDs

    func testSesameTakesTheFirstResolverThatPlacesTheName() {
        let xml = """
        <Sesame><Target option="SNV"><name>x</name>
          <Resolver name="S=Simbad (CDS)"><INFO>Nothing found</INFO></Resolver>
          <Resolver name="N=NED"><jradeg>10.5</jradeg><jdedeg>-3</jdedeg></Resolver>
        </Target></Sesame>
        """
        XCTAssertEqual(Sesame.parse(xml)?.resolver, "NED")
        XCTAssertEqual(Sesame.parse(xml)?.raDeg, 10.5)
    }

    func testAMirrorWithAnyPlainAddressIsNotUsable() {
        let mixed = CatalogueMirror(id: "x", name: "X", place: "", tap: "http://a.org/tap", sesame: "https://a.org/s")
        XCTAssertFalse(mixed.isUsable)
        XCTAssertFalse(CatalogueMirror(id: "x", name: "X", place: "", asu: "https://").isUsable)
        let blank = CatalogueMirror(id: "x", name: "X", place: "", tap: "  ", asu: "https://a.org/viz-bin")
        XCTAssertNil(blank.tapSyncURL)
        XCTAssertEqual(blank.coneHost, "a.org")
        XCTAssertTrue(blank.isUsable)
    }

    func testAVizierAnswerCutShortOrLackingAColumnIsRefused() {
        var cone = VizierASU.Cone(catalogue: "c", raDeg: 1, decDeg: 2, radiusDeg: 1, raColumn: "RAJ2000", decColumn: "DEJ2000",
                                  columns: nil, maxRec: -1)
        let head = "#INFO\tx=1\n#Table\tc:\nRAJ2000\tDEJ2000\n"
        XCTAssertThrowsError(try VizierASU.table(head, cone: cone))
        let whole = head + "deg\tdeg\n----\t----\n1\t2\n"
        XCTAssertEqual(try VizierASU.table(whole, cone: cone).rows, [])
        cone.columns = ["Vmag"]
        XCTAssertThrowsError(try VizierASU.table(whole, cone: cone))
    }

    func testCoordinatesThatAreWrongAreNotRead() {
        for text in ["23.5:50:00", "12°34'56\"", "12d34'56\"", "12m34s"] {
            XCTAssertNil(Sexagesimal.rightAscension(text), text)
        }
        for text in ["12h34m56s", "--12:30:00", "+-12:30:00", "--00:30", "12:30.5:00"] {
            XCTAssertNil(Sexagesimal.declination(text), text)
        }
        XCTAssertEqual(Sexagesimal.declination("\u{2212}45.25"), -45.25)
        XCTAssertEqual(Sexagesimal.formatDMS(degrees: 90, secondDigits: 40, style: .colons), "+90:00:00.000000000")
        XCTAssertNotNil(Sexagesimal.formatHMS(degrees: 359, secondDigits: 40))
    }

    func testPublisherIDsThatNameNoObservationGiveNone() {
        for text in ["https://example.com/meta?ID=caom:CFHT/123", "caom:CFHT//", "caom:CFHT//729989p",
                     "ivo://cadc.nrc.ca/CFHT?/", "ivo://cadc.nrc.ca/CFHT?/729989p", "CFHT?/"] {
            XCTAssertNil(CAOM2Observation.observationURI(fromPublisherID: text), text)
        }
    }

    func testCAOM2ReadsNoNumberFromNaNAndTrimsItsLists() throws {
        let xml = """
        <caom2:Observation xmlns:caom2="u">
          <caom2:collection>C</caom2:collection><caom2:observationID>1</caom2:observationID>
          <caom2:environment><caom2:seeing>NaN</caom2:seeing><caom2:tau>INF</caom2:tau></caom2:environment>
          <caom2:planes><caom2:plane><caom2:polarization><caom2:states>
            <caom2:state>
              I
            </caom2:state><caom2:state>   </caom2:state>
          </caom2:states></caom2:polarization></caom2:plane></caom2:planes>
        </caom2:Observation>
        """
        let observation = try CAOM2Parser.parse(data: Data(xml.utf8))
        XCTAssertNil(observation.environment?.seeing)
        XCTAssertNil(observation.environment?.tau)
        XCTAssertEqual(observation.planes.first?.polarization?.states, ["I"])
    }

    func testCAOM2NestedWithoutEndIsMalformed() {
        let xml = String(repeating: "<a>", count: 100_000)
        XCTAssertThrowsError(try CAOM2Parser.parse(data: Data(xml.utf8))) { error in
            guard case CAOM2ParserError.malformedXML = error else { return XCTFail("\(error)") }
        }
    }
}
