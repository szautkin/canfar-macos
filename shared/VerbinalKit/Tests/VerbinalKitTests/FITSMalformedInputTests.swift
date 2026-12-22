// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

private func c(_ key: String, _ value: String) -> String { FITSBytes.card(key, value) }

private func header(_ cards: [(String, String)]) -> FITSHeader {
    var header = FITSHeader()
    for (key, value) in cards { header.add(FITSCard(keyword: key, value: value, comment: "")) }
    return header
}

private func hdu(_ cards: [(String, String)]) -> FITSHDUnit {
    FITSHDUnit(id: 0, header: header(cards), dataOffset: 0, dataLength: 0, wcs: nil)
}

private func bigEndian<T: FixedWidthInteger>(_ values: [T]) -> Data {
    values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) } }
}

/// Headers that lie end in an error or in nothing, never in a trap.
final class FITSMalformedTableTests: XCTestCase {
    private func table(rowBytes: String = "8", rows: String = "1", form: String = "D", extra: [(String, String)] = []) -> FITSBinaryTable? {
        FITSBinaryTable(header: header([("XTENSION", "BINTABLE"), ("NAXIS1", rowBytes), ("NAXIS2", rows),
                                        ("TFIELDS", "1"), ("TFORM1", form), ("TTYPE1", "V")] + extra))
    }

    func testImpossibleShapesAreNoTable() {
        XCTAssertNil(table(rowBytes: "-8"))
        XCTAssertNil(table(rows: "-1"))
        XCTAssertNil(table(form: "999999999999999999D"), "bytes past counting")
        XCTAssertNil(table(form: "99999999999999999999D"), "a count past counting is not 1")
        XCTAssertNil(table(form: "²D"))
    }

    func testRowsPastTheDataAndColumnsOfAnotherTableReadNothing() throws {
        let huge = try XCTUnwrap(table(rows: "4611686018427387904"))
        XCTAssertNil(huge.values(of: huge.columns[0], in: Data(count: 16)))
        let wide = try XCTUnwrap(table(rowBytes: "80", form: "10D"))
        let narrow = try XCTUnwrap(table())
        XCTAssertNil(narrow.values(of: wide.columns[0], in: Data(count: 8)))
        XCTAssertNil(narrow.values(of: wide.columns[0], inRow: Data(count: 80)))
    }

    func testAnUnreadableNullMakesNoValueNull() throws {
        let blank = try XCTUnwrap(table(rowBytes: "4", form: "J", extra: [("TNULL1", "")]))
        XCTAssertEqual(blank.values(of: blank.columns[0], in: Data(count: 4)), [[0]])
        let real = try XCTUnwrap(table(rowBytes: "4", form: "J", extra: [("TNULL1", "0")]))
        XCTAssertEqual(real.values(of: real.columns[0], in: Data(count: 4))?.first?.first?.isNaN, true)
    }
}

final class FITSHeaderValueTests: XCTestCase {
    func testAPrimedFilterKeepsItsPrime() {
        let parsed = header([("FILTER", "g'")])
        XCTAssertEqual(parsed.string("FILTER"), "g'")
        XCTAssertEqual(header([("FILTER", "'r.MP9601'")]).string("FILTER"), "r.MP9601")
        XCTAssertEqual(FITSParser.parseCard(c("FILTER", "'u'''")).text, "u'")
    }

    func testNumbersAndBooleans() {
        let parsed = header([("A", "1.5d-07"), ("B", "maybe"), ("F", "F")])
        XCTAssertEqual(parsed.double("A"), 1.5e-7)
        XCTAssertTrue(parsed.bool("B", fallback: true))
        XCTAssertFalse(parsed.bool("F", fallback: true))
        XCTAssertNil(parsed.intIfPresent("B"))
        XCTAssertNil(parsed.intIfPresent("MISSING"))
    }

    func testWhatIsNotPixelsIsNoImage() {
        let axes = [("NAXIS", "3"), ("NAXIS1", "4"), ("NAXIS2", "4")]
        XCTAssertFalse(hdu(axes + [("NAXIS3", "-2")]).isImage)
        XCTAssertFalse(hdu(axes + [("NAXIS3", "0")]).isImage)
        XCTAssertFalse(hdu([("XTENSION", "FOREIGN"), ("NAXIS", "2"), ("NAXIS1", "4"), ("NAXIS2", "4")]).isImage)
        XCTAssertTrue(hdu(axes + [("NAXIS3", "2"), ("XTENSION", "IMAGE")]).isImage)
    }

