// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

/// The pure rules behind the Search detail and side panel views.
@MainActor
final class SearchDetailViewTests: XCTestCase {

    /// A reference comes from the archive's record: only a web address opens.
    func testOnlyAWebReferenceIsALink() {
        XCTAssertNotNil(ObservationProvenanceSection.webLink("https://example.org/pipeline"))
        XCTAssertNotNil(ObservationProvenanceSection.webLink("HTTP://example.org"))
        for reference in ["file:///etc/hosts", "smb://host/share", "ssh://host", "10.1086/12345",
                          "2020ApJ...900..100A", "https:relative"] {
            XCTAssertNil(ObservationProvenanceSection.webLink(reference), reference)
        }
    }

    func testTheShortestWavelengthsAreNotMetres() {
        XCTAssertEqual(ObservationCoverageSection.pickEnergyUnit(5e-11), .angstroms)
        XCTAssertEqual(ObservationCoverageSection.pickEnergyUnit(5e-7), .nanometres)
        XCTAssertEqual(ObservationCoverageSection.pickEnergyUnit(0), .metres)
        XCTAssertEqual(ObservationCoverageSection.pickEnergyUnit(.nan), .metres)
    }

    /// The Files tab and Spec Viewer's button name one file the same way.
    func testAnArtifactHasOneName() {
        for uri in ["cadc:CFHT/2460000p.fits", "mast:HST/product/o_x1d.fits", "mast:o_x1d.fits"] {
            XCTAssertEqual(ResearchFiles.Source.artifact(uri: uri).name, PlaneSpectra.File.name(of: uri), uri)
        }
        XCTAssertEqual(ResearchFiles.Source.artifact(uri: "mast:o_x1d.fits").name, "o_x1d.fits")
    }

    func testABlankNameIsNotKept() {
        XCTAssertNil(SidePanelName.accepted("  \n"))
        XCTAssertEqual(SidePanelName.accepted(" M31 "), "M31")
    }
}
