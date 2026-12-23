// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import simd
@testable import Verbinal
import VerbinalKit

// MARK: - DataTrainModel Tests

@MainActor
final class DataTrainModelTests: XCTestCase {

    private func makeModel() -> DataTrainModel {
        let service = DataTrainService(tapClient: TAPClient())
        return DataTrainModel(dataTrainService: service)
    }

    func testFilteredOptionsEmptyRows() {
        let model = makeModel()
        let state = SearchFormState()
        let options = model.filteredOptions(for: 0, formState: state)
        XCTAssertEqual(options.count, 0)
    }

    func testClearDataTrainCascadeClearsDownstreamColumns() {
        let state = SearchFormState()
        state.selectedCollections = ["JWST"]
        state.selectedInstruments = ["NIRCam"]
        state.selectedFilters = ["F200W"]

        state.clearDataTrainCascade(after: 1) // clear after column 1 (collection)

        XCTAssertEqual(state.selectedInstruments, [], "Instruments should be cleared")
        XCTAssertEqual(state.selectedFilters, [], "Filters should be cleared")
        XCTAssertEqual(state.selectedCollections, ["JWST"], "Collection should remain")
    }

    private let rows = [
        DataTrainRow(values: ["Infrared", "JWST", "NIRCAM", "F200W", "3", "image", "SCIENCE"]),
        DataTrainRow(values: ["Optical", "HST", "WFC3/UVIS", "F555W", "2", "image", "SCIENCE"]),
        DataTrainRow(values: ["Infrared", "HST", "WFC3/IR", "F160W", "2", "image", "SCIENCE"]),
    ]

    /// A tick to the left keeps what still goes with it: a band ticked after
    /// JWST cleared JWST, and the search ran over every collection (QA 76 S2).
    func testATickToTheLeftKeepsWhatStillFits() {
        let model = makeModel()
        model.allRows = rows
        let state = SearchFormState()
        state.selectedCollections = ["JWST", "HST"]
        state.selectedInstruments = ["NIRCAM", "WFC3/UVIS"]
        model.toggleValue("Infrared", at: 0, formState: state)
        XCTAssertEqual(state.selectedBands, ["Infrared"])
        XCTAssertEqual(state.selectedCollections, ["JWST", "HST"], "both observe in the infrared")
        XCTAssertEqual(state.selectedInstruments, ["NIRCAM"], "WFC3/UVIS does not")

        model.allRows = []
        model.toggleValue("Optical", at: 0, formState: state)
        XCTAssertEqual(state.selectedInstruments, ["NIRCAM"], "with no lists loaded, nothing can be told: every tick stays")
    }

    /// set_search_form keeps them the same way, and keeps what it is given.
    func testTheFormToolKeepsWhatStillFits() async throws {
        let app = AppState()
        app.searchModel.dataTrainModel.allRows = rows
        let set = try XCTUnwrap(app.makeAgentTools().first { $0.definition.name == "set_search_form" })
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        func call(_ json: String) async {
            if case .failed(let why) = await set.invoke(arguments: Data(json.utf8), context: context) {
                XCTFail("\(json): \(why)")
            }
        }
        await call(#"{"collections":["JWST"],"instruments":["NIRCAM"]}"#)
        await call(#"{"bands":["Infrared"]}"#)
        let state = app.searchModel.formState
        XCTAssertEqual(state.selectedCollections, ["JWST"])
        XCTAssertEqual(state.selectedInstruments, ["NIRCAM"])
        await call(#"{"bands":["Optical"]}"#)
        XCTAssertEqual(state.selectedCollections, [], "JWST has no optical rows here")
        await call(#"{"bands":["Optical"],"collections":["JWST"]}"#)
        XCTAssertEqual(state.selectedCollections, ["JWST"], "what a call gives is set")
    }

    func testAFailedLoadIsAskedAgain() async {
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!, Data())
        }
        defer { MockURLProtocol.requestHandler = nil }
        let model = DataTrainModel(dataTrainService: DataTrainService(
            tapClient: TAPClient(session: MockURLProtocol.mockSession()),
            cacheFileName: "test-datatrain-\(UUID().uuidString).json"))
        await model.loadData()
        XCTAssertNotNil(model.load.problem)

        let csv = "a,b,c,d,e,f,g\nOptical,CFHT,MegaPrime,r,2,image,science\n"
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(csv.utf8))
        }
        await model.loadData()
        XCTAssertEqual(model.allRows.count, 1)
        XCTAssertNotNil(model.lastRefreshed)
    }
}