    func testAShortLastWordIsSummedFilledWithZeros() {
        XCTAssertEqual(FITSChecksum.sum(Data([1, 2])), 0x0102_0000)
        XCTAssertEqual(FITSChecksum.sum(Data([1, 2, 3, 4, 5])), FITSChecksum.sum(Data([1, 2, 3, 4, 5, 0, 0, 0])))
    }

    func testAVeryThinImageStaysWithinTheLimit() {
        let picture = FITSDisplayRaster.picture(of: [Float](repeating: 1, count: 100_000), width: 100_000, height: 1,
                                                maxPixels: 1000, maxSide: 16384)
        XCTAssertLessThanOrEqual(picture.width * picture.height, 1000)
        XCTAssertEqual(FITSDisplayRaster.scale(width: 10, height: 10, maxPixels: -1), 1)
    }
}

final class FITSMalformedCompressionTests: XCTestCase {
    /// One 4-pixel row of zeros: the literal first value, then a block of no differences.
    private let tile = Data([0, 0, 0x00])

    private func table(_ changes: [String: String] = [:], extra: [(String, String)] = []) -> FITSHDUnit {
        var cards = ["XTENSION": "BINTABLE", "BITPIX": "8", "NAXIS": "2", "NAXIS1": "8", "NAXIS2": "1", "PCOUNT": "3",
                     "ZCMPTYPE": "RICE_1", "ZBITPIX": "16", "ZNAXIS": "2", "ZNAXIS1": "4", "ZNAXIS2": "1",
                     "ZTILE1": "4", "ZTILE2": "1", "ZNAME1": "BYTEPIX", "ZVAL1": "2"]
        cards.merge(changes) { _, new in new }
        let raw = header(cards.map { ($0.key, $0.value) } + extra)
        return FITSHDUnit(id: 1, header: TileCompression.imageHeader(fromTable: raw), dataOffset: 0, dataLength: 0,
                          wcs: nil, compression: TileCompression.Layout(table: raw))
    }

    private var data: Data { bigEndian([Int32(3), 0]) + tile }

    func testTheTileIsReadAsWritten() throws {
        XCTAssertEqual(try FITSDecompressor.storedValues(from: data, hdu: table()), [0, 0, 0, 0])
    }

    func testImpossibleTablesThrow() {
        let cases: [[String: String]] = [
            ["ZNAXIS1": "-4"], ["ZNAXIS2": "0"], ["NAXIS1": "-8"], ["NAXIS1": "4"], ["NAXIS2": "-1"],
            ["PCOUNT": "9999"], ["ZNAME2": "BLOCKSIZE", "ZVAL2": "0"], ["ZTILE1": "0"],
            // A tile of a billion by a billion pixels for a few bytes, however small the box.
            ["ZNAXIS1": "1000000000", "ZNAXIS2": "1000000000", "ZTILE1": "1000000000", "ZTILE2": "1000000000"],
        ]
        let box = PixelBox(x0: 0, y0: 0, x1: 1, y1: 1)
        for changes in cases {
            XCTAssertThrowsError(try FITSDecompressor.storedValues(from: data, hdu: table(changes), box: box), "\(changes)")
        }
        XCTAssertThrowsError(try FITSDecompressor.storedValues(from: data, hdu: table(), box: PixelBox(x0: -1, y0: 0, x1: 2, y1: 1)))
        XCTAssertThrowsError(try FITSDecompressor.storedValues(from: data, hdu: table(), box: PixelBox(x0: 0, y0: 0, x1: 5, y1: 1)))
        XCTAssertThrowsError(try FITSDecompressor.storedValues(from: data, hdu: table(extra: [("THEAP", "2")])), "a heap inside the rows")
    }

    func testSixtyFourBitDescriptorsAGapAndALeadingColumnAreRead() throws {
        // A 4-byte column, then a Q descriptor; 6 bytes between the table and the heap.
        let wide = table(["NAXIS1": "20", "PCOUNT": "9", "TFIELDS": "2", "TFORM1": "1J", "TFORM2": "1QB(3)"],
                         extra: [("TTYPE1", "ID"), ("TTYPE2", "COMPRESSED_DATA"), ("THEAP", "26")])
        let bytes = bigEndian([Int32(7)]) + bigEndian([Int64(3), 0]) + Data(count: 6) + tile
        XCTAssertEqual(try FITSDecompressor.storedValues(from: bytes, hdu: wide), [0, 0, 0, 0])
    }

