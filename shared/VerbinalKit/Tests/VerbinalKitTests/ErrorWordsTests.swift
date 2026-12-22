// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// QA 79 F-B5b: an answer read `backendError("AstronomyOpenError(message:
/// \"text.fits is not a FITS file…\")")`, the Swift values' own
/// descriptions. An error is said in its own words.
final class ErrorWordsTests: XCTestCase {
    private struct Opened: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private enum Plain: Error { case broken }

    func testAnErrorIsSaidInItsOwnWords() {
        let opened = Opened(message: "text.fits is not a FITS file: it does not begin with SIMPLE, as every FITS file does")
        XCTAssertEqual(errorWords(opened), opened.message)
        XCTAssertEqual(errorWords(ProposalApplyError.backendError(errorWords(opened))), opened.message, "wrapped, still its words")
        XCTAssertEqual(errorWords(ProposalApplyError.refused(argument: "band", why: "outside the spectrum")), "band: outside the spectrum")
        XCTAssertEqual(errorWords(ToolFailureReason.invalidArgument("page is a whole number")),
                       ToolFailureReason.invalidArgument("page is a whole number").message)
        XCTAssertEqual(errorWords(URLError(.timedOut)), URLError(.timedOut).localizedDescription)
        XCTAssertFalse(errorWords(opened).contains("Opened("))
        XCTAssertEqual(errorWords(Plain.broken), "broken", "a bare Swift error has no other words")
    }

    func testAnNSErrorOfAnyDomainSaysItsOwnWords() {
        let error = NSError(domain: "kCFErrorDomainCFNetwork", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "the connection was lost", "url": "secret"])
        XCTAssertEqual(errorWords(error), "the connection was lost")
    }
}