// MARK: - FITSViewerModel Tests

@MainActor
final class FITSViewerModelTests: XCTestCase {

    func testResetViewport() {
        let model = FITSViewerModel()
        model.viewport.zoom = 5.0
        model.viewport.panX = 100
        model.viewport.panY = 200
        model.viewport.rotation = 1.5

        model.resetViewport()

        XCTAssertEqual(model.viewport.zoom, 1.0)
        XCTAssertEqual(model.viewport.panX, 0)
        XCTAssertEqual(model.viewport.panY, 0)
        XCTAssertEqual(model.viewport.rotation, 0)
    }

    func testPlaceCrosshairSetsValues() {
        let model = FITSViewerModel()
        // Set up minimal state
        var header = FITSHeader()
        header.add(FITSCard(keyword: "BITPIX", value: "-32", comment: ""))
        header.add(FITSCard(keyword: "NAXIS", value: "2", comment: ""))
        header.add(FITSCard(keyword: "NAXIS1", value: "100", comment: ""))
        header.add(FITSCard(keyword: "NAXIS2", value: "100", comment: ""))

        let hdu = FITSHDUnit(id: 0, header: header, dataOffset: 0, dataLength: 40000, wcs: nil)
        model.file = FITSFile(url: URL(fileURLWithPath: "/tmp/test.fits"), hdus: [hdu])
        model.selectedHDUIndex = 0
        model.pixels = [Float](repeating: 42.0, count: 10000)

        model.placeCrosshair(at: CGPoint(x: 50, y: 50))

        XCTAssertNotNil(model.crosshairPixel)
        XCTAssertEqual(model.crosshairValue, "42", "Should show pixel value")
    }

    func testProbePixelUsesFITSArrayCoordinatesNotDisplayY() throws {
        // QA 1.2: probe_fits_pixel must match astropy origin=0. Applying the
        // canvas Y-flip here puts the far corner ~naxis2 pixels off (~130″ on
        // a JWST i2d) while get_fits_wcs (header path) stays correct.
        let angle = 61.47 * .pi / 180.0
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model, wcsCards: [
            ("CRPIX1", "51"), ("CRPIX2", "51"),
            ("CRVAL1", "80.0"), ("CRVAL2", "-69.0"),
            ("CDELT1", "-8.6e-6"), ("CDELT2", "8.6e-6"),
            ("PC1_1", "\(cos(angle))"), ("PC1_2", "\(-sin(angle))"),
            ("PC2_1", "\(sin(angle))"), ("PC2_2", "\(cos(angle))"),
            ("CTYPE1", "'RA---TAN'"), ("CTYPE2", "'DEC--TAN'"),
        ])
        let wcs = try XCTUnwrap(model.wcs)

        let probe = try XCTUnwrap(model.probePixel(x: 0, y: 0))
        let expected = wcs.pixelToWorld(x: 0, y: 0)
        let displayFlipped = wcs.pixelToWorld(x: 0, y: 99)
        let ra = try XCTUnwrap(probe.ra), dec = try XCTUnwrap(probe.dec)
        XCTAssertEqual(ra, expected.ra, accuracy: 1e-12)
        XCTAssertEqual(dec, expected.dec, accuracy: 1e-12)
        XCTAssertGreaterThan(abs(ra - displayFlipped.ra), 1e-8,
                             "probe must not apply the canvas Y-flip")
        XCTAssertEqual(probe.value, 0, "value is the FITS-order buffer at (0,0)")