    func testCorruptRiceBlocksThrow() {
        // 32-bit pixels: fs is 5 bits, stored plus one; 28 is past fsMax (25).
        let wideFS = Data([0, 0, 0, 0, 0b11100_000, 0, 0, 0, 0, 0])
        XCTAssertThrowsError(try RiceDecoder.decode(bytes: wideFS, pixelCount: 1, blockSize: 32, bytePix: 4))
        // fs = 13 on 16-bit pixels, then a quotient of 8: wider than 16 bits.
        let wideQuotient = Data([0, 0, 0b1110_0000, 0b0000_1000, 0, 0])
        XCTAssertThrowsError(try RiceDecoder.decode(bytes: wideQuotient, pixelCount: 1, blockSize: 32, bytePix: 2))
        XCTAssertThrowsError(try RiceDecoder.decode(bytes: tile, pixelCount: 4, blockSize: -1, bytePix: 2))
        XCTAssertEqual(RiceDecoder.unfold(Int32.max), -(1 << 30))
    }
}

final class FITSCompressedContentTests: XCTestCase {
    func testAnFpackImageReadByRangesIsAnImage() async throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "rice16.fits.fz", withExtension: nil, subdirectory: "Fixtures"))
        let content = await FITSContent.of(source: try LocalFileCubeSource(url: url))
        XCTAssertEqual(content, .image)
    }
}

final class FITSCutterMalformedTests: XCTestCase {
    private func image(_ extra: [String], naxis3: String? = nil) -> Data {
        var cards = [c("SIMPLE", "T"), c("BITPIX", "16"), c("NAXIS", naxis3 == nil ? "2" : "3"),
                     c("NAXIS1", "4"), c("NAXIS2", "4")]
        if let naxis3 { cards.append(c("NAXIS3", naxis3)) }
        return FITSBytes.hdu(cards + extra, data: FITSBytes.int16(Array(repeating: 1, count: 64)))
    }

    private let wcs = [c("CTYPE1", "'RA---TAN'"), c("CTYPE2", "'DEC--TAN'"), c("CRVAL1", "150.0"), c("CRVAL2", "2.0"),
                       c("CRPIX1", "2.5"), c("CRPIX2", "2.5"), c("CDELT1", "-0.0003"), c("CDELT2", "0.0003")]

    func testABoxOutsideTheImageThrows() throws {
        let data = image(wcs)
        let file = try FITSParser.parse(from: data)
        let outside = [PixelBox(x0: -1, y0: 0, x1: 2, y1: 2), PixelBox(x0: 0, y0: 0, x1: 5, y1: 2),
                       PixelBox(x0: 2, y0: 0, x1: 1, y1: 2)]
        for box in outside {
            XCTAssertThrowsError(try FITSCutter.pixels(of: file.hdus[0], box: box, in: data), "\(box)")
        }
        XCTAssertThrowsError(try FITSCutter.pixels(of: file.hdus[0], box: PixelBox(x0: 0, y0: 0, x1: 4, y1: 4),
                                                   channels: 0..<2, in: data))
    }

    func testANegativeDepthIsNoImageAndATableAxisNoWavelengths() throws {
        let negative = try FITSParser.parse(from: image(wcs, naxis3: "-3"))
        XCTAssertTrue(FITSCutter.images(of: negative).isEmpty)
        XCTAssertNil(FITSCutter.wavelengths(of: negative.hdus[0]))
        let tab = try FITSParser.parse(from: image(wcs + [c("CTYPE3", "'WAVE-TAB'"), c("CUNIT3", "'m'")], naxis3: "3"))
        XCTAssertNil(FITSCutter.wavelengths(of: tab.hdus[0]))
    }

    func testANameGivenTwiceIsCutOnce() throws {
        let file = try FITSParser.parse(from: image(wcs))
        let parts = try FITSCutter.plan(file, region: .circle(ra: 150, dec: 2, radius: 0.001), images: ["0", "0"])
        XCTAssertEqual(parts.count, 1)
    }

    func testAGuessedWCSIsNotCut() throws {
        let file = try FITSParser.parse(from: image([c("RA", "'10:00:00'"), c("DEC", "'+02:00:00'")]))
        XCTAssertEqual(file.hdus[0].wcs?.isApproximate, true)
        XCTAssertTrue(FITSCutter.images(of: file).isEmpty)
    }

