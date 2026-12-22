// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

/// Ticket 007: ToolFailureReason.description must bound the user/server-
/// supplied strings it interpolates (so overlong/noisy input can't bloat or
/// leak verbatim onto the MCP wire), while auditTag stays stable and free of
/// any interpolated input.
final class ToolFailureReasonTests: XCTestCase {

    /// Longer than every clip: a refusal in the app's words and a service's
    /// reason keep 500 (plan 36 2.6, QA 80 80-T-1), the others 200 or less.
    private let huge = String(repeating: "A", count: 1000)

    func testDescriptionTruncatesOverlongInput() {
        let cases: [ToolFailureReason] = [
            .invalidArgument(huge),
            .unknownTarget(huge),
            .targetNotResolved(huge),
            .unsupportedIdScheme(huge),
            .planePublisherIdNotSupported(huge),
            .backendError(huge),
            .notReadable(huge),
            .sessionEnded(why: huge),
        ]
        for reason in cases {
            let desc = reason.description
            XCTAssertTrue(desc.contains("… (truncated)"), "\(reason.auditTag) should truncate overlong input")
            // The raw run must not appear verbatim.
            XCTAssertFalse(desc.contains(huge), "\(reason.auditTag) leaked the full input")
        }
    }

    func testDescriptionLeavesShortInputIntact() {
        XCTAssertEqual(ToolFailureReason.unknownTarget("M31").description, "unknownTarget: M31")
        XCTAssertFalse(ToolFailureReason.backendError("timeout").description.contains("truncated"))
    }

    func testAuditTagNeverInterpolatesInput() {
        // Regression guard: the audit tag is a stable, PII-free token.
        XCTAssertEqual(ToolFailureReason.invalidArgument(huge).auditTag, "invalidArgument")
        XCTAssertEqual(ToolFailureReason.unknownTarget(huge).auditTag, "unknownTarget")
        XCTAssertEqual(ToolFailureReason.targetNotResolved(huge).auditTag, "targetNotResolved")
        XCTAssertEqual(ToolFailureReason.unsupportedIdScheme(huge).auditTag, "unsupportedIdScheme")
        XCTAssertEqual(ToolFailureReason.planePublisherIdNotSupported(huge).auditTag, "planePublisherIdNotSupported")
        XCTAssertEqual(ToolFailureReason.backendError(huge).auditTag, "backendError")
        for tag in [ToolFailureReason.authRequired.auditTag,
                    ToolFailureReason.perTurnProposalCapExceeded(limit: 8).auditTag,
                    ToolFailureReason.notImplemented.auditTag] {
            XCTAssertFalse(tag.contains("A"), "auditTag must not contain interpolated input")
        }
    }

    /// A refusal's way on comes after the path it names: at 200 characters
    /// "Copy the file into Downloads…" was cut (QA 80, 80-T-1).
    func testARefusalWithAPathKeepsItsWayOn() {
        let path = "/Users/someone/projects/canfar-mac/docs/plans/80-qa/" + String(repeating: "deeper/", count: 10) + "README.md"
        let words = "Verbinal cannot read '\(path)': it is outside the app sandbox. Only ~/Downloads and folders the person "
            + "has granted are readable. Copy the file into Downloads, or ask the person to grant its folder in Storage, then retry."
        XCTAssertGreaterThan(words.count, 300)
        for reason in [ToolFailureReason.notReadable(words), .invalidArgument(words), .unknownTarget(words)] {
            XCTAssertTrue(reason.description.hasSuffix("then retry."), reason.description)
        }
    }

    func testClipBoundary() {
        XCTAssertEqual(ToolFailureReason.clip("short", max: 10), "short")
        let exactly = String(repeating: "x", count: 10)
        XCTAssertEqual(ToolFailureReason.clip(exactly, max: 10), exactly, "at-limit input is not truncated")
        XCTAssertTrue(ToolFailureReason.clip(String(repeating: "x", count: 11), max: 10).hasSuffix("… (truncated)"))
    }

    /// "Nothing is open" is not a name the resolvers missed: it reads as
    /// what it is (plan 55). A target name keeps its resolver advice.
    func testNothingOpenIsNotAnUnresolvedName() {
        let none = ToolFailureReason.notOpen("No cube is open in the Cube Viewer — open one first")
        XCTAssertEqual(none.description, "notOpen: No cube is open in the Cube Viewer — open one first")
        XCTAssertFalse(none.description.contains("NED"))
        XCTAssertEqual(none.auditTag, "notOpen")
        XCTAssertTrue(ToolFailureReason.targetNotResolved("M31x").description.contains("NED, SIMBAD or VizieR"))
    }
}