        let centre = try XCTUnwrap(model.probePixel(x: 50, y: 50))
        XCTAssertEqual(try XCTUnwrap(centre.ra), 80.0, accuracy: 1e-10)
        XCTAssertEqual(try XCTUnwrap(centre.dec), -69.0, accuracy: 1e-10)
    }

    func testArrayPixelFlipsTheDisplayRow() {
        // Display row 0 is drawn from the LAST stored row; fractional
        // positions inside a drawn pixel resolve to that pixel.
        XCTAssertTrue(FITSViewerModel.arrayPixel(atDisplay: CGPoint(x: 0, y: 0), naxis2: 100) == (0, 99))
        XCTAssertTrue(FITSViewerModel.arrayPixel(atDisplay: CGPoint(x: 7.9, y: 10.7), naxis2: 100) == (7, 89))
        XCTAssertTrue(FITSViewerModel.arrayPixel(atDisplay: CGPoint(x: 99.5, y: 99.5), naxis2: 100) == (99, 0))
    }

    func testCanvasReadoutsShowTheDrawnPixelNotTheMirroredRow() {
        // The renderer draws buffer row `naxis2 - 1 - displayRow`. The
        // crosshair / hover values must read that row — before, they read
        // buffer row `displayRow` while RA/Dec used the flipped row.
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model)
        let topLeft = CGPoint(x: 2, y: 0)
        let drawn = FITSViewerModel.formatPixelValue(FITSTestFixtures.rampValue(x: 2, y: 99))

        model.placeCrosshair(at: topLeft)
        XCTAssertEqual(model.crosshairValue, drawn)

        model.updateCursorInfo(at: topLeft)
        XCTAssertEqual(model.cursorPixelValue, drawn)

        let probe = model.probePixel(x: 2, y: 99)
        XCTAssertEqual(probe?.value.map { Float($0) }, FITSTestFixtures.rampValue(x: 2, y: 99),
                       "canvas and probe_fits_pixel agree on the same pixel")
    }

    func testRenderImageDrawsTheLastStoredRowOnTop() async throws {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model)
        model.renderParams.minCut = 0
        model.renderParams.maxCut = FITSTestFixtures.rampValue(x: 99, y: 99)

        model.renderImage()
        try await eventually("the image to be drawn") { model.renderedImage != nil }

        let image = try XCTUnwrap(model.renderedImage)
        XCTAssertEqual(image.width, 100)
        XCTAssertEqual(image.height, 100)
        var grey = [UInt8](repeating: 0, count: 100 * 100)
        let drawn = grey.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 100, height: 100, bitsPerComponent: 8,
                                          bytesPerRow: 100, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 100, height: 100))
            return true
        }
        XCTAssertTrue(drawn)
        // The ramp rises with the stored row, and the last stored row is drawn first.
        XCTAssertGreaterThan(Int(grey[50]), Int(grey[99 * 100 + 50]) + 100, "top \(grey[50]), bottom \(grey[99 * 100 + 50])")
    }
}

// MARK: - FITSWCSTransform Additional Tests

final class FITSWCSTransformAdditionalTests: XCTestCase {

    private func cards(_ pairs: [(String, String)]) -> FITSHeader {
        var header = FITSHeader()
        for (keyword, value) in pairs { header.add(FITSCard(keyword: keyword, value: value, comment: "")) }
        return header
    }

    func testFromHeaderWithCDMatrix() throws {
        let header = cards([
            ("CRPIX1", "512"),
            ("CRPIX2", "512"),
            ("CRVAL1", "180.0"),
            ("CRVAL2", "45.0"),
            ("CD1_1", "0.000277778"), // ~1 arcsec
            ("CD1_2", "0.0"),
            ("CD2_1", "0.0"),
            ("CD2_2", "0.000277778"),
        ])

        let wcs = try XCTUnwrap(FITSWCSTransform.fromHeader(header))
        XCTAssertTrue(wcs.isValid)
        XCTAssertEqual(wcs.pixelScaleArcsec, 1.0, accuracy: 0.01)
    }