    /// Cards are 80 bytes, whatever the file name or an old header holds.
    func testTextBeyondASCIIKeepsEveryCardInItsPlace() throws {
        var data = image(wcs + [c("OBJECT", "'x'"), c("CRPIX10", "5.0"), c("CRPIX1A", "3.0")])
        let quote = try XCTUnwrap(data.range(of: Data("'x'".utf8)))
        data[quote.lowerBound + 1] = 0xE9   // Latin-1 é
        let file = try FITSParser.parse(from: data)
        let parts = [FITSCutter.Part(index: 0, name: "0", box: PixelBox(x0: 1, y0: 1, x1: 3, y1: 3))]
        let cut = try FITSCutter.cut(data, file: file, parts: parts, history: "Verbinal cutout of étoile 🌟.fits")
        XCTAssertEqual(cut.count % 2880, 0)
        XCTAssertTrue(cut.prefix(2880).allSatisfy { (0x20..<0x7F).contains($0) })
        let result = try FITSParser.parse(from: cut).hdus[0]
        XCTAssertEqual(result.header.double("CRPIX10"), 5, "another axis, not moved")
        XCTAssertEqual(result.header.double("CRPIX1A"), 2)
        XCTAssertTrue(result.header.contains("DATASUM"))
        XCTAssertEqual(FITSChecksum.sum(cut), 0xFFFF_FFFF)
    }

    func testAPointThatProjectsPastAnIntIsClamped() {
        let huge = FITSWCSTransform(crpix1: 0, crpix2: 0, crval1: 10, crval2: 0,
                                    cd: .init(diagonal: [0.01, 1e-25]), cdInv: .init(diagonal: [100, 1e25]),
                                    ctype1: "RA---TAN", ctype2: "DEC--TAN")
        let box = PixelBox.around(.circle(ra: 10, dec: 0, radius: 1), wcs: huge, width: 100, height: 50)
        XCTAssertEqual(box, PixelBox(x0: 0, y0: 0, x1: 100, y1: 50))
    }
}

final class CutoutMalformedTests: XCTestCase {
    private func soda(_ url: String = "https://x", parameters: Set<String> = ["CIRCLE", "BAND", "POL"]) -> SodaDescriptor {
        SodaDescriptor(accessURL: url, artifactID: "a", parameters: parameters,
                       footprint: .circle(ra: 10, dec: 10, radius: 1), bandMin: 1e-6, bandMax: 2e-6)
    }

    func testLimitsThatAreNoNumbersAreRefused() {
        for spec in [CutoutSpec(artifactID: "a", bandMin: .nan), CutoutSpec(artifactID: "a", bandMax: .infinity)] {
            XCTAssertEqual(CutoutRules.check(spec, against: soda()).errors, [.limitNotANumber])
        }
    }

    func testTheRequestSurvivesAFragmentAndRefusesAnotherScheme() throws {
        let spec = CutoutSpec(artifactID: "a", region: .circle(ra: 10, dec: 10, radius: 0.1))
        let url = try SodaRequest.url(soda("https://host/sync?x=1#part"), spec)
        XCTAssertEqual(url.absoluteString, "https://host/sync?x=1&ID=a&CIRCLE=10%2010%200.1")
        XCTAssertThrowsError(try SodaRequest.url(soda("http://host/sync"), spec)) {
            XCTAssertEqual($0 as? SodaRequest.Failure, .badServiceURL)
        }
    }

    func testAPrefillIsWithinTheRulesAndTheFile() {
        let polygonOnly = soda(parameters: ["POLYGON", "BAND"])
        let wide = CutoutHints(ra: 10, dec: 10, radius: 80, bandMin: 5e-6)
        let spec = CutoutPrefill.fromSearchFlags(polygonOnly, hints: wide, spatial: true, spectral: true)
        XCTAssertEqual(spec?.region?.width, 90)
        XCTAssertNil(spec?.bandMin, "past the file's longest wavelength")
        let short = CutoutPrefill.suggest(polygonOnly, hints: CutoutHints(bandMax: 5e-7))
        XCTAssertNil(short.bandMax)
        XCTAssertEqual(CutoutPrefill.fromSearchFlags(soda(), hints: wide, spatial: true, spectral: false)?.region?.radius, 80)
    }

