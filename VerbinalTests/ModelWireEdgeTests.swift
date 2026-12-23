// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

/// The odd shapes CANFAR's replies and the archive's IDs may take.
final class ModelWireEdgeTests: XCTestCase {

    func testAPendingSessionWithNoTimesOrAddressIsStillListed() throws {
        let body = #"{"id": "a", "image": "i", "type": "notebook", "status": "Pending", "name": "n"}"#
        let session = Session(from: try JSONDecoder().decode(SkahaSessionResponse.self, from: Data(body.utf8)))
        XCTAssertEqual(session.startedTime, "")
        XCTAssertEqual(session.expiresTime, "")
        XCTAssertEqual(session.connectUrl, "")
    }

    func testAPaddedStatusReadsOneWay() {
        XCTAssertTrue(SessionLife.note(status: " Failed ", expiresTime: "")?.contains("get_session_events") == true)
        let job = HeadlessJob(from: SkahaHeadlessResponse(
            id: "j", userid: nil, image: "images.canfar.net/skaha/terminal:1.1.2", type: "headless", status: " Terminated ",
            name: "n", startTime: nil, expiryTime: nil, connectURL: nil, requestedRAM: nil, requestedCPUCores: nil,
            requestedGPUCores: nil, ramInUse: nil, cpuCoresInUse: nil, isFixedResources: nil))
        XCTAssertTrue(job.isTerminal)
        XCTAssertFalse(job.isFailed)
        XCTAssertEqual(job.imageLabel, "terminal:1.1.2")
        XCTAssertNotNil(SessionNameRule.problem("  "))
    }

    func testMemoryUnitsAreReadAsWritten() {
        XCTAssertEqual(PlatformMemory.gigabytes("512B")!, 512 / 1_073_741_824, accuracy: 1e-12)
        XCTAssertEqual(PlatformMemory.gigabytes("2048Ki")!, 2048 / 1_048_576, accuracy: 1e-12)
        XCTAssertEqual(PlatformMemory.gigabytes(" 8 GiB\n"), 8)
        XCTAssertNil(PlatformMemory.gigabytes("8i"))
        XCTAssertNil(PlatformMemory.gigabytes("8bb"))
    }

    func testStatsNumbersThatAreNoneAreNotRead() throws {
        let body = #"{"cores": {"requestedCPUCores": " 4 ", "cpuCoresAvailable": "inf"}, "gpu": {"requestedGPU": 0, "gpuAvailable": "inf"}}"#
        let stats = try JSONDecoder().decode(SkahaStatsResponse.self, from: Data(body.utf8))
        XCTAssertEqual(stats.cores?.requestedCPUCores, 4)
        XCTAssertEqual(stats.cores?.cpuCoresAvailable, 0)
        XCTAssertNil(stats.gpu)
        let most = #"{"gpu": {"requestedGPU": 1, "gpuAvailable": 8, "maxGPU": "nan"}}"#
        XCTAssertEqual(try JSONDecoder().decode(SkahaStatsResponse.self, from: Data(most.utf8)).gpu,
                       GPUStats(used: 1, total: 8, perSession: nil))
    }

    func testKnownGPUFieldsWithNoSenseAreNotCalledUnknown() throws {
        for gpu in [#"{"requestedGPU": 0, "gpuAvailable": 0}"#, #"{"requestedGPU": 9, "gpuAvailable": 8}"#] {
            let stats = try JSONDecoder().decode(SkahaStatsResponse.self, from: Data(#"{"gpu": \#(gpu)}"#.utf8))
            XCTAssertNil(stats.gpu, gpu)
            XCTAssertEqual(stats.gpuFieldsNotRead, [], gpu)
        }
    }

    func testAPublisherIDNeedsACollectionAndAnObservation() {
        for bad in ["ivo://cadc.nrc.ca?obs/prod", "ivo://?obs/prod", "ivo://cadc.nrc.ca/CFHT?/prod", "caom:///CFHT///obs",
                    "caom:CFHT//obs"] {
            XCTAssertNil(PublisherID(bad), bad)
        }
        XCTAssertEqual(PublisherID("ivo://cadc.nrc.ca/HST?of4302010/")?.productID, "")
    }

    func testASiblingOfAnIDWithATrailingSlashHasOneSlash() {
        XCTAssertEqual(PublisherID.sibling(of: "ivo://cadc.nrc.ca/HST?of4302010/", product: " p "),
                       "ivo://cadc.nrc.ca/HST?of4302010/p")
        XCTAssertNil(PublisherID.sibling(of: "ivo://cadc.nrc.ca/HST?of4302010", product: "a/b"))
    }

    func testARegistrySecretIsNeverPrinted() {
        var interactive = SessionLaunchParams()
        interactive.registrySecret = "s3cret"
        var batch = HeadlessLaunchParams(name: "n", image: "i")
        batch.registryAuthHeader = "czNjcmV0"
        var printed = "\(interactive) \(batch)"
        dump(interactive, to: &printed)
        dump(batch, to: &printed)
        XCTAssertFalse(printed.contains("s3cret"), printed)
        XCTAssertFalse(printed.contains("czNjcmV0"), printed)
    }
}