    func testFromHeaderWithCDELT() throws {
        let header = cards([
            ("CRPIX1", "256"),
            ("CRPIX2", "256"),
            ("CRVAL1", "90.0"),
            ("CRVAL2", "30.0"),
            ("CDELT1", "-0.000277778"),
            ("CDELT2", "0.000277778"),
            ("CROTA2", "0.0"),
            ("CTYPE1", "'RA---TAN'"),
            ("CTYPE2", "'DEC--TAN'"),
        ])

        let wcs = try XCTUnwrap(FITSWCSTransform.fromHeader(header))
        XCTAssertTrue(wcs.isValid)
        XCTAssertEqual(wcs.pixelScaleArcsec, 1.0, accuracy: 0.01)
        // The reference pixel (256 counted from one), then 100 pixels along each axis: RA falls with x.
        let reference = wcs.pixelToWorld(x: 255, y: 255)
        XCTAssertEqual(reference.ra, 90.0, accuracy: 1e-9)
        XCTAssertEqual(reference.dec, 30.0, accuracy: 1e-9)
        let east = wcs.pixelToWorld(x: 355, y: 255)
        XCTAssertEqual(east.ra, 90.0 - 0.0277778 / cos(30.0 * .pi / 180), accuracy: 1e-5)
        XCTAssertEqual(east.dec, 30.0, accuracy: 1e-5)
        let north = wcs.pixelToWorld(x: 255, y: 355)
        XCTAssertEqual(north.ra, 90.0, accuracy: 1e-9)
        XCTAssertEqual(north.dec, 30.0277778, accuracy: 1e-6)
    }

    func testFromHeaderNoWCS() {
        let header = cards([
            ("BITPIX", "16"),
            ("NAXIS", "2"),
        ])

        let wcs = FITSWCSTransform.fromHeader(header)
        XCTAssertNil(wcs)
    }

    func testNorthAngleWithRotation() {
        // CD matrix with 45-degree rotation
        let angle = 45.0 * .pi / 180.0
        let scale = 1.0 / 3600.0
        let cd = simd_double2x2(columns: (
            simd_double2(scale * cos(angle), scale * sin(angle)),
            simd_double2(-scale * sin(angle), scale * cos(angle))
        ))
        let wcs = FITSWCSTransform(
            crpix1: 0, crpix2: 0, crval1: 0, crval2: 0,
            cd: cd, cdInv: simd_inverse(cd),
            ctype1: "RA---TAN", ctype2: "DEC--TAN"
        )
        XCTAssertEqual(abs(wcs.northAngle), 45.0, accuracy: 0.1)
    }

    func testFromHeaderPCMatrixAppliesRotation() throws {
        // JWST i2d shape: PC + CDELT, no CD. A ~10° rotation must survive;
        // the old CDELT+CROTA2 fallback silently zeroed it.
        let angle = 10.0 * .pi / 180.0
        let header = cards([
            ("CRPIX1", "1024"),
            ("CRPIX2", "1024"),
            ("CRVAL1", "80.0"),
            ("CRVAL2", "-69.0"),
            ("CDELT1", "-8.6e-6"),
            ("CDELT2", "8.6e-6"),
            ("PC1_1", "\(cos(angle))"),
            ("PC1_2", "\(-sin(angle))"),
            ("PC2_1", "\(sin(angle))"),
            ("PC2_2", "\(cos(angle))"),
            ("CTYPE1", "'RA---TAN'"),
            ("CTYPE2", "'DEC--TAN'"),
        ])

        let wcs = try XCTUnwrap(FITSWCSTransform.fromHeader(header))
        XCTAssertTrue(wcs.isValid)
        XCTAssertEqual(abs(wcs.northAngle), 10.0, accuracy: 0.05)

        // Equivalent CD header must agree at the far corner — that's where a
        // missing rotation is 40–90″ on a JWST frame.
        let cdelt1 = -8.6e-6, cdelt2 = 8.6e-6
        let cdHeader = cards([
            ("CRPIX1", "1024"),
            ("CRPIX2", "1024"),
            ("CRVAL1", "80.0"),
            ("CRVAL2", "-69.0"),
            ("CD1_1", "\(cdelt1 * cos(angle))"),
            ("CD1_2", "\(cdelt1 * -sin(angle))"),
            ("CD2_1", "\(cdelt2 * sin(angle))"),
            ("CD2_2", "\(cdelt2 * cos(angle))"),
            ("CTYPE1", "'RA---TAN'"),
            ("CTYPE2", "'DEC--TAN'"),
        ])
        let fromCD = try XCTUnwrap(FITSWCSTransform.fromHeader(cdHeader))
        let pcSky = wcs.pixelToWorld(x: 0, y: 0)
        let cdSky = fromCD.pixelToWorld(x: 0, y: 0)
        XCTAssertEqual(pcSky.ra, cdSky.ra, accuracy: 1e-10)
        XCTAssertEqual(pcSky.dec, cdSky.dec, accuracy: 1e-10)

        // Without PC the same CDELT would report northAngle ≈ 0.
        let noPC = cards([
            ("CRPIX1", "1024"),
            ("CRPIX2", "1024"),
            ("CRVAL1", "80.0"),
            ("CRVAL2", "-69.0"),
            ("CDELT1", "-8.6e-6"),
            ("CDELT2", "8.6e-6"),
            ("CTYPE1", "'RA---TAN'"),
            ("CTYPE2", "'DEC--TAN'"),
        ])
        let unrotated = try XCTUnwrap(FITSWCSTransform.fromHeader(noPC))
        let unrotSky = unrotated.pixelToWorld(x: 0, y: 0)
        let dRaArcsec = abs(pcSky.ra - unrotSky.ra) * 3600 * cos(-69.0 * .pi / 180)
        let dDecArcsec = abs(pcSky.dec - unrotSky.dec) * 3600
        let offset = hypot(dRaArcsec, dDecArcsec)
        XCTAssertGreaterThan(offset, 5, "missing PC rotation must move the far corner by several arcsec")
    }