    func testAnEdgeLeavingAConcaveFootprintIsPartial() {
        let footprint = [(0.0, 0.0), (3, 0), (3, 3), (2, 3), (2, 1), (1, 1), (1, 3), (0, 3)]
            .map { SkyPoint(ra: $0.0, dec: $0.1) }
        let across = [(0.5, 1.5), (2.5, 1.5), (2.5, 2.5), (0.5, 2.5)].map { SkyPoint(ra: $0.0, dec: $0.1) }
        XCTAssertEqual(SkyGeometry.overlap(across, footprint), .partial)
    }

    func testPolesAndTheTurnOfRA() {
        for dec in [89.0, -89.0] {
            for point in SkyGeometry.circleOutline(centre: SkyPoint(ra: 0, dec: dec), radius: 1, segments: 360) {
                XCTAssertTrue(point.dec.isFinite && point.ra.isFinite)
            }
        }
        XCTAssertEqual(SkyGeometry.normaliseRA(-1e-17), 0)
        XCTAssertEqual(SkyGeometry.normaliseRA(-0.0).sign, .plus)
        XCTAssertEqual(SkyRegion.angle(-2), "-2°")
    }

    func testARegionNotMadeByAFactoryIsSentTurnedAndWound() {
        let corners = [SkyPoint(ra: 1, dec: 1), SkyPoint(ra: 2, dec: 1), SkyPoint(ra: 2, dec: 2)]
        let made = SkyRegion.polygon(corners)
        var edited = made
        edited.vertices = made.vertices.reversed().map { SkyPoint(ra: $0.ra - 360, dec: $0.dec) }
        XCTAssertEqual(Set(edited.sodaValue.split(separator: " ")), Set(made.sodaValue.split(separator: " ")))
        XCTAssertLessThanOrEqual(SkyGeometry.signedArea(SkyGeometry.skyWise(edited.vertices)), 0)
        var circle = SkyRegion.circle(ra: 10, dec: 0, radius: 1)
        circle.ra = -10
        XCTAssertEqual(circle.sodaValue, "350 0 1")
    }

    func testAPolygonTooWideSaysSo() {
        let wide = SkyRegion.polygon([SkyPoint(ra: 0, dec: 0), SkyPoint(ra: 100, dec: 0), SkyPoint(ra: 260, dec: 1)])
        XCTAssertEqual(wide.problem, .tooLarge)
    }

    func testNamesAndKeys() {
        for id in ["cadc:", "cadc:CFHT/..", "cadc:.", ".."] { XCTAssertEqual(CutoutSpec.artifactFileName(id), "", id) }
        XCTAssertEqual(CutoutSpec(artifactID: "a").fileName(for: "..x.fit"), "x.cutout-\(CutoutSpec(artifactID: "a").key).fits")
        XCTAssertEqual(CutoutSpec(artifactID: "a", pol: ["Q", "I", "I"]).key, CutoutSpec(artifactID: "a", pol: ["I", "Q"]).key)
        XCTAssertEqual(CutoutRules.check(CutoutSpec(artifactID: "a", region: .circle(ra: 10, dec: 10, radius: 0.1),
                                                    extensions: ["SCI"]), against: soda()).errors, [.noImageChoice])
    }

    func testADescriptorsBadFootprintAndOpenIntervalAreRead() {
        let xml = """
        <VOTABLE><RESOURCE type="meta" utype="adhoc:service">
        <PARAM name="standardID" value="ivo://ivoa.net/std/SODA#sync-1.0"/>
        <PARAM name="accessURL" value="  https://host/sync "/>
        <GROUP name="inputParams">
        <PARAM name="ID" value="cadc:X/a.fits"/>
        <PARAM name="CIRCLE"><VALUES><MAX value="10 10 1"/></VALUES></PARAM>
        <PARAM name="POLYGON"><VALUES><MAX value="1 0 2 0 3 0"/></VALUES></PARAM>
        <PARAM name="BAND"><VALUES><MAX value="-Inf 1.5e-6"/></VALUES></PARAM>
        </GROUP></RESOURCE></VOTABLE>
        """
        let descriptor = SodaDescriptorParser.parse(Data(xml.utf8)).descriptors.first
        XCTAssertEqual(descriptor?.accessURL, "https://host/sync")
        XCTAssertEqual(descriptor?.footprint?.shape, .circle)
        XCTAssertNil(descriptor?.bandMin)
        XCTAssertEqual(descriptor?.bandMax, 1.5e-6)
    }
}