    func testFromHeaderCDWinsOverPC() throws {
        let header = cards([
            ("CRPIX1", "1"),
            ("CRPIX2", "1"),
            ("CRVAL1", "0"),
            ("CRVAL2", "0"),
            ("CD1_1", "-0.001"),
            ("CD1_2", "0"),
            ("CD2_1", "0"),
            ("CD2_2", "0.001"),
            ("CDELT1", "-1"),
            ("CDELT2", "1"),
            ("PC1_1", "0"),
            ("PC1_2", "-1"),
            ("PC2_1", "1"),
            ("PC2_2", "0"),
            ("CTYPE1", "'RA---TAN'"),
            ("CTYPE2", "'DEC--TAN'"),
        ])
        let wcs = try XCTUnwrap(FITSWCSTransform.fromHeader(header))
        XCTAssertEqual(wcs.northAngle, 0, accuracy: 0.01, "CD must win when both CD and PC are present")
        XCTAssertEqual(wcs.pixelScaleArcsec, 3.6, accuracy: 0.01)
    }

    func testNinetyDegreeRotationIsValid() throws {
        // CROTA2=90 zeros the CD diagonal; the old isValid AND-of-diagonals
        // rejected this as degenerate.
        let header = cards([
            ("CRPIX1", "50"),
            ("CRPIX2", "50"),
            ("CRVAL1", "10"),
            ("CRVAL2", "20"),
            ("CDELT1", "-0.001"),
            ("CDELT2", "0.001"),
            ("CROTA2", "90"),
            ("CTYPE1", "'RA---TAN'"),
            ("CTYPE2", "'DEC--TAN'"),
        ])
        let wcs = try XCTUnwrap(FITSWCSTransform.fromHeader(header))
        XCTAssertTrue(wcs.isValid)
        XCTAssertEqual(abs(wcs.northAngle), 90.0, accuracy: 0.1)
    }
}

// MARK: - SearchFormModel Basic Tests

@MainActor
final class SearchFormModelBasicTests: XCTestCase {

    func testResetClearsAllFields() {
        let model = SearchFormModel()
        model.formState.target = "M31"
        model.formState.piName = "Smith"
        model.formState.selectedCollections = ["JWST"]

        model.resetForm()

        XCTAssertEqual(model.formState.target, "")
        XCTAssertEqual(model.formState.piName, "")
        XCTAssertEqual(model.formState.selectedCollections, [])
        XCTAssertEqual(model.resolution.stateName, "idle")
    }

    func testInitialState() {
        let model = SearchFormModel()
        XCTAssertFalse(model.isSearching)
        XCTAssertNil(model.searchError)
        XCTAssertEqual(model.selectedTab, .search)
        XCTAssertEqual(model.resultsModel.totalRows, 0)
    }
}
